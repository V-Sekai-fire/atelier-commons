# engine.py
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

"""Build the engine that the client runs on, from the commits pinned in desk/engine.nix.

  desk engine --check          what would be compiled and what fetched; compile nothing
  desk engine [--jobs 4]       build it, which takes hours, and check the folder that comes out

The output is the folder that `desk release` publishes, and the command for that is printed at the end. For a new
engine: merge into a branch of V-Sekai-fire/godot-4-8-stable and push it, then change the commit, its time, its parts
and its hash in desk/engine.nix.
"""

import shutil
from pathlib import Path

from common import Parser, checkout, nix, output, run
from error import Error, Refused
from flight import Check, Result, fly, must_fly, passed
from release import folder_is_whole, note_names_commit, nothing_private

PROGRAM = "client-engine-custom-build"
ROOM = 30 * 10**9


def is_windows_program(path: Path) -> bool:
    data = path.read_bytes()
    at = int.from_bytes(data[0x3C:0x40], "little")
    return data[:2] == b"MZ" and data[at : at + 6] == b"PE\0\0\x64\x86"


def programs_are_whole(folder: Path) -> Result:
    found = sorted(folder.glob("*.exe"))
    wrong = [path.name for path in found if not is_windows_program(path)]
    if len(found) != 2 or wrong:
        text = f"not two programs for Windows on x86_64: {[path.name for path in found]}, wrong: {wrong}"
        return Result(Error.ERR_FILE_CORRUPT, text)
    return passed()


def main(words: list[str]) -> Error:
    parser = Parser("engine", __doc__)
    parser.add_argument(
        "--jobs", type=int, default=4, help="how many processors it may use"
    )
    parser.add_check("say what would be compiled; compile nothing")
    options = parser.parse_args(words)
    source = checkout()
    found: dict = {}

    def pins() -> Result:
        """Nix reads the pins, and fetches none of the sources for it."""
        name = f".#{PROGRAM}"
        for key in ("commit", "repository"):
            found[key] = output(
                nix("eval", "--raw", f"{name}.{key}"), folder=source, timeout=600
            )
        found["there"] = output(
            nix("eval", "--raw", f"{name}.outPath"), folder=source, timeout=600
        )
        return passed(found["commit"])

    def room() -> Result:
        free = shutil.disk_usage("/nix/store").free
        if free < ROOM:
            return Result(
                Error.ERR_FILE_CANT_WRITE,
                f"{free / 1e9:.0f} GB free, and it needs {ROOM / 1e9:.0f}",
            )
        return passed(f"{free / 1e9:.0f} GB free")

    must_fly("preflight", [Check("the pins", pins), Check("room for the build", room)])
    if options.check:
        if Path(found["there"]).is_dir():
            return fly_result(Path(found["there"]), found)
        plan = run(
            nix("build", "--dry-run", f".#{PROGRAM}"), folder=source, timeout=600
        ).stderr
        print(plan.strip())
        raise Refused(
            Error.ERR_UNCONFIGURED, "--check: it is not built; nothing was compiled"
        )
    command = nix(
        "build",
        "--no-link",
        "--print-out-paths",
        "--cores",
        str(options.jobs),
        f".#{PROGRAM}",
    )
    print("building; `desk status` shows the compilers", flush=True)
    folder = Path(
        output(command, folder=source, error=Error.ERR_COMPILATION_FAILED).splitlines()[
            -1
        ]
    )
    return fly_result(folder, found)


def fly_result(folder: Path, found: dict) -> Error:
    checks = [
        Check("the folder is whole", lambda: folder_is_whole(folder)),
        Check("two programs for Windows", lambda: programs_are_whole(folder)),
        Check(
            "the build note names the commit",
            lambda: note_names_commit(folder, found["commit"]),
        ),
        Check("nothing private in it", lambda: nothing_private(folder)),
    ]
    ended = fly("postflight", checks).error
    if ended is Error.OK:
        repository = found["repository"].removeprefix("https://github.com/")
        print(
            f"\nTo publish it:\n  nix run .#desk -- release {folder} --repository {repository} "
            f"--commit {found['commit']} --name windows-editor-double --check"
        )
    return ended
