# land.py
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

"""Land one branch on main: rebase, check, gate, push, and prove it.

  desk land <branch> --gates no_fnv,layers     name the gates its change needs, or `--gates all`
  desk land <branch> --gates ... --check       everything but the push
  desk land <branch> --check                   only the preflight and the checks of its commits

The branch is read from the checkout you start this in, or from GitHub when that has no such branch. The work is done
in a clone that this command owns, so your checkout is never touched. It rebases the branch onto main and never
merges, refuses what AGENTS.md does not allow, runs the repository's prek hooks and the named gates on exactly the
rebased commit, and then moves main and the branch in one push that is a fast-forward and that GitHub refuses if
either has moved since. If main moved while the gates ran, it starts again. At the end it asks GitHub whether main is the
commit that was gated, and closes the branch's pull request with one line.
"""

import os
import re
import time
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path

import gate_groups
from common import (
    REPOSITORY,
    SECRET,
    STATE,
    Parser,
    checkout,
    github_token,
    machine_program,
    nix,
    not_there,
    output,
    redact,
    run,
)
from error import Advice, Error, Refused
from flight import Check, Result, fly, must_fly, passed
from github import GitHub

HOME = STATE / "Land"
IDENTITY = re.compile(
    r"Author \*\*and\*\* committer: `([^`<]+?) <([^`<>@\s]+@[^`<>@\s]+)>`"
)
# The address before this one, and the first day whose commits may no longer have it.
FORMER = re.compile(
    r"Commits written before (\d{4}-\d\d-\d\d) may keep `([^`<>@\s]+@[^`<>@\s]+)`"
)
PREFIX = re.compile(r"^[A-Za-z0-9_./*-]+(\([^)]*\))?!?: ")
UNFINISHED = re.compile(
    r"\bwip\b|\bwork in progress\b|^(fixup|squash|amend)!", re.IGNORECASE
)
ATTRIBUTION = re.compile(
    r"^co-authored-by:.*(claude|anthropic|copilot|gpt|gemini)|generated (with|by) .*(claude|copilot|gpt)|^claude-session:",
    re.IGNORECASE | re.MULTILINE,
)
# A home folder that names somebody. The placeholders a document uses are not private, and neither is web_user, the
# home that Emscripten makes up in each program it writes.
PRIVATE_PATH = re.compile(
    r"(?:/home/|/Users/|[A-Za-z]:\\+Users\\+|/mnt/c/Users/)(?!(?:user|web_user|you|name|runner|build|nobody|shared|public|default)\b)[A-Za-z0-9][\w.-]*",
    re.IGNORECASE,
)


def git(folder: Path, *words: str, **options) -> str:
    return output(["git", *words], folder=folder, **options)


def commits(folder: Path, base: str, head: str, form: str) -> list[list[str]]:
    text = git(folder, "log", "--reverse", f"--format={form}%x1e", f"{base}..{head}")
    return [
        entry.strip("\n").split("\x1f") for entry in text.split("\x1e") if entry.strip()
    ]


def identity_of(folder: Path, commit: str) -> tuple[str, str]:
    """The one author and committer, as AGENTS.md at this commit says it."""
    found = IDENTITY.search(git(folder, "show", f"{commit}:AGENTS.md"))
    if not found:
        raise Refused(
            Error.ERR_PARSE_ERROR,
            "AGENTS.md on main no longer names the author and committer in the form this reads",
        )
    return found[1].strip(), found[2]


# Each of these reads the commits base..head and returns what is wrong with them, one line each.


def merge_commits(folder: Path, base: str, head: str) -> list[str]:
    found = git(
        folder, "log", "--merges", "--format=%h %s", f"{base}..{head}"
    ).splitlines()
    return [
        f"{line.split()[0]} is a merge commit; rebase the branch instead"
        for line in found
    ]


def identities(folder: Path, base: str, head: str) -> list[str]:
    name, address = identity_of(folder, base)
    wanted = f"{name} <{address}>"
    former = FORMER.search(git(folder, "show", f"{base}:AGENTS.md"))
    problems = []
    for commit, written, author, committer in commits(
        folder, base, head, "%h%x1f%as%x1f%an <%ae>%x1f%cn <%ce>"
    ):
        taken = {wanted}
        if former and written < former[1]:
            taken.add(f"{name} <{former[2]}>")
        for role, person in (("author", author), ("committer", committer)):
            if person not in taken:
                # Not printed: it can be a private address.
                problems.append(
                    f"the {role} of {commit} is not the identity in AGENTS.md"
                )
    return problems


def prefixes(folder: Path, base: str, head: str) -> list[str]:
    found = [
        (commit, PREFIX.match(subject))
        for commit, subject in commits(folder, base, head, "%h%x1f%s")
    ]
    return [
        f"the subject of {commit} starts with the prefix `{match[0].strip()}`"
        for commit, match in found
        if match
    ]


def unfinished(folder: Path, base: str, head: str) -> list[str]:
    return [
        f"the subject of {commit} says that it is unfinished: {subject}"
        for commit, subject in commits(folder, base, head, "%h%x1f%s")
        if UNFINISHED.search(subject)
    ]


def sentence_case(folder: Path, base: str, head: str) -> list[str]:
    problems = []
    for commit, subject in commits(folder, base, head, "%h%x1f%s"):
        words = [
            word
            for word in re.findall(r"[A-Za-z][A-Za-z'-]*", subject)
            if len(word) > 1
        ]
        titled = len(words) >= 4 and all(word[0].isupper() for word in words)
        if not subject or subject[0].islower() or titled:
            problems.append(
                f"the subject of {commit} is not in sentence case: {subject}"
            )
    return problems


def attribution(folder: Path, base: str, head: str) -> list[str]:
    return [
        f"the message of {commit} credits a tool"
        for commit, body in commits(folder, base, head, "%h%x1f%B")
        if ATTRIBUTION.search(body)
    ]


def added_lines(folder: Path, base: str, head: str) -> list[tuple[str, int, str]]:
    """Every line that any commit adds, not only the ones left at the end: history is pushed too."""
    found = []
    path, line = "", 0
    # Of the raw line only \n ends it, so splitlines() would count a form feed as a new one.
    for text in git(
        folder,
        "log",
        "--format=",
        "--patch",
        "--unified=0",
        "--no-color",
        "--no-ext-diff",
        "--no-renames",
        f"{base}..{head}",
    ).split("\n"):
        if text.startswith("+++ "):
            path = text[4:].removeprefix("b/")
        elif text.startswith("@@"):
            line = int(re.search(r"\+(\d+)", text)[1])
        elif text.startswith("+"):
            found.append((path, line, text[1:]))
            line += 1
    return found


def secrets(folder: Path, base: str, head: str) -> list[str]:
    return [
        f"{path}:{line} adds what looks like a token or a key"
        for path, line, text in added_lines(folder, base, head)
        if SECRET.search(text)
    ]


def private_paths(folder: Path, base: str, head: str) -> list[str]:
    return [
        f"{path}:{line} adds a path in somebody's home folder"
        for path, line, text in added_lines(folder, base, head)
        if PRIVATE_PATH.search(text)
    ]


COMMIT_CHECKS: dict[str, tuple[Error, Callable[[Path, str, str], list[str]]]] = {
    "no merge commit": (Error.ERR_CYCLIC_LINK, merge_commits),
    "author and committer": (Error.ERR_UNAUTHORIZED, identities),
    "no prefix on a subject": (Error.ERR_INVALID_DECLARATION, prefixes),
    "no unfinished commit": (Error.ERR_INVALID_DECLARATION, unfinished),
    "subjects in sentence case": (Error.ERR_INVALID_DECLARATION, sentence_case),
    "no credit to a tool": (Error.ERR_INVALID_DECLARATION, attribution),
    "no token or key in an added line": (Error.ERR_INVALID_DATA, secrets),
    "no private path in an added line": (Error.ERR_INVALID_DATA, private_paths),
}


def commit_checks(folder: Path, base: str, head: str) -> list[Check]:
    def one(error: Error, find) -> Result:
        problems = find(folder, base, head)
        if not problems:
            return passed()
        return Result(
            error,
            "\n".join(
                problems[:20]
                + ([f"and {len(problems) - 20} more"] if len(problems) > 20 else [])
            ),
        )

    return [
        Check(name, lambda error=error, find=find: one(error, find))
        for name, (error, find) in COMMIT_CHECKS.items()
    ]


def hooks_pass(folder: Path, files: list[str]) -> tuple[bool, str]:
    """The root hooks over these files, judged by prek's exit code. The formatters pinned in .pre-commit-config.yaml
    do not run on Python 3.14 and misread f-strings from 3.12 on, so DESK_HOOK_PATH has 3.11, and uv must not prefer one of its own."""
    path = os.environ.get("DESK_HOOK_PATH") or os.environ["PATH"]
    settings = {
        "PATH": path,
        "UV_PYTHON_DOWNLOADS": "never",
        "UV_PYTHON_PREFERENCE": "only-system",
        "PREK_HOME": str(HOME / "Hooks"),
    }
    result = run(
        ["prek", "run", ".", "--color=never", "--files", *files],
        folder=folder,
        environment=settings,
        check=False,
    )
    run(
        ["git", "checkout", "--quiet", "--", "."], folder=folder
    )  # a formatter rewrites what it refuses
    return result.returncode == 0, result.stdout + result.stderr


def hooks(folder: Path, base: str, head: str, hooks_pass=hooks_pass) -> Result:
    """A file that the hooks already refuse on main is named and does not count: this branch did not break it."""
    files = git(
        folder, "diff", "--name-only", "--diff-filter=d", base, head
    ).splitlines()
    if not files:
        return passed("no file is left to check")
    good, said = hooks_pass(folder, files)
    if good:
        return passed(f"{len(files)} files")
    red = [file for file in files if not hooks_pass(folder, [file])[0]]
    git(folder, "checkout", "--quiet", "--detach", base)
    try:
        before = {
            file
            for file in red
            if (folder / file).is_file() and not hooks_pass(folder, [file])[0]
        }
    finally:
        git(folder, "checkout", "--quiet", "--detach", head)
    broken = [file for file in red if file not in before]
    if broken or not red:
        return Result(
            Error.ERR_SCRIPT_FAILED,
            "a hook refuses "
            + (", ".join(broken) or "the files together")
            + "\n"
            + redact(said)[-2500:],
        )
    return passed(
        f"{len(files)} files; already refused on main: {', '.join(sorted(before))}"
    )


@dataclass
class Host:
    """Where main lives: GitHub, or a bare repository in the self-test."""

    address: str
    credentials: Callable[
        [], dict[str, str]
    ]  # the environment that lets git sign in there, asked for at each use

    def fetch(self, folder: Path, branch: str, into: str) -> str | None:
        listed = git(
            folder,
            "ls-remote",
            self.address,
            f"refs/heads/{branch}",
            environment=self.credentials(),
        )
        if not listed:
            return None
        git(
            folder,
            "fetch",
            "--quiet",
            "--no-tags",
            self.address,
            f"+refs/heads/{branch}:{into}",
            environment=self.credentials(),
        )
        return git(folder, "rev-parse", into)

    def push(self, folder: Path, head: str, expected: dict[str, str | None]) -> None:
        """All of the branches or none, and only if each is still where it was."""
        leases = [
            f"--force-with-lease=refs/heads/{branch}:{commit or ''}"
            for branch, commit in expected.items()
        ]
        targets = [f"{head}:refs/heads/{branch}" for branch in expected]
        result = run(
            ["git", "push", "--atomic", "--porcelain", *leases, self.address, *targets],
            folder=folder,
            environment=self.credentials(),
            check=False,
        )
        if result.returncode:
            said = redact(result.stdout + result.stderr).strip()
            moved = "stale info" in said or "fetch first" in said
            error = (
                Error.ERR_BUSY if moved else not_there(said) or Error.ERR_UNAUTHORIZED
            )
            raise Refused(
                error,
                f"{'main or the branch moved since the gates ran' if moved else 'the push was refused'}; nothing was pushed:\n{said}",
            )


def github_credentials() -> dict[str, str]:
    """git reads the token from its environment through a helper, so it is on no command line and in no file. A token
    lives for an hour and gates can take longer, so each use mints one."""
    helper = '!f() { test "$1" = get && printf "username=x-access-token\\npassword=%s\\n" "$DESK_GIT_TOKEN"; }; f'
    return {
        "DESK_GIT_TOKEN": github_token(),
        "GIT_TERMINAL_PROMPT": "0",
        "GIT_CONFIG_COUNT": "2",
        "GIT_CONFIG_KEY_0": "credential.helper",
        "GIT_CONFIG_VALUE_0": "",
        "GIT_CONFIG_KEY_1": "credential.helper",
        "GIT_CONFIG_VALUE_1": helper,
    }


def rebase(folder: Path, base: str, head: str) -> str:
    """The branch replayed on main. The result is kept under a name made of both, so a second run of the same landing
    has the same commit and the gates that passed there still count."""
    kept = f"refs/desk/{base[:16]}-{head[:16]}"
    known = run(
        ["git", "rev-parse", "--verify", "--quiet", kept], folder=folder, check=False
    )
    if known.returncode == 0:
        return known.stdout.strip()
    name, address = identity_of(folder, base)
    git(folder, "checkout", "--quiet", "--force", "--detach", head)
    person = {"GIT_COMMITTER_NAME": name, "GIT_COMMITTER_EMAIL": address}
    result = run(
        [
            "git",
            "-c",
            "rebase.autoSquash=false",
            "-c",
            "commit.gpgSign=false",
            "rebase",
            "--quiet",
            base,
        ],
        folder=folder,
        environment=person,
        check=False,
    )
    if result.returncode:
        files = git(folder, "diff", "--name-only", "--diff-filter=U")
        run(["git", "rebase", "--abort"], folder=folder, check=False)
        raise Refused(
            Error.ERR_ALREADY_IN_USE,
            f"the branch does not rebase onto main without a person. In conflict:\n{files or redact(result.stderr)}",
        )
    done = git(folder, "rev-parse", "HEAD")
    git(folder, "update-ref", kept, done)
    return done


def prepare(folder: Path, source: Path) -> None:
    if not (folder / ".git").is_dir():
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
    run(["git", "rebase", "--abort"], folder=folder, check=False)


def find_branch(
    folder: Path, source: Path, branch: str, on_host: str | None
) -> tuple[str, str]:
    here = run(
        ["git", "rev-parse", "--verify", "--quiet", f"refs/heads/{branch}"],
        folder=source,
        check=False,
    )
    if here.returncode == 0:
        git(
            folder,
            "fetch",
            "--quiet",
            "--no-tags",
            str(source),
            f"+refs/heads/{branch}:refs/desk/branch",
        )
        return git(folder, "rev-parse", "refs/desk/branch"), str(source)
    if on_host:
        return on_host, "GitHub"
    raise Refused(
        Error.ERR_DOES_NOT_EXIST,
        f"there is no branch {branch} in {source} or on GitHub",
    )


def only_there(folder: Path, head: str, on_host: str | None) -> list[str]:
    """Commits of the branch on GitHub whose change is not in what will replace it."""
    if not on_host:
        return []
    lines = git(folder, "cherry", head, on_host).splitlines()
    return [
        git(folder, "log", "-1", "--format=%h %s", line[2:])
        for line in lines
        if line.startswith("+ ")
    ]


def run_gates(folder: Path, head: str, names: list[str]) -> str:
    """Raises unless every named gate passed at exactly `head`. A pass on record there is not run again."""
    before = gate_groups.passed_already(head, names)
    if before:
        print(f"passed at {head[:8]} in an earlier run: {', '.join(sorted(before))}")
    left = [name for name in names if name not in before]
    if left:
        started = gate_groups.start(folder, head, gate_groups.divide(left, 3))
        print(
            f"running {', '.join(left)} at {head[:8]}; `desk gates status {head[:8]}` shows them",
            flush=True,
        )
        error, text = gate_groups.wait(started)
        print(text)
        if error is not Error.OK:
            gate_groups.stop(started)
            raise Refused(error, "a gate did not pass; nothing was pushed")
    return head


@dataclass
class Landing:
    branch: str
    source: Path
    host: Host
    folder: Path
    gates: list[str]
    check_only: bool = False
    replace: bool = False
    attempts: int = 3
    pause: float = 10
    run_gates: Callable[[Path, str, list[str]], str] = run_gates
    hooks_pass: Callable = hooks_pass


def land(landing: Landing) -> tuple[str, str]:
    """The commit that is now main and the one it was. What advises to try again is tried again, from the start: a gate
    that passed at the same commit is not run twice."""
    prepare(landing.folder, landing.source)
    for left in reversed(range(landing.attempts)):
        try:
            return land_once(landing)
        except Refused as refusal:
            if refusal.error.advice is not Advice.TRY_AGAIN or not left:
                raise
            print(f"{refusal.error.name}: {refusal}\ntrying again\n", flush=True)
            time.sleep(landing.pause)
    raise Refused(Error.ERR_BUG, "a landing ended without a result")


def land_once(landing: Landing) -> tuple[str, str]:
    folder = landing.folder
    base = landing.host.fetch(folder, "main", "refs/desk/main")
    if not base:
        raise Refused(Error.ERR_DOES_NOT_EXIST, "the host has no main")
    on_host = landing.host.fetch(folder, landing.branch, "refs/desk/on-host")
    branch, place = find_branch(folder, landing.source, landing.branch, on_host)
    count = int(git(folder, "rev-list", "--count", f"{base}..{branch}"))
    if not count:
        raise Refused(
            Error.ERR_ALREADY_EXISTS,
            f"everything on {landing.branch} is on main already",
        )
    print(
        f"{landing.branch} at {branch[:8]} from {place}: {count} commits, onto main at {base[:8]}\n"
    )
    must_fly("commit", commit_checks(folder, base, branch))
    head = rebase(folder, base, branch)
    if head == base:
        raise Refused(
            Error.ERR_ALREADY_EXISTS,
            f"every change of {landing.branch} is on main already",
        )
    print(f"\nrebased: {head[:8]}")
    must_fly(
        "rebased commit",
        [
            *commit_checks(folder, base, head),
            Check(
                "prek hooks over the changed files",
                lambda: hooks(folder, base, head, landing.hooks_pass),
            ),
            Check(
                "nothing on GitHub's branch would be lost",
                lambda: lost(landing, head, on_host),
            ),
        ],
    )
    if landing.gates:
        known = gate_groups.known_gates(folder, head)
        names = known if landing.gates == ["all"] else landing.gates
        gate_groups.check_names(names, known)
        gated = landing.run_gates(folder, head, names)
    elif landing.check_only:
        print("no gate was named, so none ran")
        gated = head
    else:
        raise Refused(
            Error.ERR_SKIP,
            "no gate was named: name those this change needs with --gates, or `--gates all`; nothing lands without",
        )
    if gated != head:
        raise Refused(
            Error.ERR_BUG, f"the gates ran at {gated[:8]} and not at {head[:8]}"
        )
    if landing.host.fetch(folder, "main", "refs/desk/main") != base:
        raise Refused(Error.ERR_BUSY, "main moved while the gates ran")
    git(folder, "merge-base", "--is-ancestor", base, head, error=Error.ERR_BUG)
    if landing.check_only:
        raise Refused(
            Error.ERR_UNCONFIGURED,
            f"--check: it would move main {base[:8]} -> {head[:8]}, and {landing.branch} with it; nothing was pushed",
        )
    landing.host.push(folder, head, {"main": base, landing.branch: on_host})
    return head, base


def lost(landing: Landing, head: str, on_host: str | None) -> Result:
    found = only_there(landing.folder, head, on_host)
    if not found:
        return passed()
    text = "; ".join(found)
    if landing.replace:
        return passed(f"--replace: {len(found)} are given up: {text}")
    return Result(
        Error.ERR_ALREADY_EXISTS,
        f"GitHub's {landing.branch} has commits that yours has not; fetch them, or pass --replace if they were rewritten: {text}",
    )


def host_commit(commit_of: Callable[[str], str], branch: str, gated: str) -> Result:
    there = commit_of(branch)
    if there == gated:
        return passed(there[:12])
    return Result(
        Error.ERR_INVALID_DATA,
        f"{branch} on GitHub is {there[:12]}, and {gated[:12]} was gated",
    )


def main(words: list[str]) -> Error:
    parser = Parser("land", __doc__)
    parser.add_argument("branch")
    parser.add_argument(
        "--gates",
        default="",
        help="the gates to run on the rebased commit, with commas; or `all`",
    )
    parser.add_check("do everything but the push")
    parser.add_argument(
        "--replace",
        action="store_true",
        help="the branch on GitHub may lose commits that were rewritten",
    )
    options = parser.parse_args(words)
    if options.branch == "main":
        parser.error("name the branch to land on main, not main")
    names = [name for name in options.gates.split(",") if name]
    source = checkout()
    found: dict = {}

    def sign_in() -> Result:
        found["token"] = github_token()
        return passed()

    def reach() -> Result:
        found["hub"] = GitHub(found["token"])
        found["main"] = found["hub"].branch_commit("main")
        found["pulls"] = [
            pull["number"] for pull in found["hub"].open_pulls(options.branch)
        ]
        numbers = ", ".join(f"#{number}" for number in found["pulls"]) or "none"
        return passed(
            f"main is {found['main'][:8]}; open pull requests of the branch: {numbers}"
        )

    def units() -> Result:
        said = output(["systemctl", "--user", "is-system-running"], check=False)
        if said in ("running", "degraded", "starting"):
            return passed(said)
        return Result(
            Error.ERR_UNAVAILABLE,
            "there is no systemd user session, and the gates run in one",
        )

    checks = [
        Check("the desk mints a GitHub token", sign_in),
        Check("GitHub answers and lets us read main", reach),
    ]
    if names:
        checks += [
            Check("systemd user session", units),
            Check("nix", lambda: passed(machine_program("nix") or nix()[0])),
        ]
    must_fly("preflight", checks)
    with gate_groups.only_one(
        HOME / "lock", "another landing is going on; landings go one at a time"
    ):
        head, base = land(
            Landing(
                options.branch,
                source,
                Host(f"https://github.com/{REPOSITORY}.git", github_credentials),
                HOME / "Checkout",
                names,
                options.check,
                options.replace,
            )
        )
    hub = GitHub(github_token())  # a fresh one, for the same reason
    line = f"Landed on `main` as {head[:12]}, rebased onto {base[:12]}. Gates passed there: {', '.join(names)}."

    def pull_requests() -> Result:
        for number in found["pulls"]:
            hub.close_pull(number, line)
        left = [
            f"#{number}"
            for number in found["pulls"]
            if hub.call("GET", f"/pulls/{number}")["state"] == "open"
        ]
        if left:
            return Result(Error.ERR_QUERY_FAILED, f"still open: {', '.join(left)}")
        return passed(
            ", ".join(f"#{number}" for number in found["pulls"]) or "none was open"
        )

    return fly(
        "postflight",
        [
            Check(
                "main on GitHub is the commit that was gated",
                lambda: host_commit(hub.branch_commit, "main", head),
            ),
            Check(
                "so is the branch",
                lambda: host_commit(hub.branch_commit, options.branch, head),
            ),
            Check("its pull request is closed", pull_requests),
        ],
        every=True,
        attempts=5,
    ).error
