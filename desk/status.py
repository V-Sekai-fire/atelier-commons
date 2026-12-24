# status.py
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

"""What this machine is doing: a five-second sample, and what the desk's services and workers are at.

  desk status              everything
  desk status --quick      without the five-second sample

Only the sample and the compiler store need sudo, and only a sudo that asks for no password is used. Without it the
rest is still printed. It reads and changes nothing.
"""

import os
import re
import shutil
from collections import Counter
from pathlib import Path

import gate_groups
from common import Parser, machine_program, output, run, table
from error import Error, Refused

SOCKET = "/var/cache/sccache-nix/store.sock"
SAMPLE_SECONDS = 5
SAMPLE = (
    "profile:hz:99 { @[comm] = count(); } interval:s:%d { exit(); }" % SAMPLE_SECONDS
)
OURS = re.compile(r"^(atelier-|Gates-|gate|docs-|Engine|Long)", re.IGNORECASE)


def root(*command: str, timeout: float = 20) -> str | None:
    """The output of a command run as root, or None when sudo would ask or is not there."""
    sudo = machine_program("sudo")
    if not sudo:
        return None
    result = run([sudo, "-n", *command], check=False, timeout=timeout)
    return result.stdout if result.returncode == 0 else None


def read_sample(text: str, processors: int) -> list[list[str]]:
    """Samples by program as a share of one processor. The kernel's idle threads are all `idle`."""
    counts = Counter()
    for name, count in re.findall(r"^@\[(.*)\]: (\d+)$", text, re.MULTILINE):
        counts["idle" if name.startswith("swapper") else name] += int(count)
    total = sum(counts.values())
    return [
        [name, f"{100 * processors * count / total:.0f}%"]
        for name, count in counts.most_common(14)
    ]


def programs() -> str:
    text = root(
        shutil.which("bpftrace") or "bpftrace",
        "-e",
        SAMPLE,
        timeout=SAMPLE_SECONDS + 25,
    )
    if not text:
        return "no sample: it needs `sudo` without a password (`sudo -v` first), and a kernel with BPF"
    return table(
        ["Program", "Of one processor"], read_sample(text, os.cpu_count() or 1)
    )


def gigabytes(size: float) -> str:
    return f"{size / 1e9:.1f} GB"


def machine() -> str:
    memory = dict(
        re.findall(
            r"^(\w+):\s+(\d+) kB$", Path("/proc/meminfo").read_text(), re.MULTILINE
        )
    )
    total, free = int(memory["MemTotal"]) * 1024, int(memory["MemAvailable"]) * 1024
    disk = shutil.disk_usage("/nix" if Path("/nix").exists() else "/")
    load = " ".join(f"{value:.1f}" for value in os.getloadavg())
    return table(
        ["What", "Now"],
        [
            ["Load over 1, 5 and 15 minutes", f"{load} on {os.cpu_count()} processors"],
            ["Memory in use", f"{gigabytes(total - free)} of {gigabytes(total)}"],
            [
                "Disk free under /nix",
                f"{gigabytes(disk.free)} of {gigabytes(disk.total)}",
            ],
        ],
    )


def our_units() -> list[tuple[str, str]]:
    text = output(
        [
            "systemctl",
            "--user",
            "list-units",
            "--type=service",
            "--all",
            "--plain",
            "--no-legend",
            "--no-pager",
        ],
        check=False,
    )
    lines = [line.split(None, 4) for line in text.splitlines()]
    return [
        (words[0], words[3])
        for words in lines
        if len(words) >= 4 and OURS.match(words[0])
    ]


def services() -> str:
    lines = [[name.removesuffix(".service"), state] for name, state in our_units()]
    for name in ("sccache-store", "nix-daemon"):
        lines.append(
            [name, output(["systemctl", "is-active", name], check=False) or "unknown"]
        )
    return table(["Service", "State"], lines)


def summaries() -> list[Path]:
    """The table of each gate run in a unit now, wherever that unit keeps its state."""
    found = []
    for name, state in our_units():
        if state == "running":
            environment = output(
                ["systemctl", "--user", "show", "-p", "Environment", "--value", name],
                check=False,
            )
            place = re.search(r"XDG_STATE_HOME=(\S+)", environment)
            default = Path.home() / ".local/state"
            if place or name == "atelier-gates.service":
                found.append(
                    Path(place[1] if place else default)
                    / "atelier-gates/last/summary.md"
                )
    return [path for path in found if path.is_file()]


def gates() -> str:
    lines = []
    for path in summaries():
        text = path.read_text()
        commit = re.search(r"^Gates at `(\w+)`", text)
        for gate, written, taken in gate_groups.ROW.findall(text):
            row = gate_groups.read_row(
                written, taken, path.parent / f"{gate}.log", True, 0
            )
            lines.append([commit[1] if commit else "", f"`{gate}`", row, taken])
    if not lines:
        return "no gate runs in a unit now; `desk gates status` has the last run"
    return table(["Commit", "Gate", "Result", "Time"], lines)


def store() -> str:
    text = root(shutil.which("valkey-cli") or "valkey-cli", "-s", SOCKET, "info")
    if text is None:
        return "not read: it needs `sudo` without a password, and the store (`desk setup --check`)"
    said = dict(line.strip().split(":", 1) for line in text.splitlines() if ":" in line)
    hits, misses = int(said.get("keyspace_hits", 0)), int(
        said.get("keyspace_misses", 0)
    )
    share = f" ({100 * hits / (hits + misses):.0f}%)" if hits + misses else ""
    size, most = int(said.get("used_db_size", 0)), int(said.get("max_db_size", 0))
    return table(
        ["Compiler store", "Since it started"],
        [
            ["Hits", f"{hits} of {hits + misses}{share}"],
            ["Size on disk", f"{gigabytes(size)} of {gigabytes(most)}"],
            ["Entries, about", said.get("estimate_keys[metadata]", "?")],
        ],
    )


def simulator_rows(text: str) -> list[list[str]]:
    lines = []
    for line in text.splitlines():
        user, elapsed, *words = line.split()
        if (
            any(Path(word).name == "fdbserver" for word in words[:1])
            and "simulation" in words
        ):
            after = dict(zip(words, words[1:]))
            lines.append(
                [user, elapsed, Path(after.get("-f", "?")).name, after.get("-s", "?")]
            )
    return lines


def workers() -> str:
    text = output(["ps", "-ww", "-eo", "user:24,etime,args", "--no-headers"])
    compilers = Counter(
        line.split()[0]
        for line in text.splitlines()
        if re.search(r"/(cc1plus|cc1|clang-\d+|clang-tidy)( |$)", line)
    )
    building = (
        ", ".join(f"{user}: {count}" for user, count in sorted(compilers.items()))
        or "none"
    )
    lines = simulator_rows(text)
    runs = (
        table(["User", "For", "Test", "Seed"], lines) if lines else "no simulator runs"
    )
    return f"Compilers by user: {building}\n\n{runs}"


def main(words: list[str]) -> Error:
    parser = Parser("status", __doc__)
    parser.add_argument(
        "--quick", action="store_true", help="leave out the five-second sample"
    )
    options = parser.parse_args(words)
    parts = [machine, services, gates, store, workers]
    if not options.quick:
        parts.insert(0, programs)
    ended = Error.OK
    for part in parts:
        try:
            print(part() + "\n", flush=True)
        except (Refused, OSError, ValueError) as problem:
            ended = (
                problem.error
                if isinstance(problem, Refused)
                else Error.ERR_QUERY_FAILED
            )
            print(f"{part.__name__}: not read: {problem}\n", flush=True)
    return ended
