# gate_groups.py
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

"""Run the gates of one commit in groups side by side, and read them as one table.

  desk gates run <commit> [gate...]            start them; with no names, every gate
  desk gates run <commit> --group "a b" --group "c d"   say yourself what runs together
  desk gates wait <commit>                     wait; end at the first failure, with that gate's reason
  desk gates status [commit]                   the merged table; the last run when no commit is named
  desk gates stop <commit>                     stop what `run` started for that commit
  desk gates run <commit> --check              say what would start, and start nothing

Each group has a clone of its own and its own XDG_STATE_HOME, because the gates lock their state folder and build in
their working tree. The clones are under ~/.local/state/atelier-desk/Gates and are used again by the next run; a group
that is still running is left alone and another clone is taken. Each group is a systemd user unit named
Gates-group-<number>, so it outlives the terminal. No other clone and no other unit is ever touched.
"""

import contextlib
import fcntl
import json
import os
import re
import shutil
import time
from dataclasses import dataclass, field
from pathlib import Path

from common import (
    CALLER_PATH,
    STATE,
    Parser,
    checkout,
    machine_program,
    output,
    redact,
    run,
    table,
)
from error import Error, Refused

HOME = STATE / "Gates"
# Gates that share a cold build are together, so two groups do not compile the same thing at once. A gate that is not
# named here goes to the group with the fewest.
TOGETHER = [
    [
        "clang-format",
        "no_fnv",
        "one_order",
        "desk",
        "layers",
        "four_forms",
        "spatial_fabric_model",
        "documentation",
    ],
    ["clang-tidy", "netphysd-seal", "netphys-tools", "tick-lanes"],
    [
        "fdb-runtime",
        "fdb-runtime-asan",
        "netphysd-flow",
        "netphysd-flow-asan",
        "netphysd-flow-sim",
        "tidepool",
        "vis-gate",
        "feed-gate",
    ],
    [
        "spatial_fabric",
        "web_socket",
        "web_transport_unreliable",
        "reverse_proxy_overlay",
        "fdbserver-lib",
        "fdb-sidecar",
        "guestrv",
    ],
]
ROW = re.compile(r"^\| `([^`]+)` \| ([^|]*?) \| ([^|]*?) \|$", re.MULTILINE)


# The patterns that tell what failed, for the member that says it. `timeout` ends a step with 124.
WHY = [
    (re.compile(r"^-- FAILED, exit 124: ", re.MULTILINE), Error.ERR_TIMEOUT),
    (
        re.compile(
            r"undefined reference to|undefined symbol|collect2: error|linker command failed"
        ),
        Error.ERR_LINK_FAILED,
    ),
    (
        re.compile(r"\.(c|cc|cpp|h|hpp):\d+:\d+: (fatal )?error: "),
        Error.ERR_COMPILATION_FAILED,
    ),
]


@dataclass
class GateRow:
    """OK, ERR_BUSY while it runs, ERR_SKIP before it, ERR_UNAVAILABLE when its group ended without its verdict, and
    otherwise the member that says what failed."""

    error: Error
    reason: str
    taken: str
    group: int

    @property
    def is_over(self) -> bool:
        return self.error not in (Error.ERR_BUSY, Error.ERR_SKIP)

    def __str__(self) -> str:
        return self.error.name + (f": {self.reason}" if self.reason else "")


def read_row(written: str, taken: str, log: Path, running: bool, group: int) -> GateRow:
    """One row of the table that gates/run.py writes, whose words are matched here and nowhere else."""
    if written == "pass":
        return GateRow(Error.OK, "", taken, group)
    if written == "**FAIL**":
        text = tail_of(log, 2_000_000)
        error = next(
            (member for pattern, member in WHY if pattern.search(text)),
            Error.ERR_SCRIPT_FAILED,
        )
        failed = re.search(r"^-- FAILED, exit \d+: (.*)$", text, re.MULTILINE)
        return GateRow(
            error,
            f"the step `{failed[1]}` failed" if failed else "it ended early",
            taken,
            group,
        )
    if written not in ("running", "not run", "stopped"):
        raise Refused(
            Error.ERR_PARSE_ERROR,
            f"gates/run.py wrote a result that this does not know: {written}",
        )
    if written == "stopped" or not running:
        return GateRow(
            Error.ERR_UNAVAILABLE,
            "its group ended before it gave a result",
            taken,
            group,
        )
    if written == "running":
        return GateRow(
            Error.ERR_BUSY, " ".join(["it runs", progress(log)]).strip(), taken, group
        )
    return GateRow(Error.ERR_SKIP, "it waits for the one before it", taken, group)


@dataclass
class Group:
    number: int
    gates: list[str]
    state: Path  # its XDG_STATE_HOME for this run, which also holds output.log and exit

    @property
    def unit(self) -> str:
        return f"Gates-group-{self.number}.service"


@dataclass
class Run:
    commit: str
    subject: str
    folder: Path
    groups: list[Group] = field(default_factory=list)


def divide(names: list[str], most: int) -> list[list[str]]:
    groups = [[gate for gate in together if gate in names] for together in TOGETHER]
    groups = [group for group in groups if group]
    for gate in names:
        if not any(gate in group for group in groups):
            if len(groups) < most:
                groups.append([gate])
            else:
                min(groups, key=len).append(gate)
    while len(groups) > most:
        smallest = min(groups, key=len)
        groups.remove(smallest)
        min(groups, key=len).extend(smallest)
    return groups


def unit_is_active(unit: str) -> bool:
    return output(["systemctl", "--user", "is-active", unit], check=False) in (
        "active",
        "activating",
        "deactivating",
    )


def known_gates(source: Path, commit: str) -> list[str]:
    paths = output(
        ["git", "ls-tree", "--name-only", commit, "gates/"], folder=source
    ).splitlines()
    return [
        Path(path).stem
        for path in paths
        if path.endswith(".sh") and Path(path).name != "lib.sh"
    ]


def resolve(source: Path, commit: str) -> str:
    result = run(
        ["git", "rev-parse", "--verify", "--quiet", f"{commit}^{{commit}}"],
        folder=source,
        check=False,
    )
    if result.returncode:
        raise Refused(Error.ERR_DOES_NOT_EXIST, f"{source} has no commit {commit}")
    return result.stdout.strip()


def save(started: Run) -> None:
    record = {
        "commit": started.commit,
        "subject": started.subject,
        "groups": [
            {"number": group.number, "gates": group.gates} for group in started.groups
        ],
    }
    (started.folder / "run.json").write_text(json.dumps(record, indent=1))


def load(folder: Path) -> Run:
    record = json.loads((folder / "run.json").read_text())
    groups = [
        Group(entry["number"], entry["gates"], folder / f"Group-{entry['number']}")
        for entry in record["groups"]
    ]
    return Run(record["commit"], record["subject"], folder, groups)


def runs(home: Path) -> list[Run]:
    """Every run on record, the newest first."""
    return [
        load(path.parent) for path in sorted(home.glob("Runs/*/run.json"), reverse=True)
    ]


def find_run(commit: str | None, home: Path = HOME) -> Run:
    for each in runs(home):
        if commit is None or each.commit.startswith(commit):
            return each
    raise Refused(
        Error.ERR_DOES_NOT_EXIST,
        "no run yet"
        if commit is None
        else f"no run of {commit}; `desk gates run {commit}` starts one",
    )


def rows(each: Run, active=unit_is_active) -> dict[str, GateRow]:
    """A gate whose unit ended without a verdict for it has none, and is never a pass."""
    found = {}
    for group in each.groups:
        last = group.state / "atelier-gates/last"
        summary = last / "summary.md"
        said = (
            {
                gate: (written, taken)
                for gate, written, taken in ROW.findall(summary.read_text())
            }
            if summary.is_file()
            else {}
        )
        running = active(group.unit) and not (group.state / "exit").exists()
        for gate in group.gates:
            written, taken = said.get(gate, ("not run", ""))
            found[gate] = read_row(
                written, taken, last / f"{gate}.log", running, group.number
            )
    return found


def progress(log: Path) -> str:
    """The last [step/steps] that ninja printed."""
    steps = re.findall(r"\[(\d+/\d+)", tail_of(log, 20000))
    return f"step {steps[-1]}" if steps else ""


def merged_table(each: Run, found: dict[str, GateRow]) -> str:
    passed = sum(row.error is Error.OK for row in found.values())
    lines = [[f"`{gate}`", row, row.taken, row.group] for gate, row in found.items()]
    title = f"Gates at `{each.commit[:8]}` ({each.subject}): {passed} of {len(found)} passed"
    return f"{title}\n\n{table(['Gate', 'Result', 'Time', 'Group'], lines)}\n\nLogs: {each.folder}"


def tail_of(path: Path, size: int) -> str:
    if not path.is_file():
        return ""
    with path.open("rb") as handle:
        handle.seek(max(0, path.stat().st_size - size))
        return redact(handle.read().decode(errors="replace"))


def reason(each: Run, gate: str) -> str:
    """The step that failed and what it printed last, from the gate's own log."""
    group = next(group for group in each.groups if gate in group.gates)
    log = group.state / f"atelier-gates/last/{gate}.log"
    text = tail_of(log, 2_000_000)
    if not text:
        return f"{gate} left no log. The end of its group's output:\n{tail_of(group.state / 'output.log', 3000)}"
    failed = re.search(r"^-- FAILED, exit \d+: (.*)$", text, re.MULTILINE)
    if not failed:
        return f"{gate} ended early. The end of {log}:\n" + "\n".join(
            text.splitlines()[-25:]
        )
    before = text[: failed.start()].splitlines()
    start = max(
        (index for index, line in enumerate(before) if line == f"== {failed[1]}"),
        default=0,
    )
    return (
        f"{gate}: {failed[0].removeprefix('-- ')}\n"
        + "\n".join(before[start:][-25:])
        + f"\nLog: {log}"
    )


def prepare_clone(folder: Path, source: Path, commit: str) -> None:
    if not (folder / ".git").is_dir():
        shutil.rmtree(folder, ignore_errors=True)
        folder.parent.mkdir(parents=True, exist_ok=True)
        run(
            [
                "git",
                "clone",
                "--quiet",
                "--no-hardlinks",
                "--no-checkout",
                "-c",
                "core.autocrlf=false",
                source,
                folder,
            ]
        )
    run(["git", "fetch", "--quiet", "--no-tags", source, commit], folder=folder)
    run(["git", "worktree", "prune"], folder=folder)
    run(["git", "checkout", "--quiet", "--force", "--detach", commit], folder=folder)
    run(
        ["git", "clean", "-fdq"], folder=folder
    )  # a fetched build folder is ignored by git and stays
    dirty = output(["git", "status", "--porcelain"], folder=folder)
    if dirty:
        raise Refused(
            Error.ERR_INVALID_DATA, f"{folder} is not clean at {commit[:8]}:\n{dirty}"
        )


@contextlib.contextmanager
def only_one(path: Path, message: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Refused(Error.ERR_LOCKED, message) from None
        yield


def start(
    source: Path, commit: str, divided: list[list[str]], home: Path = HOME
) -> Run:
    commit = resolve(source, commit)
    with only_one(home / "lock", "another run is being started; try again in a minute"):
        folder = (
            home
            / "Runs"
            / f"{time.strftime('%Y%m%dT%H%M%S')}-{commit[:12]}-{os.getpid()}"
        )
        started = Run(
            commit,
            output(["git", "log", "-1", "--format=%s", commit], folder=source),
            folder,
        )
        number = 0
        for gates in divided:
            number += 1
            while unit_is_active(Group(number, [], folder).unit):
                number += 1
            started.groups.append(Group(number, gates, folder / f"Group-{number}"))
        for group in started.groups:
            prepare_clone(home / f"Checkout-{group.number}", source, commit)
            group.state.mkdir(parents=True)
        save(started)
        for group in started.groups:
            start_unit(started, group, home / f"Checkout-{group.number}")
    return started


def start_unit(started: Run, group: Group, clone: Path) -> None:
    run(["systemctl", "--user", "reset-failed", group.unit], check=False)
    script = '"$DESK_NIX" --extra-experimental-features "nix-command flakes" run .#gates -- "$@" > "$XDG_STATE_HOME/output.log" 2>&1; echo $? > "$XDG_STATE_HOME/exit"'
    run(
        [
            "systemd-run",
            "--user",
            "--quiet",
            "--collect",
            f"--unit={group.unit}",
            f"--description=Gates of {started.commit[:8]}, group {group.number}",
            f"--working-directory={clone}",
            f"--setenv=PATH={CALLER_PATH}",
            f"--setenv=XDG_STATE_HOME={group.state}",
            f"--setenv=DESK_NIX={machine_program('nix')}",
            shutil.which("bash"),
            "-c",
            script,
            "gates",
            *group.gates,
        ]
    )


def stop(each: Run) -> None:
    for group in each.groups:
        # A group's number is used again, so only a unit that still works for this run is stopped.
        described = output(
            ["systemctl", "--user", "show", "-p", "Description", "--value", group.unit],
            check=False,
        )
        if (
            unit_is_active(group.unit)
            and f"Gates of {each.commit[:8]}," in described
            and not (group.state / "exit").exists()
        ):
            run(["systemctl", "--user", "stop", group.unit])
            print(f"stopped {group.unit}")


def wait(each: Run, active=unit_is_active, pause: float = 5) -> tuple[Error, str]:
    """OK and the table when every gate passed; at the first that did not, the table and that gate's reason."""
    said = None
    while True:
        found = rows(each, active)
        bad = [
            gate
            for gate, row in found.items()
            if row.is_over and row.error is not Error.OK
        ]
        if bad:
            return (
                found[bad[0]].error,
                f"{merged_table(each, found)}\n\n{reason(each, bad[0])}",
            )
        if all(row.error is Error.OK for row in found.values()):
            return Error.OK, merged_table(each, found)
        now = {gate: row.error for gate, row in found.items()}
        if said is not None:
            for gate, error in now.items():
                if error is not said[gate]:
                    print(f"{time.strftime('%H:%M')} {gate}: {found[gate]}", flush=True)
        said = now
        time.sleep(pause)


def passed_already(commit: str, names: list[str], home: Path = HOME) -> dict[str, Run]:
    """Gates that a run on record passed at exactly this commit."""
    found = {}
    for each in runs(home):
        if each.commit == commit:
            for gate, row in rows(each).items():
                if row.error is Error.OK and gate in names:
                    found.setdefault(gate, each)
    return found


def check_names(names: list[str], known: list[str]) -> None:
    unknown = [name for name in names if name not in known]
    if unknown:
        raise Refused(
            Error.ERR_DOES_NOT_EXIST,
            f"no gate named {', '.join(unknown)} at that commit; it has: {', '.join(known)}",
        )


def main(words: list[str]) -> Error:
    parser = Parser("gates", __doc__)
    parser.add_argument("action", choices=["run", "wait", "status", "stop"])
    parser.add_argument("commit", nargs="?")
    parser.add_argument("gates", nargs="*", metavar="gate")
    parser.add_argument(
        "--group",
        action="append",
        metavar='"gate gate"',
        help="gates that run one after another in one clone",
    )
    parser.add_argument(
        "--most",
        type=int,
        default=3,
        help="the most groups to make by itself (default 3)",
    )
    parser.add_check("say what would start, and start nothing")
    options = parser.parse_args(words)
    if options.action == "status":
        each = find_run(options.commit)
        print(merged_table(each, rows(each)))
        return Error.OK
    if not options.commit:
        parser.error(f"`{options.action}` needs a commit")
    source = checkout()
    commit = resolve(source, options.commit)
    if options.action == "stop":
        stop(find_run(commit))
        return Error.OK
    if options.action == "wait":
        error, text = wait(find_run(commit))
        print(text)
        return error
    known = known_gates(source, commit)
    if options.group and options.gates:
        parser.error("name gates or give groups, not both")
    divided = (
        [group.split() for group in options.group]
        if options.group
        else divide(options.gates or known, options.most)
    )
    check_names([gate for group in divided for gate in group], known)
    for number, group in enumerate(divided, 1):
        print(f"group {number}: {' '.join(group)}")
    if options.check:
        print(
            f"--check: {len(divided)} units would start at {commit[:8]}; nothing was started"
        )
        return Error.ERR_UNCONFIGURED
    started = start(source, commit, divided)
    print(
        f"running {', '.join(group.unit for group in started.groups)} at {commit[:8]}\n`desk gates wait {commit[:8]}` waits for them"
    )
    return Error.OK
