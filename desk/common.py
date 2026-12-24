# common.py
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

"""What every command shares: running programs, the desk's token programs, the checkout, and tables."""

import argparse
import os
import re
import shutil
import subprocess
from pathlib import Path

from error import Error, Refused

ORGANISATION = "V-Sekai-fire"
REPOSITORY = f"{ORGANISATION}/atelier-commons"
# The wrapper in flake.nix puts only pinned programs on PATH and leaves the caller's here. Three kinds of program
# must come from the machine: nix (its daemon's own version), sudo (setuid), and the desk's token programs.
CALLER_PATH = os.environ.get("DESK_CALLER_PATH") or os.environ.get("PATH", "")
STATE = (
    Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    / "atelier-desk"
)
SECRET = re.compile(
    r"gh[oprsu]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|FlyV1 [A-Za-z0-9_+/=,-]{12,}|\bf[mo][0-9]_[A-Za-z0-9_+/=,-]{12,}"
    r"|\bhvs\.[A-Za-z0-9_-]{20,}|\bAKIA[0-9A-Z]{16}\b|\bsk-[A-Za-z0-9_-]{20,}|\bxox[abprs]-[A-Za-z0-9-]{10,}"
    r"|\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|-----BEGIN [A-Z ]*PRIVATE KEY-----"
)


# What git and the token programs print when the other end is not there, as opposed to when it says no.
NOT_THERE = [
    (
        re.compile(
            r"Could not resolve host|Name or service not known|name resolution",
            re.IGNORECASE,
        ),
        Error.ERR_CANT_RESOLVE,
    ),
    (re.compile(r"timed out", re.IGNORECASE), Error.ERR_TIMEOUT),
    (
        re.compile(
            r"Connection (refused|reset)|Failed to connect|unreachable|\b50[0-9]\b",
            re.IGNORECASE,
        ),
        Error.ERR_CANT_CONNECT,
    ),
]


def not_there(text: str) -> Error | None:
    return next((error for pattern, error in NOT_THERE if pattern.search(text)), None)


def redact(text: str) -> str:
    return SECRET.sub("[redacted]", re.sub(r"://[^@/\s]*@", "://", text))


def run(
    command: list,
    *,
    folder: Path | None = None,
    environment: dict | None = None,
    given: str | None = None,
    check: bool = True,
    timeout: float | None = None,
    error: Error = Error.ERR_SCRIPT_FAILED,
) -> subprocess.CompletedProcess:
    """Run a program with its output captured. A failure is a Refused that carries the end of its output."""
    words = [str(word) for word in command]
    try:
        result = subprocess.run(
            words,
            cwd=folder,
            env={**os.environ, **(environment or {})},
            capture_output=True,
            text=True,
            errors="replace",
            timeout=timeout,
            **(
                {"input": given} if given is not None else {"stdin": subprocess.DEVNULL}
            ),
        )
    except FileNotFoundError:
        raise Refused(
            Error.ERR_UNAVAILABLE, f"there is no program {words[0]}"
        ) from None
    except subprocess.TimeoutExpired:
        raise Refused(
            Error.ERR_TIMEOUT,
            f"{Path(words[0]).name} {' '.join(words[1:3])} did not end in {timeout:.0f} s",
        ) from None
    if check and result.returncode:
        end = "\n".join(
            redact(result.stderr or result.stdout).strip().splitlines()[-12:]
        )
        raise Refused(
            not_there(end) or error,
            f"{Path(words[0]).name} {' '.join(words[1:3])} failed:\n{end}",
        )
    return result


def output(command: list, **options) -> str:
    return run(command, **options).stdout.strip()


def machine_program(name: str) -> str | None:
    return shutil.which(
        name,
        path=f"{CALLER_PATH}:{Path.home()}/.local/bin:/nix/var/nix/profiles/default/bin:/run/wrappers/bin:/usr/bin:/usr/sbin",
    )


def nix(*arguments: str) -> list[str]:
    program = machine_program("nix")
    if not program:
        raise Refused(Error.ERR_UNAVAILABLE, "nix is not on this machine's PATH")
    return [program, "--extra-experimental-features", "nix-command flakes", *arguments]


def token_from(program: str, variable: str, *arguments: str) -> str:
    """A token from the environment or from the desk's token program. The caller keeps it out of command lines."""
    if os.environ.get(variable):
        return os.environ[variable]
    found = machine_program(program)
    if not found:
        raise Refused(
            Error.ERR_UNAVAILABLE,
            f"this desk has no {program}, which mints the token this command needs; install it or set {variable}.",
        )
    # The program runs on the machine's own interpreter, not on the pinned one.
    result = run(
        [found, *arguments], environment={"PATH": CALLER_PATH}, check=False, timeout=60
    )
    token = result.stdout.strip()
    if result.returncode or len(token) < 20:
        said = redact(result.stderr).strip()[-300:]
        raise Refused(
            not_there(said) or Error.ERR_UNAUTHORIZED,
            f"{program} gave no token: {said}",
        )
    return token


def github_token() -> str:
    return token_from(
        "bao-mint-github", "GH_TOKEN", "--owner", ORGANISATION, "--token-only"
    )


def checkout() -> Path:
    """The checkout of this repository that the command was started in."""
    result = run(["git", "rev-parse", "--show-toplevel"], check=False)
    if result.returncode:
        raise Refused(
            Error.ERR_FILE_NOT_FOUND,
            "run this from a checkout of the repository (git here says: "
            + result.stderr.strip().splitlines()[-1]
            + ")",
        )
    root = Path(result.stdout.strip())
    if not (root / "gates/run.py").is_file():
        raise Refused(
            Error.ERR_FILE_NOT_FOUND, f"{root} is not a checkout of {REPOSITORY}"
        )
    return root


class Parser(argparse.ArgumentParser):
    """A command's words. What it cannot read is a Refused like any other."""

    def __init__(self, command: str, text: str):
        super().__init__(
            prog=f"desk {command}",
            description=text,
            formatter_class=argparse.RawDescriptionHelpFormatter,
        )

    def error(self, message: str):
        raise Refused(
            Error.ERR_INVALID_PARAMETER,
            f"{message}; `{self.prog} --help` says what it takes",
        )

    def add_check(self, text: str) -> None:
        """A check that finds everything in place ends OK, and one that finds something to do ERR_UNCONFIGURED."""
        self.add_argument("--check", action="store_true", help=text)


def table(headings: list[str], rows: list[list[str]]) -> str:
    lines = [headings, ["---"] * len(headings), *rows]
    return "\n".join(
        "| " + " | ".join(str(cell) for cell in line) + " |" for line in lines
    )
