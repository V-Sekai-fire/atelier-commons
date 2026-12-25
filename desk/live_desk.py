# live_desk.py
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

"""The live desk, the walking skeleton and the long haul: the scripts of client/desk, from this one place.

  desk live-desk status             its three units and its address
  desk live-desk up [--check]       a cluster, a seeded zone, the authority and a bot (live_desk_start.sh)
  desk live-desk down [--check]     stop those three (live_desk_stop.sh)
  desk skeleton [--check]           the desk, then two participants in the client, with a verdict (Windows with WSL)
  desk long-haul <words>            sites an ocean apart on one desk; its words are those of long_haul.sh
  desk long-haul --check            whether the kernel and the machine have what it needs

`up` starts with an empty cluster every time. Others may be using a desk that is up, so look before `down`.
"""

import os
import re
import subprocess
import urllib.error
import urllib.request
from pathlib import Path

import setup
from common import CALLER_PATH, Parser, checkout, machine_program, output, run, table
from error import Error, Refused
from flight import Check, Result, fly, must_fly, passed

UNITS = ["atelier-live-desk-fdb", "atelier-live-desk-netphysd", "atelier-live-desk-bot"]


def port() -> int:
    return int(os.environ.get("LIVE_DESK_PORT", "7483"))


def wrap(words: list, folder: Path) -> Error:
    """Run a script of the tree with its output shown. The pinned programs come first, then the machine's."""
    environment = {**os.environ, "PATH": f"{os.environ['PATH']}:{CALLER_PATH}"}
    result = subprocess.run([str(word) for word in words], cwd=folder, env=environment)
    return Error.ERR_SCRIPT_FAILED if result.returncode else Error.OK


def states() -> dict[str, str]:
    return {
        unit: output(["systemctl", "--user", "is-active", unit], check=False)
        or "unknown"
        for unit in UNITS
    }


def running(found: dict[str, str]) -> Result:
    dead = [unit for unit, state in found.items() if state != "active"]
    return (
        Result(Error.ERR_UNAVAILABLE, f"not running: {', '.join(dead)}")
        if dead
        else passed()
    )


def none_runs(found: dict[str, str]) -> Result:
    alive = [unit for unit, state in found.items() if state == "active"]
    if alive:
        text = f"{', '.join(alive)} runs already; others may be using it. `desk live-desk down` stops it"
        return Result(Error.ERR_ALREADY_IN_USE, text)
    return passed()


def discovery() -> Result:
    """What a client asks first: the hash of the authority's certificate."""
    address = f"http://127.0.0.1:{port() + 1}/cert-hash"
    try:
        with urllib.request.urlopen(address, timeout=5) as answer:
            text = answer.read().decode(errors="replace").strip()
    except (urllib.error.URLError, TimeoutError) as problem:
        return Result(Error.ERR_CANT_CONNECT, f"{address}: {problem}")
    return (
        passed() if text else Result(Error.ERR_INVALID_DATA, f"{address} gave nothing")
    )


def script(name: str) -> Path:
    path = checkout() / "client/desk" / name
    if not path.is_file():
        raise Refused(
            Error.ERR_FILE_NOT_FOUND, f"this checkout has no client/desk/{name}"
        )
    if b"\r" in path.read_bytes() and path.suffix == ".sh":
        text = f"{name} has CR LF line ends and bash refuses it: use a clone made inside Linux"
        raise Refused(Error.ERR_FILE_CORRUPT, text)
    return path


def live_desk(words: list[str]) -> Error:
    parser = Parser("live-desk", __doc__)
    parser.add_argument("action", choices=["up", "down", "status"])
    parser.add_check("say what would be started or stopped")
    options = parser.parse_args(words)
    found = states()
    if options.action == "status":
        print(
            table(["Unit", "State"], [[unit, state] for unit, state in found.items()])
        )
        checks = [
            Check("the units run", lambda: running(found)),
            Check("the authority answers", discovery),
        ]
        return fly("status", checks).error
    if options.action == "down":
        alive = [unit for unit, state in found.items() if state == "active"]
        if not alive:
            print("nothing of it runs")
            return Error.OK
        if options.check:
            raise Refused(
                Error.ERR_UNCONFIGURED,
                f"--check: it would stop {', '.join(alive)}; nothing was stopped",
            )
        ended = wrap(["bash", script("live_desk_stop.sh")], checkout())
        if ended is not Error.OK:
            return ended
        return fly(
            "postflight", [Check("nothing of it runs", lambda: none_runs(states()))]
        ).error
    start = script("live_desk_start.sh")
    must_fly(
        "preflight",
        [
            Check("no live desk runs", lambda: none_runs(found)),
            Check("nix", lambda: passed(machine_program("nix") or "")),
        ],
    )
    if options.check:
        raise Refused(
            Error.ERR_UNCONFIGURED,
            f"--check: it would start {', '.join(UNITS)}; nothing was started",
        )
    ended = wrap(["bash", start], checkout())
    if ended is not Error.OK:
        return ended
    checks = [
        Check("the units run", lambda: running(states())),
        Check("the authority answers", discovery),
    ]
    return fly("postflight", checks, attempts=5).error


def skeleton(words: list[str]) -> Error:
    parser = Parser("skeleton", __doc__)
    parser.add_check("say what is there and what is missing; start nothing")
    options = parser.parse_args(words)
    path = script("walking_skeleton.ps1")
    shell = machine_program("powershell.exe")
    if not shell:
        text = "there is no powershell.exe: the client runs on Windows, so start this in WSL"
        raise Refused(Error.ERR_UNAVAILABLE, text)
    windows = output([machine_program("wslpath") or "wslpath", "-w", path])
    command = [shell, "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", windows]
    result = run(
        [*command, *(["-Check"] if options.check else [])], check=False, timeout=1800
    )
    print(result.stdout)
    verdict = re.search(r"^WALKING_SKELETON_\w+", result.stdout, re.MULTILINE)
    if options.check and result.returncode:
        raise Refused(
            Error.ERR_UNCONFIGURED,
            "a part is missing; the list above says how to get it",
        )
    if not verdict or verdict[0] not in (
        "WALKING_SKELETON_PASS",
        "WALKING_SKELETON_CHECKED",
    ):
        raise Refused(Error.ERR_SCRIPT_FAILED, "the participants did not both pass")
    return Error.OK


def long_haul_ready(machine: setup.Machine) -> list[Check]:
    def programs() -> Result:
        absent = [
            name for name in ("ip", "tc", "nsenter", "awk") if not machine_program(name)
        ]
        if absent:
            return Result(Error.ERR_UNAVAILABLE, f"no {', '.join(absent)}")
        return passed()

    return [
        Check("sudo", lambda: setup.sudo_works(machine)),
        Check("kernel support", lambda: setup.kernel_support(machine)),
        Check("its programs", programs),
    ]


def long_haul(words: list[str]) -> Error:
    if not words or words[0] in ("-h", "--help"):
        Parser("long-haul", __doc__).parse_args(["--help"])
    ready = long_haul_ready(setup.Machine())
    if words == ["--check"]:
        return fly("preflight", ready, every=True).error
    if words[0] == "up":
        must_fly("preflight", ready)
    return wrap(["bash", script("long_haul/long_haul.sh"), *words], checkout())
