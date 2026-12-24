# setup.py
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

"""Bring a Linux or WSL machine to the state of this desk.

  desk setup --check                  every preflight check and every item, present or missing; changes nothing
  desk setup                          preflight, the changes that are missing, postflight
  desk setup --trust-user <name>      also let this user name caches and sandbox settings (close to root for nix)
  desk setup --without-tokens         a machine that will not push, publish or deploy

What it puts in place: the organisation's public binary cache with its key, and the optional sandbox path of the
compiler store, in the system's nix configuration; and the compiler store as a system service (.#sccache-store). It
asks sudo for each change, keeps a dated copy of each file it edits, and restarts the nix daemon only when its
configuration changed. The daemon's restart leaves running builds alone, and the postflight proves that it did.

The preflight stops at its first failure, before anything is touched, and does not repair: it says what a person has
to do. --root <folder> reads and writes the files under that folder instead, starts no service, and is for tests.
"""

import json
import os
import re
import shutil
import tempfile
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path

import store_proof
from common import Parser, checkout, machine_program, nix, redact, run, token_from
from error import Error, Refused
from flight import Check, Result, fly, must_fly, passed
from github import http_error

CACHE = "https://v-sekai-fire.cachix.org"
KEY = "v-sekai-fire.cachix.org-1:b2uWQYl8iPUltinfIEu3H699pMnr18QiTRQR8N+br0M="
SAYS = "https://app.cachix.org/api/v1/cache/v-sekai-fire"
SANDBOX_PATH = "/var/cache/sccache-nix?"
STORE_LINK = "/nix/var/nix/gcroots/sccache-store"
UNIT = "/etc/systemd/system/sccache-store.service"
STORE_LIMIT = 80 * 10**9  # what the store may grow to
DISK_BESIDE = 20 * 10**9
MEMORY = 15 * 10**9  # the store may take 8 GB of it


@dataclass
class Answer:
    error: Error
    text: str = ""

    @property
    def fine(self) -> bool:
        return self.error is Error.OK


class Machine:
    """This machine, or the folder that stands for one in a test. The checks see it only through this."""

    def __init__(self, folder: str = "/"):
        self.folder = Path(folder)
        self.real = self.folder == Path("/")

    def path(self, name: str) -> Path:
        return self.folder / name.lstrip("/")

    def read(self, name: str) -> str:
        path = self.path(name)
        return path.read_text() if path.is_file() else ""

    def run(self, *command: str, timeout: float = 60) -> Answer:
        found = (
            machine_program(command[0]) if command[0] in ("nix", "sudo") else command[0]
        )
        if not found:
            return Answer(Error.ERR_UNAVAILABLE, f"there is no {command[0]}")
        try:
            result = run(
                [found, *command[1:]], check=False, timeout=timeout, folder=Path.home()
            )
        except Refused as refusal:
            return Answer(refusal.error, str(refusal))
        text = (result.stdout + result.stderr).strip()
        return Answer(Error.ERR_SCRIPT_FAILED if result.returncode else Error.OK, text)

    def as_root(self, *command: str) -> str:
        words = list(command)
        if self.real and os.geteuid():
            words = [machine_program("sudo") or "sudo", *words]
        return run(words).stdout

    def fetch(self, address: str) -> Answer:
        request = urllib.request.Request(
            address, headers={"User-Agent": "desk-setup"}
        )  # Python's own is refused
        try:
            with urllib.request.urlopen(request, timeout=20) as answer:
                return Answer(Error.OK, answer.read().decode())
        except (urllib.error.URLError, TimeoutError) as error:
            return Answer(http_error(error), str(error))

    def write(self, name: str, text: str) -> None:
        """Replace a file, with a dated copy of what was there beside it."""
        path = self.path(name)
        with tempfile.NamedTemporaryFile("w", prefix="desk-setup-") as new:
            new.write(text)
            new.flush()
            if path.exists():
                self.as_root(
                    "cp", "-p", path, f"{path}.before-{time.strftime('%Y%m%dT%H%M%S')}"
                )
            self.as_root("mkdir", "-p", path.parent)
            self.as_root("cp", new.name, path)
            self.as_root("chmod", "644", path)
        print(f"  wrote {path}")


# Preflight: can this start? Each is given the machine and only looks.


def is_linux_with_systemd(machine: Machine) -> Result:
    release = machine.read("/proc/sys/kernel/ostype").strip()
    if release != "Linux":
        return Result(
            Error.ERR_UNAVAILABLE, "this is not Linux. On Windows run it inside WSL"
        )
    if not machine.path("/run/systemd/system").is_dir():
        return Result(
            Error.ERR_UNCONFIGURED,
            "systemd does not run here. In WSL put `[boot]` and `systemd=true` in /etc/wsl.conf, then `wsl --shutdown`",
        )
    return passed(
        "WSL"
        if "microsoft" in machine.read("/proc/sys/kernel/osrelease").lower()
        else ""
    )


def nix_is_there(machine: Machine) -> Result:
    answer = machine.run("nix", "--version")
    if not answer.fine:
        return Result(
            Error.ERR_UNAVAILABLE,
            "nix is not installed: https://nixos.org/download, the multi-user form",
        )
    return passed(answer.text.splitlines()[-1])


def daemon_answers(machine: Machine) -> Result:
    answer = machine.run(
        "nix",
        "--extra-experimental-features",
        "nix-command",
        "store",
        "info",
        "--store",
        "daemon",
        timeout=30,
    )
    if answer.fine:
        return passed()
    error = (
        Error.ERR_TIMEOUT
        if answer.error is Error.ERR_TIMEOUT
        else Error.ERR_CANT_CONNECT
    )
    return Result(
        error,
        f"the nix daemon does not answer; `sudo systemctl status nix-daemon` says why: {redact(answer.text)[-200:]}",
    )


def flakes_are_on(machine: Machine) -> Result:
    answer = machine.run("nix", "eval", "--expr", "builtins ? getFlake")
    if not answer.fine or not answer.text.endswith("true"):
        return Result(
            Error.ERR_UNCONFIGURED,
            "flakes are off: put `experimental-features = nix-command flakes` in /etc/nix/nix.conf",
        )
    return passed()


def sandbox_is_on(machine: Machine) -> Result:
    answer = machine.run(
        "nix",
        "--extra-experimental-features",
        "nix-command",
        "config",
        "show",
        "sandbox",
    )
    if not answer.fine or answer.text.splitlines()[-1:] != ["true"]:
        return Result(
            Error.ERR_UNCONFIGURED,
            "nix builds without its sandbox: put `sandbox = true` in /etc/nix/nix.conf",
        )
    return passed()


def sudo_works(machine: Machine) -> Result:
    if machine.run("sudo", "-n", "true").fine:
        return passed()
    return Result(
        Error.ERR_UNAUTHORIZED,
        "sudo is not there or would ask for a password now: run `sudo -v` first, in this terminal",
    )


def build_group(machine: Machine) -> Result:
    if not re.search(r"^nixbld:", machine.read("/etc/group"), re.MULTILINE):
        return Result(
            Error.ERR_UNCONFIGURED,
            "there is no group nixbld, so nix is not the multi-user form that the store needs",
        )
    return passed()


def room_on_disk(machine: Machine) -> Result:
    free = shutil.disk_usage(
        machine.folder / "nix" if (machine.folder / "nix").exists() else machine.folder
    ).free
    needed = DISK_BESIDE + (0 if machine.path(UNIT).exists() else STORE_LIMIT)
    if free < needed:
        return Result(
            Error.ERR_FILE_CANT_WRITE,
            f"{free / 1e9:.0f} GB are free under /nix and {needed / 1e9:.0f} GB are needed: the store may grow to 80 GB",
        )
    return passed(f"{free / 1e9:.0f} GB free")


def enough_memory(machine: Machine) -> Result:
    found = re.search(
        r"^MemTotal:\s+(\d+) kB", machine.read("/proc/meminfo"), re.MULTILINE
    )
    size = int(found[1]) * 1024 if found else 0
    if size < MEMORY:
        return Result(
            Error.ERR_OUT_OF_MEMORY,
            f"{size / 1e9:.0f} GB of memory, and 16 GB are needed. WSL's share is `memory=` in .wslconfig",
        )
    return passed(f"{size / 1e9:.0f} GB")


def kernel_support(machine: Machine) -> Result:
    """What `status` (BPF) and `long-haul` (namespaces, netem, fq) use."""
    lacking = []
    for name, path in (
        ("BPF types (/sys/kernel/btf)", "/sys/kernel/btf/vmlinux"),
        ("network namespaces", "/proc/self/ns/net"),
    ):
        if not machine.path(path).exists():
            lacking.append(name)
    release = machine.read("/proc/sys/kernel/osrelease").strip()
    listed = machine.read(f"/lib/modules/{release}/modules.dep") + machine.read(
        f"/lib/modules/{release}/modules.builtin"
    )
    lacking += [name for name in ("sch_netem", "sch_fq") if f"/{name}.ko" not in listed]
    if lacking:
        return Result(
            Error.ERR_UNAVAILABLE,
            f"the kernel {release} has no {', '.join(lacking)}; install its modules, or a kernel that has them",
        )
    return passed()


def cache_answers(machine: Machine) -> Result:
    answer = machine.fetch(SAYS)
    if not answer.fine:
        return Result(answer.error, f"{SAYS}: {answer.text}")
    said = json.loads(answer.text)
    if KEY not in said.get("publicSigningKeys", []):
        return Result(
            Error.ERR_INVALID_DATA,
            "the cache publishes another signing key than the one configured here. Do not trust either before a person knows why",
        )
    return (
        passed()
        if said.get("isPublic")
        else Result(Error.ERR_UNAUTHORIZED, "the cache is not public any more")
    )


def token_program(name: str, variable: str, *arguments: str) -> Result:
    """Says only that a token came."""
    token_from(name, variable, *arguments)
    return passed("a token came; it is not shown")


def git_address(machine: Machine) -> Result:
    if not machine.run("git", "config", "--global", "user.email").text.endswith(
        "@users.noreply.github.com"
    ):
        # The address itself is not printed.
        return Result(
            Error.ERR_UNCONFIGURED,
            "git would put no address or a private one on commits: `git config --global user.email <name>@users.noreply.github.com`",
        )
    return passed("a noreply address")


def preflight(machine: Machine, tokens: bool) -> list[Check]:
    checks = [
        Check("Linux with systemd", lambda: is_linux_with_systemd(machine)),
        Check("nix", lambda: nix_is_there(machine)),
        Check("the nix daemon answers", lambda: daemon_answers(machine)),
        Check("flakes", lambda: flakes_are_on(machine)),
        Check("the build sandbox", lambda: sandbox_is_on(machine)),
        Check("sudo", lambda: sudo_works(machine)),
        Check("the build users' group", lambda: build_group(machine)),
        Check("free disk", lambda: room_on_disk(machine)),
        Check("memory", lambda: enough_memory(machine)),
        Check(
            "kernel support for status and long-haul", lambda: kernel_support(machine)
        ),
        Check("the binary cache and its key", lambda: cache_answers(machine)),
        Check("git's address", lambda: git_address(machine)),
    ]
    if tokens:
        checks += [
            Check(
                "bao-mint-github",
                lambda: token_program(
                    "bao-mint-github",
                    "GH_TOKEN",
                    "--owner",
                    "V-Sekai-fire",
                    "--token-only",
                ),
            ),
            Check(
                "bao-fly-token",
                lambda: token_program(
                    "bao-fly-token", "FLY_API_TOKEN", "--app", "anime-atelier"
                ),
            ),
        ]
    return checks


# The items: what is there, and what puts it there.


def settings_file(machine: Machine) -> str:
    """Where a person's own nix settings go: the file nix.conf includes, or nix.conf itself."""
    included = re.search(
        r"^!?include\s+(\S*custom\S*)", machine.read("/etc/nix/nix.conf"), re.MULTILINE
    )
    return f"/etc/nix/{Path(included[1]).name}" if included else "/etc/nix/nix.conf"


def setting(machine: Machine, name: str) -> set[str]:
    text = machine.read("/etc/nix/nix.conf")
    if settings_file(machine) != "/etc/nix/nix.conf":
        text += "\n" + machine.read(settings_file(machine))
    lines = re.findall(rf"^\s*(?:extra-)?{name}\s*=\s*(.*)$", text, re.MULTILINE)
    return {word for line in lines for word in line.split("#")[0].split()}


CACHE_LINES = f"""
# The organisation's public binary cache. It is named here because the daemon ignores a cache that only a user names.
extra-substituters = {CACHE}
extra-trusted-substituters = {CACHE}
extra-trusted-public-keys = {KEY}
"""
SANDBOX_LINES = f"""
# The compiler store of the FoundationDB builds (nix-dev.md). The ? makes it optional.
extra-sandbox-paths = {SANDBOX_PATH}
"""
TRUST_LINES = """
# May name its own caches and sandbox settings. This is close to root for anything nix does.
extra-trusted-users = %s
"""


def cache_item(machine: Machine) -> bool:
    return all(
        CACHE in {word.rstrip("/") for word in setting(machine, name)}
        for name in ("substituters", "trusted-substituters")
    ) and KEY in setting(machine, "trusted-public-keys")


def sandbox_item(machine: Machine) -> bool:
    return bool(
        {SANDBOX_PATH, SANDBOX_PATH.rstrip("?")} & setting(machine, "sandbox-paths")
    )


def trust_item(machine: Machine, user: str) -> bool:
    return user in setting(machine, "trusted-users")


def store_user(machine: Machine) -> bool:
    return bool(
        re.search(r"^sccache-store:", machine.read("/etc/passwd"), re.MULTILINE)
    )


def store_unit(machine: Machine, wanted: str) -> bool:
    return machine.read(UNIT) == wanted if wanted else bool(machine.read(UNIT))


def store_program(machine: Machine) -> bool:
    link = machine.path(STORE_LINK)
    return link.is_symlink() and Path(os.readlink(link)).exists()


def store_runs(machine: Machine) -> bool:
    return all(
        machine.run("systemctl", word, "sccache-store").fine
        for word in ("is-active", "is-enabled")
    )


def items(machine: Machine, wanted_unit: str, trust: str | None) -> dict[str, bool]:
    found = {
        "the binary cache and its key in nix's configuration": cache_item(machine),
        "the store's path in the build sandbox": sandbox_item(machine),
        "the store's user": store_user(machine),
        "the store's program": store_program(machine),
        "the store's service file": store_unit(machine, wanted_unit),
    }
    if machine.real:
        found["the store's service, enabled and running"] = store_runs(machine)
    if trust:
        found[f"{trust} as a trusted user of nix"] = trust_item(machine, trust)
    return found


def change(machine: Machine, wanted_unit: str, trust: str | None, build_store) -> bool:
    """Put in place what is missing. True when nix's configuration changed."""
    added = ""
    if not cache_item(machine):
        added += CACHE_LINES
    if not sandbox_item(machine):
        added += SANDBOX_LINES
    if trust and not trust_item(machine, trust):
        added += TRUST_LINES % trust
    if not wanted_unit:
        print(
            "  the compiler store is not in this checkout's flake yet, so it is left out: it comes with branch compiler-cache"
        )
        added = added.replace(SANDBOX_LINES, "")
    if added:
        name = settings_file(machine)
        machine.write(name, machine.read(name).rstrip("\n") + "\n" + added)
    if wanted_unit:
        set_up_store(machine, wanted_unit, build_store)
    return bool(added)


def set_up_store(machine: Machine, wanted_unit: str, build_store) -> None:
    again = False
    if not store_user(machine):
        if machine.real:
            machine.as_root(
                "useradd",
                "--system",
                "--no-create-home",
                "--gid",
                "nixbld",
                "sccache-store",
            )
        else:
            machine.write(
                "/etc/passwd",
                machine.read("/etc/passwd") + "sccache-store:x:997:30000::/:/bin/sh\n",
            )
    program = build_store()
    link = machine.path(STORE_LINK)
    if not store_program(machine) or os.readlink(link) != program:
        machine.as_root("mkdir", "-p", link.parent)
        machine.as_root("ln", "-sfn", program, link)
        print(f"  linked {link}")
        again = True
    if not store_unit(machine, wanted_unit):
        machine.write(UNIT, wanted_unit)
        again = True
    if machine.real and (again or not store_runs(machine)):
        machine.as_root("systemctl", "daemon-reload")
        machine.as_root("systemctl", "enable", "sccache-store")
        machine.as_root("systemctl", "restart", "sccache-store")
        print("  started sccache-store")


def main(words: list[str]) -> Error:
    parser = Parser("setup", __doc__)
    parser.add_check("report each check and item, and change nothing")
    parser.add_argument("--trust-user", metavar="NAME")
    parser.add_argument(
        "--without-tokens",
        action="store_true",
        help="do not ask the desk's token programs for a token",
    )
    parser.add_argument(
        "--root", default="/", help="a folder that stands for the machine, in a test"
    )
    options = parser.parse_args(words)
    source = checkout()
    machine = Machine(options.root)
    file = source / "packaging/sccache-store/sccache-store.service"
    wanted_unit = file.read_text() if file.is_file() else ""

    def build_store() -> str:
        return run(
            [*nix("build", ".#sccache-store", "--no-link", "--print-out-paths")],
            folder=source,
        ).stdout.strip()

    def report() -> Error:
        found = items(machine, wanted_unit, options.trust_user)
        for name, there in found.items():
            print(
                f"Item {name}... {'OK' if there else Error.ERR_UNCONFIGURED.name + ': it is not there; `desk setup` puts it there'}"
            )
        if not wanted_unit:
            print(
                "This checkout's flake has no .#sccache-store yet: it comes with branch compiler-cache. So the service file was\nonly looked for, and not compared."
            )
        return Error.OK if all(found.values()) else Error.ERR_UNCONFIGURED

    if options.check:
        first = (
            fly(
                "preflight", preflight(machine, not options.without_tokens), every=True
            ).error
            if machine.real
            else Error.OK
        )
        print()
        there = report()
        print(
            "\n--check: nothing was changed. The postflight runs only after a change, because it restarts the store"
        )
        return there if first is Error.OK else first
    if machine.real:
        must_fly("preflight", preflight(machine, not options.without_tokens))
    if all(items(machine, wanted_unit, options.trust_user).values()):
        report()
        print("\neverything is there; nothing was changed")
        return Error.OK
    builds, left = set(), set()
    if change(machine, wanted_unit, options.trust_user, build_store) and machine.real:
        builds = store_proof.build_processes()
        machine.as_root("systemctl", "restart", "nix-daemon")
        left = store_proof.build_processes()
        print("  restarted nix-daemon")
    print()
    there = report()
    if not machine.real:
        return there
    checks = [
        Check(
            "the builds that ran are still running",
            lambda: store_proof.builds_survived(builds, left),
        ),
        Check(
            "every item is there",
            lambda: passed()
            if there is Error.OK
            else Result(there, "see the list above"),
        ),
        Check("the nix daemon answers", lambda: daemon_answers(machine)),
        Check(
            "a program comes from the cache, signed, with building off",
            lambda: store_proof.from_the_cache(source, KEY),
        ),
    ]
    if wanted_unit:
        checks += store_proof.sharing_checks()
    return fly("postflight", checks, attempts=3).error
