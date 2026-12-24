# desk.py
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

"""Every procedure of this desk, as one command.

  nix run .#desk -- list                 what there is
  nix run .#desk -- <command> --help     one of them
  nix run .#desk -- <command> --check    for one that changes a machine or GitHub: say what it would do

The last line of each is how it ended, as a member of Godot's `Error`: OK, or the member that fits best with its
reason. A --check that finds everything in place ends OK, and one that finds something to do ERR_UNCONFIGURED.
"""

import importlib
import signal
import sys

from error import Error, Refused

# Command -> its module, or a function in one, and what it does in one line. The last says that it has a --check.
COMMANDS = {
    "setup": (
        "setup",
        "bring a Linux or WSL machine to the state of this desk: cache, compiler store, sandbox",
        True,
    ),
    "status": (
        "status",
        "what this machine is doing: programs, services, gate runs, compiler store, simulators",
        False,
    ),
    "gates": (
        "gate_groups",
        "run the gates of a commit in groups side by side, and read them as one table",
        True,
    ),
    "fetch": (
        "fetch",
        "bring GitHub's branches into this checkout's origin/ refs",
        False,
    ),
    "land": (
        "land",
        "rebase a branch onto main, check it, gate it, push it, and prove that main is what was gated",
        True,
    ),
    "release": (
        "release",
        "publish a folder of programs as a GitHub release, with checksums and licences",
        True,
    ),
    "documents": (
        "documents",
        "gate, scan and deploy the documents, check the live pages, or roll back",
        True,
    ),
    "engine": (
        "engine",
        "build the client's engine from its pinned commits, ready for `release`",
        True,
    ),
    "live-desk": (
        "live_desk.live_desk",
        "start, stop or look at the live desk: a cluster, the authority and a bot",
        True,
    ),
    "skeleton": (
        "live_desk.skeleton",
        "the live desk and two participants in the client, with a verdict",
        True,
    ),
    "long-haul": (
        "live_desk.long_haul",
        "sites an ocean apart, simulated on one desk",
        True,
    ),
    "issues": ("triage.issues", "the open issues", False),
    "pulls": ("triage.pulls", "the open pull requests, and whether each merges", False),
    "self-test": (
        "self_test",
        "every command's offline checks, and the faults planted for them",
        False,
    ),
}


def listing() -> str:
    lines = [
        f"{name:<11}{text}{' [--check]' if changes else ''}"
        for name, (_, text, changes) in COMMANDS.items()
    ]
    return "\n".join(lines)


def main(words: list[str]) -> Error:
    if words[:1] == ["list"]:
        print(listing())
        return Error.OK
    if not words or words[0] in ("-h", "--help", "help"):
        print(f"{__doc__}\n{listing()}")
        return Error.OK
    if words[0] not in COMMANDS:
        print(listing())
        raise Refused(Error.ERR_METHOD_NOT_FOUND, f"there is no command {words[0]}")
    module, _, function = COMMANDS[words[0]][0].partition(".")
    return getattr(importlib.import_module(module), function or "main")(words[1:])


def ended(words: list[str]) -> Error:
    """The one place where a command's end is turned into its last line."""
    reason = ""
    try:
        error = main(words)
    except Refused as refusal:
        error, reason = refusal.error, f": {refusal}"
    except SystemExit:  # argparse, after --help
        error = Error.OK
    except KeyboardInterrupt:
        error, reason = Error.ERR_SKIP, ": stopped before its end"
    print(f"\n{error.name}{reason}", flush=True)
    if reason.count("\n"):
        print(error.name, flush=True)
    return error


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    sys.exit(ended(sys.argv[1:]).value)
