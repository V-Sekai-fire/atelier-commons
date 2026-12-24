# store_proof.py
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

"""The proofs that `setup` ends with. Each asks from the outside, and none reads what setup itself wrote."""

import atexit
import grp
import os
import pwd
import re
import secrets
import shutil
import tempfile
import time
from collections.abc import Callable
from dataclasses import dataclass, field
from pathlib import Path

from common import machine_program, nix, not_there, output, redact, run
from error import Error, Refused
from flight import Check, Result, passed

CACHE = "https://v-sekai-fire.cachix.org"
SOCKET = "/var/cache/sccache-nix/store.sock"
PUBLISHED = "avbd-guest"  # in lib.publishedOutputs, and small
FILES = 6


def build_processes(processes: Path = Path("/proc")) -> set[int]:
    """The sessions that nix's build users have now: one for each build."""
    try:
        users = {pwd.getpwnam(name).pw_uid for name in grp.getgrnam("nixbld").gr_mem}
    except KeyError:
        return set()
    found = set()
    for folder in processes.glob("[0-9]*"):
        try:
            if folder.stat().st_uid in users:
                found.add(
                    int((folder / "stat").read_text().rsplit(")", 1)[1].split()[3])
                )
        except (OSError, IndexError):
            continue  # it ended while we looked
    return found


def builds_survived(before: set[int], after: set[int]) -> Result:
    if not before:
        return passed("none was running")
    left = before & after
    if not left:
        return Result(
            Error.ERR_INVALID_DATA,
            f"{len(before)} builds ran before the daemon's restart and none of them after it",
        )
    return passed(f"{len(left)} of {len(before)}")


def fetch(source: Path, store: str) -> str:
    """Fetch the published guest into an empty store, with building off and only the system's own nix settings, so
    that neither this machine's store nor a person's settings can stand in for the cache. The path it has."""
    path = output(nix("eval", "--raw", f"{source}#{PUBLISHED}.outPath"), timeout=300)
    program = Path(machine_program("nix") or "nix").parent / "nix-store"
    words = [program, "--store", store, "--realise", "--max-jobs", "0", path]
    system_only = {"NIX_USER_CONF_FILES": "/dev/null", "NIX_CONFIG": ""}
    result = run(words, environment=system_only, check=False, timeout=300)
    if result.returncode:
        error = not_there(result.stderr) or Error.ERR_CANT_ACQUIRE_RESOURCE
        end = redact(result.stderr).strip()[-300:]
        raise Refused(error, f"the cache {CACHE} did not give {path}: {end}")
    return path


def signed_by(path: str, key: str, store: str) -> bool:
    words = ["store", "verify", "--no-trust", "--store", store, path]
    if run(nix(*words), check=False).returncode:
        return False  # its bytes are not those that its hash names
    words = ["store", "verify", "--no-contents", "--sigs-needed", "1"]
    words += ["--option", "trusted-public-keys", key, "--store", store, path]
    return run(nix(*words), check=False).returncode == 0


def from_the_cache(
    source: Path, key: str, fetch: Callable = fetch, signed: Callable = signed_by
) -> Result:
    folder = Path(tempfile.mkdtemp(prefix="desk-setup-", dir="/var/tmp"))
    store = f"local?root={folder}"
    try:
        path = fetch(source, store)
        if not signed(path, key, store):
            return Result(
                Error.ERR_FILE_CORRUPT, f"{path} came, and not with our signature"
            )
        return passed(f"{Path(path).name}, signed by {key.split(':')[0]}")
    finally:
        run(["chmod", "-R", "u+w", folder], check=False)  # a store is read-only
        shutil.rmtree(folder, ignore_errors=True)


def compile_as(
    user: str, folder: Path, socket: str, sudo: list[str]
) -> tuple[int, int]:
    """Compile the sources in `folder` through the store as one build user; the hits and the misses."""
    compiler = os.environ.get("DESK_COMPILER", "")
    settings = {
        "PATH": f"{compiler}:{os.environ['PATH']}",
        "HOME": str(folder / user),
        "SCCACHE_DIRECT": "false",
        "SCCACHE_REDIS_TTL": "3600",
        "SCCACHE_REDIS_ENDPOINT": f"redis+unix://localhost{socket}",
        "SCCACHE_SERVER_UDS": str(folder / user / "server.sock"),
    }
    script = (
        'mkdir -p "$HOME" && cd "$1" && sccache --start-server >/dev/null && '
        'for file in *.cpp; do sccache g++ -O2 -std=c++20 -c "$file" -o "$HOME/${file%.cpp}.o" || exit 1; done; '
        'chmod -R a+rX "$HOME"; sccache --show-stats; sccache --stop-server >/dev/null'
    )
    words = [f"{name}={value}" for name, value in settings.items()]
    text = output(
        [
            *sudo,
            "env",
            "-i",
            *words,
            shutil.which("bash"),
            "-c",
            script,
            "compile",
            folder / "sources",
        ],
        timeout=180,
    )
    counts = [
        re.search(rf"^{name}\s+(\d+)", text, re.MULTILINE)
        for name in ("Cache hits", "Cache misses")
    ]
    if None in counts:
        raise Refused(
            Error.ERR_QUERY_FAILED, f"sccache gave no count of its hits:\n{text[-500:]}"
        )
    return int(counts[0][1]), int(counts[1][1])


def build_users() -> list[str]:
    """Three of nix's own build users: the last, because nix gives out the first ones first."""
    users = grp.getgrnam("nixbld").gr_mem[-3:]
    if len(users) < 3:
        raise Refused(Error.ERR_UNCONFIGURED, "the group nixbld has not three users")
    return users


@dataclass
class Sharing:
    """Sources nobody compiled before, so the first user cannot hit and the second can hit only what the first left."""

    users: list[str]
    compile_as: Callable[[str], tuple[int, int]]
    objects: Callable[[str], bytes]
    restart: Callable[[], None]
    first: bytes = field(default=b"")

    def second_user_hits(self) -> Result:
        hits, misses = self.compile_as(self.users[0])
        if hits or misses != FILES:
            return Result(
                Error.ERR_INVALID_DATA,
                f"the first user had {hits} hits and {misses} misses on {FILES} new files, so the store does not say what it did",
            )
        self.first = self.objects(self.users[0])
        return self.all_from_the_store(self.users[1])

    def survives_a_restart(self) -> Result:
        self.restart()
        return self.all_from_the_store(self.users[2])

    def all_from_the_store(self, user: str) -> Result:
        hits, misses = self.compile_as(user)
        if misses or hits != FILES:
            return Result(
                Error.ERR_INVALID_DATA,
                f"another build user had {hits} hits of {FILES}: the store is not shared",
            )
        if not self.first or self.objects(user) != self.first:
            return Result(
                Error.ERR_FILE_CORRUPT,
                "the objects that came from the store are not those that were put there",
            )
        return passed(f"{hits} of {FILES} files, identical")


def write_sources(folder: Path) -> None:
    (folder / "sources").mkdir(parents=True)
    for number in range(FILES):
        name = f"proof_{secrets.token_hex(8)}"
        text = f'#include <map>\n#include <string>\nstd::map<std::string, int> {name};\nint of_{name}() {{ {name}["a"] = {number}; return {name}.size(); }}\n'
        (folder / "sources" / f"file_{number}.cpp").write_text(text)
    folder.chmod(0o1777)


def sharing_checks() -> list[Check]:
    folder = Path("/var/tmp") / f"desk-setup-{os.getpid()}"
    sudo = machine_program("sudo") or "sudo"
    group = str(grp.getgrnam("nixbld").gr_gid)

    def objects(user: str) -> bytes:
        return b"".join(
            path.read_bytes() for path in sorted((folder / user).glob("*.o"))
        )

    def restart() -> None:
        run([sudo, "systemctl", "restart", "sccache-store"])
        for _ in range(60):
            time.sleep(0.5)
            if run([sudo, "test", "-S", SOCKET], check=False).returncode == 0:
                return
        raise Refused(Error.ERR_TIMEOUT, "the store made no socket after its restart")

    sharing = Sharing(
        build_users(),
        lambda user: compile_as(
            user, folder, SOCKET, [sudo, "-u", user, "-g", f"#{group}"]
        ),
        objects,
        restart,
    )

    atexit.register(run, [sudo, "rm", "-rf", folder], check=False)

    def second() -> Result:
        write_sources(folder)
        return sharing.second_user_hits()

    return [
        Check("two build users share the compiler store", second),
        Check("the store survives a restart", sharing.survives_a_restart),
    ]
