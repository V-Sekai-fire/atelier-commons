# documents.py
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

"""Publish the documents, which ship with the web editor in the one deployment of anime-atelier.fly.dev.

  desk documents --check             build, gate and scan the commit; deploy nothing
  desk documents                     the same, deploy, compare every live file, and write the release's row
  desk documents --live              only compare what is live with what this commit builds
  desk documents --rollback          put the image of the release before back; it builds nothing
  desk documents --rollback v42      the image of that release

The commit is the one checked out here, and it must be on main. It is deployed from a clone of the desk's own, by
the flake's .#atelier-deploy. The gates `documentation` and `editor` must pass on it; one that passed is not run again.
"""

import concurrent.futures
import datetime
import hashlib
import json
import os
import re
import subprocess
import tempfile
import urllib.error
import urllib.request
import zipfile
from collections.abc import Callable
from pathlib import Path

from common import (
    CALLER_PATH,
    SECRET,
    STATE,
    Parser,
    checkout,
    github_token,
    nix,
    output,
    redact,
    run,
    token_from,
)
from error import Error, Refused
from flight import Check, Result, fly, must_fly, passed
from gate_groups import only_one, prepare_clone
from github import connect, http_error
from land import PRIVATE_PATH, run_gates

APPLICATION = "anime-atelier"
SITE = f"https://{APPLICATION}.fly.dev"
GATES = ["documentation", "editor"]
FRONTS = ["", "documents/", "style-guide/", "commons/"]
RECORD = "layers/vsekaiCommons/documentation/README.md"
HOME = STATE / "Documents"
# What the gate's list of names does not look for.
PRIVATE = {
    "a token or a key": SECRET,
    "a home folder": PRIVATE_PATH,
    "a private host": re.compile(r"\b[a-z0-9-]+\.(?:ts\.net|flycast)\b", re.IGNORECASE),
    "a private address": re.compile(
        r"\b(?:10\.\d{1,3}|192\.168|172\.(?:1[6-9]|2\d|3[01])|100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\.\d{1,3}\.\d{1,3}\b"
    ),
    "a mail address": re.compile(
        r"[A-Za-z0-9._%+-]+@(?!users\.noreply\.github\.com)[A-Za-z0-9-]+(?:\.[A-Za-z]{2,})+"
    ),
}


def fly_token() -> str:
    return token_from("bao-fly-token", "FLY_API_TOKEN", "--app", APPLICATION)


def flyctl(*words: str, token: str) -> str:
    environment = {
        "FLY_API_TOKEN": token,
        "FLY_SEND_METRICS": "0",
        "FLY_NO_UPDATE_CHECK": "1",
    }
    return output(
        ["flyctl", *words, "--app", APPLICATION],
        environment=environment,
        error=Error.ERR_QUERY_FAILED,
    )


def releases(token: str) -> list[dict]:
    """Those that completed, the newest first."""
    found = json.loads(flyctl("releases", "--image", "--json", token=token))
    whole = [one for one in found if one["Status"] == "complete" and one["ImageRef"]]
    return sorted(whole, key=lambda one: -one["Version"])


def live_images(token: str) -> set[str]:
    found = json.loads(flyctl("machines", "list", "--json", token=token))
    images = [machine["image_ref"] for machine in found]
    return {f"{one['registry']}/{one['repository']}:{one['tag']}" for one in images}


def target(found: list[dict], live: set[str], wanted: str | None) -> dict:
    """The release to go back to: the named one, or the newest whose image is not the one that is live."""
    if wanted:
        choices = [one for one in found if f"v{one['Version']}" == wanted]
    else:
        choices = [one for one in found if one["ImageRef"] not in live]
    if not choices:
        raise Refused(
            Error.ERR_DOES_NOT_EXIST,
            f"there is no release {wanted or 'before this one'} to go back to",
        )
    if choices[0]["ImageRef"] in live:
        raise Refused(
            Error.ERR_ALREADY_EXISTS, f"the image of {wanted} is live already"
        )
    return choices[0]


def texts_of(folder: Path):
    """Every text a reader can get from the bundle: the files, the text of each PDF, and the inside of each EPUB."""
    for path in sorted(path for path in folder.rglob("*") if path.is_file()):
        name = str(path.relative_to(folder))
        if path.suffix == ".pdf":
            with tempfile.NamedTemporaryFile(suffix=".txt") as text:
                run(["pdftotext", path, text.name])
                yield name, Path(text.name).read_text(errors="replace")
            yield name, output(["pdfinfo", path])
        elif path.suffix == ".epub":
            with zipfile.ZipFile(path) as inside:
                for part in inside.namelist():
                    yield f"{name}: {part}", inside.read(part).decode(errors="replace")
        elif b"\0" not in (data := path.read_bytes())[:8192]:
            yield name, data.decode(errors="replace")


def scan(folder: Path) -> Result:
    found, count = [], 0
    for name, text in texts_of(folder):
        count += 1
        for what, pattern in PRIVATE.items():
            hit = pattern.search(text)
            if hit:
                # A token is not repeated here.
                said = "" if pattern is SECRET else f": {hit[0]}"
                found.append(f"{name} holds {what}{said}")
    if not count:
        return Result(
            Error.ERR_FILE_MISSING_DEPENDENCIES, f"there is no text in {folder}"
        )
    return (
        Result(Error.ERR_INVALID_DATA, "\n".join(found))
        if found
        else passed(f"{count} texts")
    )


def fetch(address: str) -> bytes:
    try:
        with urllib.request.urlopen(address, timeout=60) as answer:
            return answer.read()
    except (urllib.error.URLError, TimeoutError) as problem:
        raise Refused(http_error(problem), f"{address}: {problem}") from None


def live_is(folder: Path, get: Callable[[str], bytes] = fetch) -> Result:
    """Every file of the bundle, as the site serves it."""
    names = sorted(
        str(path.relative_to(folder)) for path in folder.rglob("*") if path.is_file()
    )
    if not names:
        return Result(
            Error.ERR_FILE_MISSING_DEPENDENCIES, f"there is no file in {folder}"
        )

    def differs(name: str) -> bool:
        ours = hashlib.sha256((folder / name).read_bytes()).digest()
        return hashlib.sha256(get(f"{SITE}/{name}")).digest() != ours

    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        wrong = [name for name, bad in zip(names, pool.map(differs, names)) if bad]
    if wrong:
        text = f"{len(wrong)} of {len(names)} live files are not those of this commit: {', '.join(wrong[:5])}"
        return Result(Error.ERR_INVALID_DATA, text)
    return passed(f"{len(names)} files")


def fronts_answer(get: Callable[[str], bytes] = fetch) -> Result:
    empty = [name for name in FRONTS if not get(f"{SITE}/{name}")]
    return (
        Result(Error.ERR_INVALID_DATA, f"nothing at {empty}")
        if empty
        else passed("the editor and three sets")
    )


def record(text: str, version: int, image: str, commit: str, day: str) -> str:
    """The table of releases with the new one first, and the way back pointing at the one before it."""
    rows = re.findall(r"^\| \d{4}-\d\d-\d\d \| .*$", text, re.MULTILINE)
    before = re.search(r"\| (v\d+) +\| `([^`]+)` \|$", rows[0]) if rows else None
    if not before:
        raise Refused(
            Error.ERR_PARSE_ERROR, f"there is no table of releases in {RECORD}"
        )
    if f"| v{version} " in text:
        raise Refused(Error.ERR_ALREADY_EXISTS, f"v{version} is in {RECORD} already")
    text = text.replace(
        rows[0],
        f"| {day} | `{commit[:7]}` | v{version}     | `{image}` |\n{rows[0]}",
        1,
    )
    text = re.sub(r"To put release v\d+ back", f"To put release {before[1]} back", text)
    return re.sub(r"(--image )registry\.fly\.io/[\w.:/-]+", rf"\g<1>{before[2]}", text)


def deploy(folder: Path, tokens: dict[str, str], words: list, log: Path) -> None:
    """Its output goes to a file with nothing secret in it, and its end is shown when it fails."""
    environment = {
        **os.environ,
        **tokens,
        "PATH": f"{os.environ['PATH']}:{CALLER_PATH}",
        "FLY_SEND_METRICS": "0",
    }
    print(f"deploying; the log is {log}", flush=True)
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open("w") as handle:
        process = subprocess.Popen(
            [str(word) for word in words],
            cwd=folder,
            env=environment,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            errors="replace",
        )
        for line in process.stdout:
            handle.write(redact(line))
        failed = process.wait()
    if failed:
        end = "\n".join(log.read_text().splitlines()[-20:])
        raise Refused(
            Error.ERR_SCRIPT_FAILED,
            f"the deploy failed; look at the site before anything else:\n{end}",
        )


def roll_back(wanted: str | None, check: bool, source: Path) -> Error:
    found: dict = {}

    def choose() -> Result:
        found["token"] = fly_token()
        found["to"] = target(
            releases(found["token"]), live_images(found["token"]), wanted
        )
        return passed(f"v{found['to']['Version']} of {found['to']['CreatedAt']}")

    def settings() -> Result:
        there = (source / "editor/fly.toml").is_file()
        return (
            passed()
            if there
            else Result(Error.ERR_FILE_NOT_FOUND, "there is no editor/fly.toml here")
        )

    must_fly(
        "preflight",
        [
            Check("the deployment's settings", settings),
            Check("a release to go back to", choose),
        ],
    )
    image = found["to"]["ImageRef"]
    if check:
        text = f"--check: it would deploy {image} (v{found['to']['Version']}); nothing was deployed"
        raise Refused(Error.ERR_UNCONFIGURED, text)
    log = HOME / f"Rollback-{datetime.datetime.now():%Y%m%dT%H%M%S}.log"
    words = ["flyctl", "deploy", "--app", APPLICATION, "--image", image]
    deploy(source / "editor", {"FLY_API_TOKEN": found["token"]}, words, log)

    def image_is_live() -> Result:
        live = live_images(found["token"])
        return (
            passed()
            if live == {image}
            else Result(Error.ERR_INVALID_DATA, f"live are {', '.join(sorted(live))}")
        )

    return fly(
        "postflight",
        [
            Check("that image is live", image_is_live),
            Check("the site answers", fronts_answer),
        ],
    ).error


def build(folder: Path) -> Path:
    words = nix("build", "--no-link", "--print-out-paths", ".#documentation_site")
    return Path(output(words, folder=folder, timeout=3600).splitlines()[-1])


def publish(source: Path, check: bool) -> Error:
    commit = output(["git", "rev-parse", "HEAD"], folder=source)
    tokens: dict[str, str] = {}

    def on_main() -> Result:
        tokens["GH_TOKEN"] = github_token()
        state = connect().call("GET", f"/compare/{commit}...main")["status"]
        if state in ("identical", "ahead"):
            return passed(commit[:8])
        return Result(
            Error.ERR_UNAUTHORIZED, f"{commit[:8]} is not on main; land it first"
        )

    def fly_answers() -> Result:
        tokens["FLY_API_TOKEN"] = fly_token()
        return passed(f"v{releases(tokens['FLY_API_TOKEN'])[0]['Version']} is live")

    def nothing_uncommitted() -> Result:
        changed = output(["git", "status", "--porcelain"], folder=source)
        return (
            Result(Error.ERR_INVALID_DATA, f"not committed:\n{changed}")
            if changed
            else passed()
        )

    must_fly(
        "preflight",
        [
            Check("nothing uncommitted here", nothing_uncommitted),
            Check("the commit is on main", on_main),
            Check("fly.io lets us read the releases", fly_answers),
        ],
    )
    folder = HOME / "Checkout"
    prepare_clone(folder, source, commit)
    run_gates(folder, commit, GATES)
    site = build(folder)
    must_fly("bundle", [Check("nothing private in it", lambda: scan(site))])
    if check:
        raise Refused(
            Error.ERR_UNCONFIGURED,
            f"--check: it would deploy {commit[:8]}; nothing was deployed",
        )
    # The gates can take longer than a token lives.
    tokens["GH_TOKEN"], tokens["FLY_API_TOKEN"] = github_token(), fly_token()
    now = datetime.datetime.now(datetime.UTC)
    deploy(
        folder,
        tokens,
        nix("run", ".#atelier-deploy"),
        HOME / f"Deploy-{now:%Y%m%dT%H%M%S}.log",
    )
    checks = [
        Check("every live file is the one built", lambda: live_is(site)),
        Check("the site answers", fronts_answer),
    ]
    ended = fly("postflight", checks, attempts=3)
    newest = releases(tokens["FLY_API_TOKEN"])[0]
    path = source / RECORD
    path.write_text(
        record(
            path.read_text(),
            newest["Version"],
            newest["ImageRef"],
            commit,
            f"{now:%Y-%m-%d}",
        )
    )
    print(
        f"v{newest['Version']} is in {RECORD} here: commit it on a branch and land it"
    )
    if ended.error is not Error.OK:
        print("`desk documents --rollback` puts the release before back")
    return ended.error


def main(words: list[str]) -> Error:
    parser = Parser("documents", __doc__)
    parser.add_argument(
        "--live",
        action="store_true",
        help="only compare the live files with this commit's",
    )
    parser.add_argument(
        "--rollback",
        nargs="?",
        const="",
        metavar="vN",
        help="go back to the release before, or vN",
    )
    parser.add_check("everything but the deploy")
    options = parser.parse_args(words)
    source = checkout()
    if options.live:
        site = build(source)
        checks = [
            Check("nothing private in it", lambda: scan(site)),
            Check("every live file is the one built", lambda: live_is(site)),
            Check("the site answers", fronts_answer),
        ]
        return fly("live", checks, every=True).error
    HOME.mkdir(parents=True, exist_ok=True)
    with only_one(HOME / "lock", "another deploy runs on this desk"):
        if options.rollback is not None:
            return roll_back(options.rollback or None, options.check, source)
        return publish(source, options.check)
