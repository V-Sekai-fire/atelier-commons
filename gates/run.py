"""Run the gates of this checkout and report each one.

  nix run .#gates                   run every gate, those with a long cold build last
  nix run .#gates -- layers tidepool    run some
  nix run .#gates -- -b [gate...]   the same in a systemd user unit, which outlives the terminal
  nix run .#gates -- --trace <gate>...  show the output as it comes, print each command, keep the scratch files
  nix run .#gates -- --push [gate...]   afterwards, if all passed, upload the built programs to the binary cache
  nix run .#gates -- list           name the gates
  nix run .#gates -- status         print the table of the last run

A failed gate does not stop the rest. Each gate's log and the table (summary.md, to paste in a pull request) are in
~/.local/state/atelier-gates/<time>-<commit>-<pid>. Exits 0 only when every gate passed and the checkout stayed as it
was: a run during which HEAD or a tracked file changed says so in its table and does not pass.

  python3 gates/run.py --self-test  prove that a changed checkout is seen, and that an unchanged one passes
"""

import argparse
import fcntl
import hashlib
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "atelier-gates"
LONG = "cold build is long"
CACHE = "v-sekai-fire"
SOURCE = re.compile(r"-(source|src)(-|$)|-fdb-source$")


def git(*arguments: str) -> str:
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True).stdout.strip()


def checkout_state() -> tuple[str, str]:
    """HEAD, and a digest of how the tracked files differ from it. Files that git does not track are left out, because
    the gates' own builds leave links among them."""
    difference = subprocess.run(["git", "diff", "HEAD", "--binary"], check=True, capture_output=True).stdout
    return git("rev-parse", "HEAD"), hashlib.sha256(difference).hexdigest()


def find_gates(directory: Path) -> dict[str, str]:
    """Every gates/<name>.sh but lib.sh, with the description on its second line; so a new one needs no listing."""
    found = {}
    for path in sorted(directory.glob("*.sh")):
        if path.name != "lib.sh":
            found[path.stem] = path.read_text().splitlines()[1].removeprefix(f"# {path.stem} -- ")
    return dict(sorted(found.items(), key=lambda item: LONG in item[1]))


def table(title: str, rows: dict[str, tuple[str, str]], logs: Path) -> str:
    lines = [title, "", "| Gate | Result | Time |", "| --- | --- | --- |"]
    lines += [f"| `{gate}` | {result} | {taken} |" for gate, (result, taken) in rows.items()]
    return "\n".join([*lines, "", f"Logs: {logs}", ""])


def run_gate(directory: Path, gate: str, log: Path, trace: bool) -> bool:
    """A pass needs exit status 0 and the gate's own PASS line, so a script that ends early is not a pass."""
    with log.open("w") as output:
        process = subprocess.Popen(
            [directory / f"{gate}.sh"],
            stdin=subprocess.DEVNULL,
            stdout=output,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            env=os.environ | {"GATE_TRACE": "1" if trace else "0"},
        )
        follower = subprocess.Popen(["tail", f"--pid={process.pid}", "-n", "+1", "-F", log]) if trace else None
        try:
            status = process.wait()
            if follower:
                follower.wait()
        except BaseException:
            # By session, since `timeout` puts each step in a process group of its own.
            subprocess.run(["pkill", "-TERM", "-s", str(process.pid)])
            process.wait()
            raise
    verdict = re.compile(rf"^PASS {re.escape(gate)} \(\d+ steps\)$", re.MULTILINE)
    return status == 0 and bool(verdict.search(log.read_text(errors="replace")))


def push(root: Path) -> int:
    """Upload what the flake lists in lib.publishedOutputs and this desk has built. The cache is public and this
    repository is not, so a path whose closure holds a source tree is refused, and nothing else is ever sent."""
    if git("status", "--porcelain"):
        print("not uploading: the tree has uncommitted changes")
        return 1

    def nix(*arguments: str) -> str:
        command = ["nix", "--extra-experimental-features", "nix-command flakes", *arguments]
        return subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True, cwd=root).stdout

    names = json.loads(nix("eval", "--json", ".#lib.publishedOutputs"))
    built = {name: path for name in names if Path(path := nix("eval", "--raw", f".#{name}.outPath")).exists()}
    for name, path in built.items():
        held = [entry for entry in nix("path-info", "--recursive", path).split() if SOURCE.search(entry)]
        if held:
            print(f"not uploading: {name} refers to a source tree: {', '.join(held)}")
            return 1
    print(f"uploading to the public cache {CACHE}: {', '.join(built) or 'nothing is built'}", flush=True)
    missing = sorted(set(names) - set(built))
    if missing:
        print(f"not built here: {', '.join(missing)}", flush=True)
    return subprocess.run(["cachix", "push", CACHE, *built.values()]).returncode if built else 1


def run_all(root: Path, names: list[str], trace: bool) -> int:
    STATE.mkdir(parents=True, exist_ok=True)
    lock = (STATE / "lock").open("w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        print("the gates are already running; `nix run .#gates -- status` shows the table")
        return 1
    commit = git("rev-parse", "--short", "HEAD")
    where = f"Gates at `{commit}`"
    if git("status", "--porcelain"):
        where += " with uncommitted changes, which `clang-tidy`, `guestrv` and `netphysd-seal` do not see"
    logs = STATE / f"{time.strftime('%Y%m%dT%H%M%S')}-{commit}-{os.getpid()}"
    logs.mkdir()
    last = STATE / "last"
    last.unlink(missing_ok=True)
    last.symlink_to(logs)

    rows = {gate: ("not run", "") for gate in names}
    at_start = checkout_state()
    changed = ""

    def save(state: str) -> str:
        text = table(f"{where}: {state}{changed}", rows, logs)
        (logs / "summary.md").write_text(text)
        return text

    try:
        for gate in names:
            if not changed and checkout_state() != at_start:
                changed = f". **The checkout changed before `{gate}`**, so the gates from there on tested another tree"
            rows[gate] = ("running", "")
            save("still running")
            print(f"{gate:<20}", end="\n" if trace else " ", flush=True)
            start = time.monotonic()
            passed = run_gate(root / "gates", gate, logs / f"{gate}.log", trace)
            minutes, seconds = divmod(round(time.monotonic() - start), 60)
            rows[gate] = ("pass" if passed else "**FAIL**", f"{minutes} min {seconds} s")
            print(*rows[gate], flush=True)
    except KeyboardInterrupt:
        rows[gate] = ("stopped", "")
        print("\n" + save("stopped before the end"))
        return 130
    if not changed and checkout_state() != at_start:
        changed = f". **The checkout changed during `{names[-1]}`**, the last gate"
    count = sum(result == "pass" for result, _ in rows.values())
    print("\n" + save(f"{count} of {len(rows)} passed"))
    return 0 if count == len(rows) and not changed else 1


def self_test() -> int:
    """Two small gates in a scratch repository, run by this file. In the control the first gate edits a tracked file."""
    gate = "#!/usr/bin/env bash\n# {name} -- nothing\n{act}\necho 'PASS {name} (1 steps)'\n"
    cases = {
        "an unchanged checkout passes": ("", 0, False),
        "control: a gate that edits a tracked file": ("echo more >> file.txt", 1, True),
    }
    failed = 0
    for case, (act, status, marked) in cases.items():
        with tempfile.TemporaryDirectory() as scratch:
            work = Path(scratch) / "work"
            (work / "gates").mkdir(parents=True)
            (work / "file.txt").write_text("a line\n")
            for name, does in (("first", act), ("second", "")):
                path = work / "gates" / f"{name}.sh"
                path.write_text(gate.format(name=name, act=does))
                path.chmod(0o755)
            identity = ["-c", "user.name=Self test", "-c", "user.email=self-test@example.invalid"]
            for words in (["init", "--quiet"], ["add", "-A"], [*identity, "commit", "--quiet", "-m", "Start"]):
                subprocess.run(["git", *words], cwd=work, check=True)
            ran = subprocess.run(
                [sys.executable, __file__, "first", "second"],
                cwd=work,
                capture_output=True,
                text=True,
                env=os.environ | {"XDG_STATE_HOME": f"{scratch}/state"},
            )
            says = "The checkout changed before `second`" in ran.stdout
            good = ran.returncode == status and says == marked and "2 of 2 passed" in ran.stdout
            failed += not good
            print(f"{case}: {'caught' if marked and good else 'ok' if good else 'FAILED'}")
            if not good:
                print(ran.stdout + ran.stderr)
    print("FAIL" if failed else "PASS")
    return 1 if failed else 0


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="nix run .#gates --", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("-b", "--background", action="store_true", help="run in a systemd user unit")
    parser.add_argument("-t", "--trace", action="store_true", help="show the output, print each command, keep the files")
    parser.add_argument("--push", action="store_true", help="upload the built programs if every gate passed")
    parser.add_argument("gates", nargs="*", metavar="gate", help="gates to run, or `list` or `status`; default all")
    parser.add_argument("--self-test", action="store_true", help=argparse.SUPPRESS)
    options = parser.parse_args()
    if options.self_test:
        return self_test()
    root = Path(git("rev-parse", "--show-toplevel"))
    known = find_gates(root / "gates")
    if options.gates == ["list"]:
        for gate, description in known.items():
            print(f"{gate:<20} {description}")
        return 0
    if options.gates == ["status"]:
        summary = STATE / "last/summary.md"
        print(summary.read_text() if summary.exists() else "no run yet")
        return 0
    unknown = [gate for gate in options.gates if gate not in known]
    if unknown or not known:
        print(f"no gate named {', '.join(unknown)}; `nix run .#gates -- list` names them")
        return 2
    names = options.gates or list(known)
    if options.background:
        subprocess.run(
            ["systemd-run", "--user", "--quiet", "--collect", "--unit=atelier-gates", f"--working-directory={root}",
             f"--setenv=PATH={os.environ['PATH']}", sys.argv[0], *(["--trace"] if options.trace else []), *(["--push"] if options.push else []), *names],
            check=True,
        )
        print(f"running {len(names)} gates in atelier-gates.service; `nix run .#gates -- status` shows the table")
        return 0
    status = run_all(root, names, options.trace)
    return push(root) if options.push and status == 0 else status


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    signal.signal(signal.SIGHUP, signal.default_int_handler)  # the terminal was closed
    sys.exit(main())
