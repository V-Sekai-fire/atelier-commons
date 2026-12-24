# release.py
#
# This source file is part of the V-Sekai fork of FoundationDB.
#
# Copyright (c) 2026 K. S. Ernest (iFire) Lee
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

"""Publish a folder of programs as a GitHub release, laid out as "Releases" in
layers/vsekaiCommons/design/storage.md says.

  desk release <folder> --repository V-Sekai-fire/<name> --commit <source commit> --name <what it is> --check
  desk release ...                             the same, and publish it

The folder holds the programs, BUILD-INFO.txt (the source commits, the compiler and the flags) and licences/. Each
file in it is attached as it is, and each folder becomes one .tar.gz that is the same for the same input. The tag is
made from the source commit. The release is a draft until GitHub's own checksums equal ours. A tag that is there is
never replaced: a new build is a new tag. At the end each file is downloaded again, without a login if the repository
is public, and the lines that pin it in flake.nix are printed.
"""

import base64
import datetime
import hashlib
import re
import shutil
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

from common import ORGANISATION, SECRET, Parser, github_token, run
from error import Error, Refused
from flight import Check, Result, fly, must_fly, passed
from github import GitHub, http_error
from land import PRIVATE_PATH

LARGEST = 2 * 1024**3
NOTE = "BUILD-INFO.txt"
LICENCES = "licences"


def sha256(path: Path) -> str:
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def tag_of(commit: str, when: str) -> str:
    """v0.0.0-<commit time in UTC>-<first 12 digits>, which is Go's form for a commit without a version."""
    moment = datetime.datetime.fromisoformat(when.replace("Z", "+00:00"))
    return f"v0.0.0-{moment.astimezone(datetime.UTC):%Y%m%d%H%M%S}-{commit[:12]}"


def archive(folder: Path, into: Path, when: str) -> None:
    """Names sorted, the commit's time on every file, no owner, and no time in the gzip header."""
    seconds = int(
        datetime.datetime.fromisoformat(when.replace("Z", "+00:00")).timestamp()
    )
    script = (
        'set -o pipefail; tar --sort=name --mtime="@$1" --owner=0 --group=0 --numeric-owner '
        '-C "$2" -cf - "$3" | gzip -n -9 > "$4"'
    )
    words = ["bash", "-c", script, "archive", seconds, folder.parent, folder.name, into]
    run(words, environment={"LC_ALL": "C"})


def lay_out(folder: Path, name: str, when: str, into: Path) -> dict[str, str]:
    """The files of the release and their checksums, with the list of them as the last file."""
    for path in sorted(folder.iterdir()):
        if path.is_dir():
            archive(path, into / f"{name}.{path.name}.tar.gz", when)
        elif path.name == NOTE:
            shutil.copy(path, into / f"{name}.build-info.txt")
        else:
            shutil.copy(path, into / path.name)
    sums = {path.name: sha256(path) for path in sorted(into.iterdir())}
    text = "".join(f"{digest}  {file}\n" for file, digest in sums.items())
    (into / f"{name}.sha256").write_text(text)
    return sums | {f"{name}.sha256": sha256(into / f"{name}.sha256")}


def folder_is_whole(folder: Path) -> Result:
    if not folder.is_dir():
        return Result(Error.ERR_FILE_NOT_FOUND, f"there is no folder {folder}")
    programs = [path for path in folder.iterdir() if path.name not in (NOTE, LICENCES)]
    absent = []
    if not programs:
        absent.append("no program")
    if not (folder / NOTE).is_file():
        absent.append(f"no {NOTE} with the source commits, the compiler and the flags")
    if not (folder / LICENCES).is_dir() or not any((folder / LICENCES).iterdir()):
        absent.append(f"no {LICENCES}/ with the licences of everything in the build")
    if absent:
        return Result(Error.ERR_FILE_MISSING_DEPENDENCIES, "; ".join(absent))
    large = [path.name for path in programs if path.stat().st_size >= LARGEST]
    if large:
        text = f"larger than the 2 GiB that a release takes: {', '.join(large)}"
        return Result(Error.ERR_PARAMETER_RANGE_ERROR, text)
    return passed(", ".join(sorted(path.name for path in programs)))


def note_names_commit(folder: Path, commit: str) -> Result:
    if commit in (folder / NOTE).read_text():
        return passed()
    return Result(Error.ERR_INVALID_DATA, f"{NOTE} does not name the commit {commit}")


def nothing_private(folder: Path) -> Result:
    """Every text for tokens and home folders, and every program for the home folder of whoever built it."""
    here = [str(Path.home()).encode(), b"C:\\Users\\", b"/mnt/c/Users/"]
    found = []
    for path in sorted(folder.rglob("*")):
        if not path.is_file():
            continue
        data = path.read_bytes()
        if b"\0" in data[:8192]:
            if any(place in data for place in here):
                found.append(f"{path.name} names a home folder")
            continue
        text = data.decode(errors="replace")
        if SECRET.search(text):
            found.append(f"{path.name} holds what looks like a token or a key")
        if PRIVATE_PATH.search(text):
            found.append(f"{path.name} names a home folder")
    return Result(Error.ERR_INVALID_DATA, "\n".join(found)) if found else passed()


def tag_is_free(hub: GitHub, tag: str) -> Result:
    """A draft has no tag yet, so the releases are read and not only the tags."""
    if any(one["tag_name"] == tag for one in hub.call("GET", "/releases?per_page=100")):
        text = f"{tag} is a release already, and a published file is never replaced: a new build needs a new commit"
        return Result(Error.ERR_ALREADY_EXISTS, text)
    if any(
        one["ref"] == f"refs/tags/{tag}"
        for one in hub.call("GET", f"/git/matching-refs/tags/{tag}")
    ):
        return Result(Error.ERR_ALREADY_EXISTS, f"{tag} is a tag already")
    return passed(tag)


def differing(ours: dict[str, str], theirs: dict[str, str]) -> Result:
    wrong = [
        name
        for name in ours.keys() | theirs.keys()
        if ours.get(name) != theirs.get(name)
    ]
    if wrong:
        text = f"these are not on GitHub as they are here: {', '.join(sorted(wrong))}"
        return Result(Error.ERR_FILE_CORRUPT, text)
    return passed(f"{len(ours)} files")


def host_sums(hub: GitHub, number: int) -> dict[str, str]:
    assets = hub.call("GET", f"/releases/{number}")["assets"]
    return {
        one["name"]: (one.get("digest") or "").removeprefix("sha256:") for one in assets
    }


def upload(hub: GitHub, number: int, path: Path) -> None:
    address = f"https://uploads.github.com/repos/{hub.repository}/releases/{number}/assets?name={path.name}"
    with path.open("rb") as data:
        headers = {
            "Authorization": f"Bearer {hub.token}",
            "Content-Type": "application/octet-stream",
            "Content-Length": str(path.stat().st_size),
        }
        request = urllib.request.Request(
            address, method="POST", data=data, headers=headers
        )
        try:
            with urllib.request.urlopen(request, timeout=1800):
                print(f"  uploaded {path.name}", flush=True)
        except (urllib.error.URLError, TimeoutError) as problem:
            raise Refused(
                http_error(problem), f"{path.name} was not uploaded: {problem}"
            ) from None


def address_of(repository: str, tag: str, name: str) -> str:
    return f"https://github.com/{repository}/releases/download/{tag}/{name}"


def download_sum(hub: GitHub, number: int, name: str, public: bool, tag: str) -> str:
    """The checksum of the file as anyone gets it, or as a member does when the repository is private."""
    if public:
        request = urllib.request.Request(address_of(hub.repository, tag, name))
    else:
        assets = hub.call("GET", f"/releases/{number}")["assets"]
        address = next(one["url"] for one in assets if one["name"] == name)
        request = urllib.request.Request(
            address, headers={"Accept": "application/octet-stream"}
        )
        # Not sent on when GitHub redirects to its file host.
        request.add_unredirected_header("Authorization", f"Bearer {hub.token}")
    digest = hashlib.sha256()
    try:
        with urllib.request.urlopen(request, timeout=600) as answer:
            while piece := answer.read(1 << 20):
                digest.update(piece)
    except (urllib.error.URLError, TimeoutError) as problem:
        raise Refused(
            http_error(problem), f"{name} was not downloaded: {problem}"
        ) from None
    return digest.hexdigest()


def pin_lines(repository: str, tag: str, sums: dict[str, str]) -> str:
    lines = []
    for name, digest in sums.items():
        inline = base64.b64encode(bytes.fromhex(digest)).decode()
        lines.append(
            f'fetchurl {{ url = "{address_of(repository, tag, name)}"; hash = "sha256-{inline}"; }}'
        )
    return "\n".join(lines)


def main(words: list[str]) -> Error:
    parser = Parser("release", __doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument(
        "--repository", required=True, help="where its source is, in the organisation"
    )
    parser.add_argument("--commit", required=True, help="the source commit, in full")
    parser.add_argument(
        "--name",
        required=True,
        help="what the note, the licences and the checksums are named by",
    )
    parser.add_argument(
        "--text", default="", help="one paragraph: what it is, and what runs on it"
    )
    parser.add_check("lay it out and check it; publish nothing")
    options = parser.parse_args(words)
    if not re.fullmatch(re.escape(ORGANISATION) + r"/[\w.-]+", options.repository):
        raise Refused(
            Error.ERR_UNAUTHORIZED,
            f"only a repository of {ORGANISATION} is published to",
        )
    if not re.fullmatch(r"[0-9a-f]{40}", options.commit) or not re.fullmatch(
        r"[\w.-]+", options.name
    ):
        raise Refused(
            Error.ERR_INVALID_PARAMETER,
            "the commit is 40 digits, and the name is one word",
        )
    folder, commit = options.folder.resolve(), options.commit
    found: dict = {}

    def reach() -> Result:
        hub = GitHub(github_token(), options.repository)
        found["hub"], found["public"] = hub, not hub.call("GET", "")["private"]
        return passed("public" if found["public"] else "private, and so is the release")

    def commit_is_there() -> Result:
        found["when"] = found["hub"].call("GET", f"/git/commits/{commit}")["committer"][
            "date"
        ]
        found["tag"] = tag_of(commit, found["when"])
        return passed(found["when"])

    must_fly(
        "preflight",
        [
            Check("the folder is whole", lambda: folder_is_whole(folder)),
            Check(
                "the build note names the commit",
                lambda: note_names_commit(folder, commit),
            ),
            Check("nothing private in it", lambda: nothing_private(folder)),
            Check("GitHub lets us read the repository", reach),
            Check("the source commit is there", commit_is_there),
            Check("the tag is free", lambda: tag_is_free(found["hub"], found["tag"])),
        ],
    )
    hub, tag = found["hub"], found["tag"]
    with tempfile.TemporaryDirectory(prefix="desk-release-") as place:
        into = Path(place)
        sums = lay_out(folder, options.name, found["when"], into)
        print("\n".join(f"{digest}  {name}" for name, digest in sums.items()))
        if options.check:
            text = f"--check: it would publish {len(sums)} files as {tag} of {hub.repository}; nothing was published"
            raise Refused(Error.ERR_UNCONFIGURED, text)
        body = {
            "tag_name": tag,
            "target_commitish": commit,
            "name": tag,
            "prerelease": True,
            "draft": True,
            "body": f"{options.text}\n\n"
            f"- `{options.name}.build-info.txt`: the source commits, the compiler and the flags.\n"
            f"- `{options.name}.sha256`: the checksums. Check them before use.\n"
            f"- `{options.name}.licences.tar.gz`: the licences of everything in the build.",
        }
        number = hub.call("POST", "/releases", body)["id"]
        print(f"\ndraft {number}")
        for name in sums:
            upload(hub, number, into / name)
    said = differing(sums, host_sums(hub, number))
    if said.error is not Error.OK:
        raise Refused(
            said.error,
            f"{said.detail}. The draft {number} is left for a person, and is not public",
        )
    hub.call("PATCH", f"/releases/{number}", {"draft": False})
    print(f"published {tag}\n")

    def downloads() -> Result:
        return differing(
            sums,
            {
                name: download_sum(hub, number, name, found["public"], tag)
                for name in sums
            },
        )

    how = (
        "without a login"
        if found["public"]
        else "with a login, because the repository is private"
    )
    ended = fly(
        "postflight",
        [Check(f"each file downloads as it is here, {how}", downloads)],
        attempts=5,
    )
    print(f"\nTo pin it in flake.nix:\n{pin_lines(hub.repository, tag, sums)}")
    return ended.error
