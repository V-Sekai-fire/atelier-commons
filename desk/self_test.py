# self_test.py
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

"""Every command's offline checks, each with a planted fault that has to give its own member and reason.

  desk self-test            all of it; needs no network, no root and no service
  desk self-test --mutate   then break each kind of check in turn, and require the suite to notice
"""

import contextlib
import enum
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import common
import desk
import error
import fetch
import flight
import gate_groups
import github
import land
import live_desk
import setup
import status
import store_proof
import triage
from common import Parser, run
from error import Advice, Error, Refused
from flight import Check, Result, passed

# Not a person: the scratch repositories name this one in their AGENTS.md.
NAME, ADDRESS = "Desk Self Test", "desk-self-test@users.noreply.github.com"
RULES = f"- Author **and** committer: `{NAME} <{ADDRESS}>` for every commit.\n"
# Planted faults are put together here, so that this file does not hold one itself.
TOKEN = "gh" + "s_" + "A1b2C3d4E5f6G7h8I9j0K1l2"
HOME_PATH = "/ho" + "me/somebody/notes"


def quiet(function, *words, **options):
    """The function's value and what it printed."""
    said = io.StringIO()
    with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
        value = function(*words, **options)
    return value, said.getvalue()


class Scratch(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="desk-self-test-")
        self.addCleanup(folder.cleanup)
        self.folder = Path(folder.name)


def names_of(listing: str) -> list[str]:
    """The members of the engine's enumeration in its header, in order, without ERR_MAX."""
    body = listing.split("enum Error {")[1].split("};")[0]
    return [
        name
        for name in re.findall(r"^\s*([A-Z_]+),", body, re.MULTILINE)
        if name != "ERR_MAX"
    ]


class ErrorTest(unittest.TestCase):
    listing = (Path(__file__).parent / "godot_error_list.txt").read_text()

    def same(self, listing):
        return names_of(listing) == [
            member.name for member in sorted(Error, key=lambda member: member.value)
        ]

    def test_names_and_order_are_the_engine_s(self):
        self.assertTrue(self.same(self.listing))
        self.assertEqual(
            (len(Error), Error.OK.value, Error.ERR_PRINTER_ON_FIRE.value), (49, 0, 48)
        )

    def test_a_planted_swap_is_caught(self):
        swapped = (
            self.listing.replace("\tERR_BUSY,", "\tERR_X,")
            .replace("\tERR_SKIP,", "\tERR_BUSY,")
            .replace("\tERR_X,", "\tERR_SKIP,")
        )
        self.assertNotEqual(swapped, self.listing)
        self.assertFalse(self.same(swapped))

    def test_every_member_has_advice(self):
        for member in Error:
            self.assertIsInstance(member.advice, Advice)

    def test_a_member_without_advice_is_caught(self):
        more = enum.Enum("More", ["ERR_NEW"])
        with self.assertRaises(NotImplementedError):
            error.advice_for(more.ERR_NEW)

    def test_down_and_set_wrongly_stay_apart(self):
        self.assertIs(Error.ERR_CANT_CONNECT.advice, Advice.TRY_AGAIN)
        self.assertIs(Error.ERR_UNCONFIGURED.advice, Advice.PERSON)
        self.assertIs(Error.ERR_FILE_CORRUPT.advice, Advice.STOP)

    def test_the_program_ends_with_the_member_s_own_value_and_name(self):
        def refuses(words):
            raise Refused(Error.ERR_LOCKED, "one\ntwo")

        with mock.patch.object(desk, "main", refuses):
            value, said = quiet(desk.ended, ["land"])
        self.assertIs(value, Error.ERR_LOCKED)
        self.assertIn("ERR_LOCKED: one", said)
        self.assertEqual(said.splitlines()[-1], "ERR_LOCKED")


class FlightTest(unittest.TestCase):
    def test_the_first_failure_and_nothing_after_it(self):
        for member in (
            Error.ERR_CANT_CONNECT,
            Error.ERR_UNCONFIGURED,
            Error.ERR_INVALID_DATA,
        ):
            ran = []
            checks = [
                Check("a", passed),
                Check("b", lambda: Result(member, "why")),
                Check("c", lambda: ran.append(1) or passed()),
            ]
            value, said = quiet(flight.fly, "preflight", checks)
            self.assertEqual((value.error, ran), (member, []))
            self.assertIn(f"Checking b... {member.name}: why", said)

    def test_every_lists_each_failure(self):
        checks = [
            Check("a", lambda: Result(Error.ERR_BUSY, "x")),
            Check("b", passed),
            Check("c", lambda: Result(Error.ERR_BUG, "y")),
        ]
        value, said = quiet(flight.fly, "preflight", checks, every=True)
        self.assertIs(value.error, Error.ERR_BUSY)
        self.assertIn("a; c", said)

    def test_only_what_advises_it_is_tried_again(self):
        for member, asked in (
            (Error.ERR_TIMEOUT, 3),
            (Error.ERR_UNAUTHORIZED, 1),
            (Error.ERR_INVALID_DATA, 1),
        ):
            ran = []
            quiet(
                flight.fly,
                "postflight",
                [Check("a", lambda: ran.append(1) or Result(member, ""))],
                attempts=3,
                pause=0,
            )
            self.assertEqual(len(ran), asked, member)

    def test_all_passed(self):
        self.assertIs(
            quiet(flight.fly, "postflight", [Check("a", passed)])[0].error, Error.OK
        )


class CommonTest(Scratch):
    def test_redact(self):
        for secret in (
            TOKEN,
            "FlyV1 " + "fm2_" + "x" * 30,
            "https://x:" + "y" * 9 + "@host",
        ):
            self.assertNotIn(
                secret.split(" ")[-1], common.redact(f"before {secret} after")
            )

    def test_an_absent_token_program_is_one_sentence(self):
        with mock.patch.object(
            common, "machine_program", lambda name: None
        ), mock.patch.dict(os.environ, {"GH_TOKEN": ""}):
            with self.assertRaises(Refused) as caught:
                common.github_token()
        self.assertIs(caught.exception.error, Error.ERR_UNAVAILABLE)
        self.assertEqual(str(caught.exception).count("\n"), 0)
        self.assertIn("bao-mint-github", str(caught.exception))

    def test_the_pattern_does_not_find_itself(self):
        """`land` scans this folder too, so its own source must not look like a secret."""
        for path in Path(__file__).parent.glob("*.py"):
            self.assertIsNone(common.SECRET.search(path.read_text()), path)
            self.assertIsNone(land.PRIVATE_PATH.search(path.read_text()), path)

    def test_a_token_program_that_fails_does_not_leak(self):
        for said, member in (
            ("mint failed: Connection refused", Error.ERR_CANT_CONNECT),
            ("permission denied " + TOKEN, Error.ERR_UNAUTHORIZED),
        ):
            program = self.folder / "mint"
            program.write_text(f"#!{shutil.which('bash')}\necho '{said}' >&2\nexit 1\n")
            program.chmod(0o755)
            with mock.patch.object(
                common, "machine_program", lambda name: str(program)
            ), mock.patch.dict(os.environ, {"GH_TOKEN": ""}):
                with self.assertRaises(Refused) as caught:
                    common.github_token()
            self.assertIs(caught.exception.error, member)
            self.assertNotIn(TOKEN, str(caught.exception))


class DeskTest(unittest.TestCase):
    def test_every_command_has_help(self):
        self.assertIn("land", quiet(desk.main, ["list"])[1])
        for name in desk.COMMANDS:
            with self.assertRaises(SystemExit) as caught, contextlib.redirect_stdout(
                io.StringIO()
            ) as said:
                desk.main([name, "--help"])
            self.assertEqual(caught.exception.code, 0, name)
            if desk.COMMANDS[name][2]:
                self.assertIn("--check", said.getvalue(), name)

    def test_words_that_it_cannot_read(self):
        self.assertIs(quiet(desk.ended, ["nothing"])[0], Error.ERR_METHOD_NOT_FOUND)
        self.assertIs(quiet(desk.ended, ["land"])[0], Error.ERR_INVALID_PARAMETER)
        self.assertIs(quiet(desk.ended, ["land", "--help"])[0], Error.OK)


class Repository(Scratch):
    """A bare repository that stands for GitHub, and a checkout with one branch to land. Made once, then copied."""

    kept = tempfile.TemporaryDirectory(prefix="desk-self-test-")
    start = Path(kept.name) / "start"

    def setUp(self):
        super().setUp()
        self.host_folder = self.folder / "host.git"
        self.work = self.folder / "work"
        settings = {
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_CONFIG_SYSTEM": "/dev/null",
            "GIT_AUTHOR_NAME": NAME,
            "GIT_AUTHOR_EMAIL": ADDRESS,
            "GIT_COMMITTER_NAME": NAME,
            "GIT_COMMITTER_EMAIL": ADDRESS,
        }
        patch = mock.patch.dict(os.environ, settings)
        patch.start()
        self.addCleanup(patch.stop)
        if Repository.start.is_dir():
            shutil.copytree(Repository.start, self.folder, dirs_exist_ok=True)
            return
        run(
            [
                "git",
                "init",
                "--quiet",
                "--bare",
                "--initial-branch=main",
                self.host_folder,
            ]
        )
        run(["git", "init", "--quiet", "--initial-branch=main", self.work])
        self.commit("Start", "AGENTS.md", RULES)
        self.commit(
            "Add a gate", "gates/small.sh", "#!/usr/bin/env bash\n# small -- nothing\n"
        )
        self.git("push", "--quiet", str(self.host_folder), "main")
        self.git("checkout", "--quiet", "-b", "topic")
        shutil.copytree(self.folder, Repository.start)

    def git(self, *words, **options):
        return land.git(self.work, *words, **options)

    def commit(self, subject, path="file.txt", text="a line\n", **environment):
        file = self.work / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(text)
        self.git("add", path)
        self.git("commit", "--quiet", "-m", subject, environment=environment)
        return self.git("rev-parse", "HEAD")

    def on_host(self, branch="main"):
        return land.git(self.host_folder, "rev-parse", branch)

    def move_main(self, text="other\n", path="other.txt"):
        self.git("checkout", "--quiet", "main")
        commit = self.commit("Move main", path, text)
        self.git("push", "--quiet", str(self.host_folder), "main")
        self.git("checkout", "--quiet", "topic")
        return commit

    def landing(self, **options):
        self.gated = []

        def gates(folder, head, names):
            self.gated.append((head, names))
            return head

        settings = {
            "gates": ["small"],
            "run_gates": gates,
            "hooks_pass": lambda folder, files: (True, ""),
            "pause": 0,
            **options,
        }
        return land.Landing(
            "topic",
            self.work,
            land.Host(str(self.host_folder), dict),
            self.folder / "clone",
            **settings,
        )

    def refused(self, landing, member, reason):
        before = self.on_host()
        with self.assertRaises(Refused) as caught:
            quiet(land.land, landing)
        self.assertIs(caught.exception.error, member, str(caught.exception))
        self.assertIn(reason, str(caught.exception))
        self.assertEqual(self.on_host(), before, "main moved")


class CommitChecksTest(Repository):
    """One planted fault for each refusal; each must be found by its own check and by no other."""

    def only(self, member, reason=""):
        """Exactly one check fails, with this member and this reason."""
        found = [
            flight.result_of(check)
            for check in land.commit_checks(self.work, "main", "topic")
        ]
        bad = [
            (result.error, result.detail)
            for result in found
            if result.error is not Error.OK
        ]
        if member is Error.OK:
            self.assertEqual(bad, [])
        else:
            self.assertEqual([error for error, _ in bad], [member], bad)
            self.assertIn(reason, bad[0][1])

    def test_a_clean_branch(self):
        self.commit(
            "Say what the gate does, and why it's `small`",
            text="see /home/user/x, C:\\Users\\<name>, /home/$USER and ~/x\n",
        )
        self.only(Error.OK)

    def test_merge(self):
        self.commit("Add a file")
        self.move_main()
        self.git("merge", "--quiet", "-m", "Bring main in", "main")
        self.only(Error.ERR_CYCLIC_LINK, "is a merge commit")

    def test_author(self):
        self.commit("Add a file", GIT_AUTHOR_EMAIL="somebody@example.org")
        self.only(Error.ERR_UNAUTHORIZED, "the author of")

    def test_committer(self):
        self.commit("Add a file", GIT_COMMITTER_NAME="Somebody")
        self.only(Error.ERR_UNAUTHORIZED, "the committer of")
        self.assertNotIn("Somebody", land.identities(self.work, "main", "topic")[0])

    def test_prefixes(self):
        for subject in (
            "Fix: the gate",
            "Netphys: hold the lease",
            "Feat(desk)!: land",
        ):
            self.assertTrue(land.PREFIX.match(subject), subject)
        self.commit("Docs: say what it does")
        self.only(Error.ERR_INVALID_DECLARATION, "starts with the prefix `Docs:`")

    def test_unfinished(self):
        self.commit("Land a branch, WIP")
        self.only(Error.ERR_INVALID_DECLARATION, "says that it is unfinished")

    def test_sentence_case(self):
        self.commit("add a file")
        self.only(Error.ERR_INVALID_DECLARATION, "is not in sentence case")

    def test_title_case(self):
        self.commit("Add The New File Here")
        self.only(Error.ERR_INVALID_DECLARATION, "is not in sentence case")

    def test_attribution(self):
        self.commit("Add a file\n\nCo-Authored-By: Claude <noreply@example.org>")
        self.only(Error.ERR_INVALID_DECLARATION, "credits a tool")

    def test_secret(self):
        self.commit("Add a file", text=f"token = {TOKEN}\n")
        self.only(Error.ERR_INVALID_DATA, "file.txt:1 adds what looks like a token")
        self.assertNotIn(TOKEN, land.secrets(self.work, "main", "topic")[0])

    def test_secret_taken_away_again_is_still_in_the_history(self):
        self.commit("Add a file", text=f"token = {TOKEN}\n")
        self.commit("Take it away", text="nothing\n")
        self.only(Error.ERR_INVALID_DATA, "file.txt:1 adds what looks like a token")

    def test_private_path(self):
        self.commit("Add a file", text=f"one\ntwo {HOME_PATH}\n")
        self.only(
            Error.ERR_INVALID_DATA, "file.txt:2 adds a path in somebody's home folder"
        )


class LandTest(Repository):
    def test_lands_rebased_and_gated(self):
        self.commit("Add a file")
        base = self.move_main()
        head, was = quiet(land.land, self.landing())[0]
        self.assertEqual(was, base)
        self.assertEqual((self.on_host(), self.on_host("topic")), (head, head))
        self.assertEqual(self.gated, [(head, ["small"])])
        self.assertEqual(
            land.git(self.host_folder, "log", "--format=%s", "main").splitlines(),
            ["Add a file", "Move main", "Add a gate", "Start"],
        )

    def test_check_moves_nothing(self):
        self.commit("Add a file")
        before = self.on_host()
        self.refused(
            self.landing(check_only=True), Error.ERR_UNCONFIGURED, "nothing was pushed"
        )
        self.assertEqual((self.on_host(), len(self.gated)), (before, 1))

    def test_the_same_landing_again_has_the_same_commit(self):
        self.commit("Add a file")
        self.move_main()
        heads = set()
        for _ in range(2):
            self.refused(
                self.landing(check_only=True),
                Error.ERR_UNCONFIGURED,
                "it would move main",
            )
            heads.add(self.gated[0][0])
        self.assertEqual(len(heads), 1)

    def test_a_bad_commit_stops_it_before_the_gates(self):
        self.commit("fix: a file")
        self.refused(
            self.landing(),
            Error.ERR_INVALID_DECLARATION,
            "starts with the prefix `fix:`",
        )
        self.assertEqual(self.gated, [])

    def test_a_gate_that_fails(self):
        self.commit("Add a file")

        def fails(folder, head, names):
            raise Refused(Error.ERR_LINK_FAILED, "a gate did not pass")

        self.refused(
            self.landing(run_gates=fails), Error.ERR_LINK_FAILED, "a gate did not pass"
        )

    def test_a_hook_that_fails(self):
        self.commit("Add a file")
        self.refused(
            self.landing(
                hooks_pass=lambda folder, files: (
                    files == ["file.txt"] and not (folder / "file.txt").exists(),
                    "",
                )
            ),
            Error.ERR_SCRIPT_FAILED,
            "a hook refuses file.txt",
        )

    def test_gates_at_another_commit(self):
        self.commit("Add a file")
        self.refused(
            self.landing(run_gates=lambda folder, head, names: "0" * 40),
            Error.ERR_BUG,
            "the gates ran at 00000000",
        )

    def test_no_gate_named(self):
        self.commit("Add a file")
        self.refused(self.landing(gates=[]), Error.ERR_SKIP, "no gate was named")

    def test_no_such_gate(self):
        self.commit("Add a file")
        self.refused(
            self.landing(gates=["large"]),
            Error.ERR_DOES_NOT_EXIST,
            "no gate named large",
        )

    def test_nothing_to_land(self):
        self.refused(self.landing(), Error.ERR_ALREADY_EXISTS, "is on main already")

    def test_the_same_change_is_on_main_under_another_name(self):
        self.commit("Add a file")
        self.git("checkout", "--quiet", "main")
        self.commit("Move main", "other.txt")
        self.git("cherry-pick", "topic")
        self.git("push", "--quiet", str(self.host_folder), "main")
        self.refused(
            self.landing(),
            Error.ERR_ALREADY_EXISTS,
            "every change of topic is on main already",
        )

    def test_no_such_branch(self):
        self.commit("Add a file")
        landing = self.landing()
        landing.branch = "nowhere"
        self.refused(landing, Error.ERR_DOES_NOT_EXIST, "there is no branch nowhere")

    def test_a_conflict_needs_a_person(self):
        self.commit("Add a file", text="mine\n")
        self.move_main("theirs\n", "file.txt")
        landing = self.landing()
        landing.pause = 3600  # so a conflict that was tried again would hang here
        self.refused(landing, Error.ERR_ALREADY_IN_USE, "file.txt")

    def test_main_that_moves_during_the_gates(self):
        self.commit("Add a file")
        landing = self.landing()
        inner, moves = landing.run_gates, []

        def slow(folder, head, names):
            if not moves:
                moves.append(self.move_main())
            return inner(folder, head, names)

        landing.run_gates = slow
        head, base = quiet(land.land, landing)[0]
        self.assertEqual(
            (base, len(self.gated), self.gated[-1][0]), (moves[0], 2, head)
        )

    def test_main_that_never_rests(self):
        self.commit("Add a file")
        landing = self.landing()

        def always(folder, head, names):
            self.move_main(f"{head}\n")
            return head

        landing.run_gates = always
        with self.assertRaises(Refused) as caught:
            quiet(land.land, landing)
        self.assertIs(caught.exception.error, Error.ERR_BUSY)
        self.assertIn("main moved while the gates ran", str(caught.exception))

    def test_the_lease(self):
        """A push that comes between the last look and ours is not written over, and neither branch moves."""
        head = self.commit("Add a file")
        stale = self.on_host()
        moved = self.move_main()
        host = land.Host(str(self.host_folder), dict)
        with self.assertRaises(Refused) as caught:
            host.push(self.work, head, {"main": stale, "topic": None})
        self.assertIs(caught.exception.error, Error.ERR_BUSY, str(caught.exception))
        self.assertEqual(self.on_host(), moved)
        self.assertEqual(
            run(
                ["git", "rev-parse", "--verify", "--quiet", "topic"],
                folder=self.host_folder,
                check=False,
            ).returncode,
            1,
        )

    def test_work_that_is_only_on_the_host(self):
        self.commit("Add a file")
        self.git("push", "--quiet", str(self.host_folder), "topic")
        self.commit("Add from another desk", "elsewhere.txt")
        self.git("push", "--quiet", str(self.host_folder), "topic")
        self.git("reset", "--quiet", "--hard", "HEAD~1")
        self.refused(self.landing(), Error.ERR_ALREADY_EXISTS, "Add from another desk")
        quiet(land.land, self.landing(replace=True))
        self.assertEqual(self.on_host(), self.on_host("topic"))

    def test_postflight(self):
        self.assertEqual(
            land.host_commit(lambda branch: "a" * 40, "main", "a" * 40).error, Error.OK
        )
        self.assertEqual(
            land.host_commit(lambda branch: "b" * 40, "main", "a" * 40).error,
            Error.ERR_INVALID_DATA,
        )


class HooksTest(Repository):
    """Judged by whether prek succeeds, with a file that main already carries in a state the hooks refuse."""

    def result(self, passes):
        head = self.git("rev-parse", "HEAD")
        return land.hooks(self.work, self.git("rev-parse", "main"), head, passes)

    @staticmethod
    def passes(folder, files):
        return (
            not any("bad" in (folder / file).read_text() for file in files),
            "Passed",
        )  # what it prints is not read

    def test_a_new_fault(self):
        self.commit("Add a file", text="bad\n")
        self.assertIs(self.result(self.passes).error, Error.ERR_SCRIPT_FAILED)

    def test_a_fault_that_main_has(self):
        self.git("checkout", "--quiet", "main")
        self.commit("Add old", "old.txt", "bad\n")
        self.git("checkout", "--quiet", "-B", "topic")
        self.commit("Change old", "old.txt", "bad still\n")
        result = self.result(self.passes)
        self.assertIs(result.error, Error.OK)
        self.assertIn("old.txt", result.detail)

    def test_clean(self):
        self.commit("Add a file")
        self.assertIs(self.result(self.passes).error, Error.OK)


class GatesTest(Scratch):
    def a_run(self, *groups):
        """Each group: its gates' rows as gates/run.py writes them, and the logs."""
        made = gate_groups.Run("c" * 40, "Subject", self.folder)
        for number, (said, logs) in enumerate(groups, 1):
            group = gate_groups.Group(
                number, list(said), self.folder / f"Group-{number}"
            )
            last = group.state / "atelier-gates/last"
            last.mkdir(parents=True)
            lines = [
                f"| `{gate}` | {result} | 0 min 1 s |"
                for gate, result in said.items()
                if result != "not said"
            ]
            (last / "summary.md").write_text(
                "\n".join(["Gates at `cccccccc`", "", *lines, ""])
            )
            for gate, text in logs.items():
                (last / f"{gate}.log").write_text(text)
            made.groups.append(group)
        return made

    def test_groups_hold_every_gate_once(self):
        names = [gate for together in gate_groups.TOGETHER for gate in together] + [
            "new-one",
            "new-two",
        ]
        for most in (1, 3, 9):
            divided = gate_groups.divide(names, most)
            self.assertLessEqual(len(divided), most)
            self.assertEqual(
                sorted(gate for group in divided for gate in group), sorted(names)
            )

    def test_all_passed(self):
        made = self.a_run(({"a": "pass"}, {}), ({"b": "pass"}, {}))
        (member, text), _ = quiet(gate_groups.wait, made, lambda unit: False, 0)
        self.assertIs(member, Error.OK)
        self.assertIn("`cccccccc` (Subject): 2 of 2 passed", text)

    def test_the_first_failure_ends_the_wait_with_its_reason(self):
        log = "== first\nfine\n== second\nthe reason\n-- FAILED, exit 7: second\n-- skipped: third\n"
        made = self.a_run(
            ({"a": "running"}, {"a": "[1/9]"}), ({"b": "**FAIL**"}, {"b": log})
        )
        (member, text), _ = quiet(gate_groups.wait, made, lambda unit: True, 0)
        self.assertIs(member, Error.ERR_SCRIPT_FAILED)
        self.assertIn("FAILED, exit 7: second", text)
        self.assertIn("the reason", text)
        self.assertNotIn("fine", text)
        self.assertIn("ERR_BUSY: it runs step 1/9", text)

    def test_what_failed_has_its_own_member(self):
        for log, member in (
            ("a.cpp:3:4: error: no", Error.ERR_COMPILATION_FAILED),
            ("undefined reference to `x'", Error.ERR_LINK_FAILED),
            ("-- FAILED, exit 124: slow", Error.ERR_TIMEOUT),
            ("no", Error.ERR_SCRIPT_FAILED),
        ):
            with tempfile.TemporaryDirectory() as folder:
                self.folder = Path(folder)
                made = self.a_run(({"a": "**FAIL**"}, {"a": log + "\n"}))
                self.assertIs(
                    gate_groups.rows(made, lambda unit: False)["a"].error, member
                )

    def test_waiting_for_its_turn(self):
        made = self.a_run(({"a": "running", "b": "not run"}, {}))
        self.assertIs(
            gate_groups.rows(made, lambda unit: True)["b"].error, Error.ERR_SKIP
        )

    def test_a_unit_that_ended_without_a_verdict_is_a_failure(self):
        for said in ("running", "not run", "stopped", "not said"):
            with tempfile.TemporaryDirectory() as folder:
                self.folder = Path(folder)
                made = self.a_run(({"a": said}, {}))
                member, text = quiet(gate_groups.wait, made, lambda unit: False, 0)[0]
                self.assertIs(member, Error.ERR_UNAVAILABLE, said)
                self.assertIn("ended before it gave a result", text)

    def test_a_pass_counts_only_at_its_commit(self):
        made = self.a_run(({"a": "pass", "b": "**FAIL**"}, {}))
        with mock.patch.object(
            gate_groups, "runs", lambda home: [made]
        ), mock.patch.object(gate_groups, "unit_is_active", lambda unit: False):
            self.assertEqual(
                set(gate_groups.passed_already("c" * 40, ["a", "b"])), {"a"}
            )
            self.assertEqual(gate_groups.passed_already("d" * 40, ["a", "b"]), {})


class StatusTest(unittest.TestCase):
    def test_sample(self):
        text = "Attaching\n@[swapper/0]: 50\n@[swapper/1]: 25\n@[ld: x]: 25\n"
        self.assertEqual(
            status.read_sample(text, 4), [["idle", "300%"], ["ld: x", "100%"]]
        )

    def test_simulator_runs(self):
        text = "worker 01:02 /x/fdbserver -r simulation -f a/Cycle.toml -s 7 -b on\nworker 01:02 grep fdbserver -r simulation\n"
        self.assertEqual(
            status.simulator_rows(text), [["worker", "01:02", "Cycle.toml", "7"]]
        )

    def test_without_sudo_it_still_prints(self):
        with mock.patch.object(status, "machine_program", lambda name: None):
            self.assertIn("sudo", status.programs())
            self.assertIn("sudo", status.store())


class FakeMachine(setup.Machine):
    """A folder with the files of a machine that has everything, and answers that a test can change."""

    def __init__(self, folder):
        super().__init__(str(folder))
        self.address = setup.Answer(
            Error.OK, json.dumps({"isPublic": True, "publicSigningKeys": [setup.KEY]})
        )
        self.answers = {
            "--version": "nix 2",
            "info": "",
            "getFlake": "true",
            "sandbox": "true",
            "-n": "",
            "user.email": ADDRESS,
        }
        files = {
            "/proc/sys/kernel/ostype": "Linux\n",
            "/proc/sys/kernel/osrelease": "6.0\n",
            "/proc/meminfo": "MemTotal:       64000000 kB\n",
            "/etc/group": "nixbld:x:30000:\n",
            "/etc/passwd": "root:x:0:0::/:/bin/sh\n",
            "/sys/kernel/btf/vmlinux": "x",
            "/proc/self/ns/net": "x",
            "/lib/modules/6.0/modules.dep": "kernel/sch_netem.ko:\nkernel/sch_fq.ko:\n",
            "/etc/nix/nix.conf": "a = b\n!include nix.custom.conf\n",
        }
        for name, text in files.items():
            self.put(name, text)
        self.path("/run/systemd/system").mkdir(parents=True)

    def put(self, name, text):
        self.path(name).parent.mkdir(parents=True, exist_ok=True)
        self.path(name).write_text(text)

    def run(self, *command, timeout=60):
        """What the word says; None is a program that fails."""
        text = next(
            (
                answer
                for word, answer in self.answers.items()
                if any(word in part for part in command)
            ),
            "",
        )
        return (
            setup.Answer(Error.ERR_SCRIPT_FAILED)
            if text is None
            else setup.Answer(Error.OK, text)
        )

    def fetch(self, address):
        return self.address


class SetupTest(Scratch):
    def setUp(self):
        super().setUp()
        self.machine = FakeMachine(self.folder)
        disk = mock.patch.object(
            setup.shutil, "disk_usage", lambda path: mock.Mock(free=self.free)
        )
        self.free = 200 * 10**9
        disk.start()
        self.addCleanup(disk.stop)

    def test_a_machine_that_can_start(self):
        for check in setup.preflight(self.machine, tokens=False):
            self.assertIs(check.run().error, Error.OK, check.name)

    def test_each_check_sees_its_own_fault(self):
        machine = self.machine
        faults = [
            (
                setup.is_linux_with_systemd,
                Error.ERR_UNCONFIGURED,
                lambda: machine.path("/run/systemd/system").rmdir(),
            ),
            (
                setup.nix_is_there,
                Error.ERR_UNAVAILABLE,
                lambda: machine.answers.update({"--version": None}),
            ),
            (
                setup.daemon_answers,
                Error.ERR_CANT_CONNECT,
                lambda: machine.answers.update({"info": None}),
            ),
            (
                setup.flakes_are_on,
                Error.ERR_UNCONFIGURED,
                lambda: machine.answers.update({"getFlake": "false"}),
            ),
            (
                setup.sandbox_is_on,
                Error.ERR_UNCONFIGURED,
                lambda: machine.answers.update({"sandbox": "relaxed"}),
            ),
            (
                setup.sudo_works,
                Error.ERR_UNAUTHORIZED,
                lambda: machine.answers.update({"-n": None}),
            ),
            (
                setup.build_group,
                Error.ERR_UNCONFIGURED,
                lambda: machine.put("/etc/group", "users:x:1:\n"),
            ),
            (
                setup.room_on_disk,
                Error.ERR_FILE_CANT_WRITE,
                lambda: setattr(self, "free", 90 * 10**9),
            ),
            (
                setup.enough_memory,
                Error.ERR_OUT_OF_MEMORY,
                lambda: machine.put("/proc/meminfo", "MemTotal: 8000000 kB\n"),
            ),
            (
                setup.kernel_support,
                Error.ERR_UNAVAILABLE,
                lambda: machine.put(
                    "/lib/modules/6.0/modules.dep", "kernel/sch_fq.ko:\n"
                ),
            ),
            (
                setup.git_address,
                Error.ERR_UNCONFIGURED,
                lambda: machine.answers.update({"user.email": "somebody@example.org"}),
            ),
        ]
        for check, member, plant in faults:
            self.assertIs(check(machine).error, Error.OK, check.__name__)
            plant()
            result = check(machine)
            self.assertIs(result.error, member, check.__name__)
            self.assertTrue(result.detail)
            self.assertNotIn("somebody", result.detail)

    def test_the_cache_down_closed_and_with_another_key(self):
        other = json.dumps(
            {"isPublic": True, "publicSigningKeys": ["v-sekai-fire.cachix.org-1:other"]}
        )
        for text, member in (
            ("", Error.ERR_CANT_RESOLVE),
            ("", Error.ERR_DOES_NOT_EXIST),
            (other, Error.ERR_INVALID_DATA),
        ):
            self.machine.address = setup.Answer(Error.OK if text else member, text)
            self.assertIs(setup.cache_answers(self.machine).error, member)

    def test_what_a_failed_request_means(self):
        def answered(code):
            return github.urllib.error.HTTPError("https://host", code, "", None, None)

        for problem, member in (
            (answered(503), Error.ERR_CANT_CONNECT),
            (answered(403), Error.ERR_UNAUTHORIZED),
            (answered(404), Error.ERR_DOES_NOT_EXIST),
            (answered(422), Error.ERR_QUERY_FAILED),
            (TimeoutError("timed out"), Error.ERR_TIMEOUT),
            (
                github.urllib.error.URLError("[Errno -2] Name or service not known"),
                Error.ERR_CANT_RESOLVE,
            ),
        ):
            self.assertIs(github.http_error(problem), member)

    def apply(self):
        program = self.folder / "store-program"
        program.mkdir(exist_ok=True)
        return quiet(
            setup.change, self.machine, "[Service]\n", "worker", lambda: str(program)
        )[0]

    def test_puts_everything_in_place_once(self):
        before = self.machine.read("/etc/nix/nix.conf")
        self.assertFalse(
            any(setup.items(self.machine, "[Service]\n", "worker").values())
        )
        self.assertTrue(self.apply())
        self.assertEqual(
            {
                name
                for name, there in setup.items(
                    self.machine, "[Service]\n", "worker"
                ).items()
                if not there
            },
            set(),
        )
        after = self.machine.read("/etc/nix/nix.custom.conf")
        self.assertFalse(self.apply(), "nix's configuration was changed again")
        self.assertEqual(self.machine.read("/etc/nix/nix.custom.conf"), after)
        self.assertEqual(self.machine.read("/etc/nix/nix.conf"), before)
        self.assertEqual(self.machine.read("/etc/passwd").count("sccache-store"), 1)

    def test_keeps_a_copy_and_adds_only_what_is_missing(self):
        old = "extra-substituters = https://other\n" + setup.CACHE_LINES
        self.machine.put("/etc/nix/nix.custom.conf", old)
        self.apply()
        self.assertEqual(
            self.machine.read("/etc/nix/nix.custom.conf").count(setup.KEY), 1
        )
        self.assertEqual(
            [
                path.read_text()
                for path in self.folder.glob("etc/nix/nix.custom.conf.before-*")
            ],
            [old],
        )

    def test_each_item_missing_is_seen(self):
        self.apply()
        faults = {
            "the binary cache": lambda: self.machine.put(
                "/etc/nix/nix.custom.conf",
                self.machine.read("/etc/nix/nix.custom.conf").replace(setup.KEY, "key"),
            ),
            "the store's program": lambda: (self.folder / "store-program").rmdir(),
            "the store's service file": lambda: self.machine.put(
                setup.UNIT, "[Service]\nother\n"
            ),
            "the store's user": lambda: self.machine.put("/etc/passwd", ""),
        }
        gone = set()
        for name, plant in faults.items():
            plant()
            gone.add(name)
            found = {
                item
                for item, there in setup.items(
                    self.machine, "[Service]\n", "worker"
                ).items()
                if not there
            }
            self.assertEqual(
                {item for item in found if any(item.startswith(each) for each in gone)},
                found,
            )
            self.assertEqual(len(found), len(gone))


class StoreProofTest(Scratch):
    def test_builds(self):
        self.assertEqual(store_proof.builds_survived(set(), set()).error, Error.OK)
        self.assertEqual(store_proof.builds_survived({1, 2}, {2, 3}).error, Error.OK)
        self.assertEqual(
            store_proof.builds_survived({1, 2}, {3}).error, Error.ERR_INVALID_DATA
        )

    def test_from_the_cache(self):
        def absent(source, store):
            raise Refused(Error.ERR_CANT_CONNECT, "no answer")

        def proof(fetch, signed):
            check = Check(
                "cache",
                lambda: store_proof.from_the_cache(
                    self.folder, "key:x", fetch, lambda *words: signed
                ),
            )
            return flight.result_of(check).error

        here = lambda source, store: "/nix/store/a"  # noqa: E731
        self.assertIs(proof(here, True), Error.OK)
        self.assertIs(proof(here, False), Error.ERR_FILE_CORRUPT)
        self.assertIs(proof(absent, True), Error.ERR_CANT_CONNECT)

    def sharing(self, answers, objects=None):
        said = iter(answers)
        return store_proof.Sharing(
            ["one", "two", "three"],
            lambda user: next(said),
            lambda user: (objects or {}).get(user, b"same"),
            lambda: None,
        )

    def test_sharing(self):
        files = store_proof.FILES
        good = self.sharing([(0, files), (files, 0), (files, 0)])
        self.assertEqual(
            (good.second_user_hits().error, good.survives_a_restart().error),
            (Error.OK, Error.OK),
        )
        self.assertEqual(
            self.sharing([(0, files), (0, files)]).second_user_hits().error,
            Error.ERR_INVALID_DATA,
        )
        self.assertEqual(
            self.sharing([(files, 0), (files, 0)]).second_user_hits().error,
            Error.ERR_INVALID_DATA,
        )
        other = {"two": b"other"}
        self.assertEqual(
            self.sharing([(0, files), (files, 0)], other).second_user_hits().error,
            Error.ERR_FILE_CORRUPT,
        )
        forgets = self.sharing([(0, files), (files, 0), (0, files)])
        forgets.second_user_hits()
        self.assertEqual(forgets.survives_a_restart().error, Error.ERR_INVALID_DATA)


# A check that cannot fail is not a check: with each of these broken, its test has to fail.
class FetchTest(Repository):
    def test_it_moves_the_refs_of_origin_and_nothing_else(self):
        commit = self.move_main()
        before = self.git("status", "--porcelain", "--branch")
        host = land.Host(str(self.host_folder), dict)
        lines = fetch.fetch(host, self.work, ["main"])
        self.assertEqual(self.git("rev-parse", "refs/remotes/origin/main"), commit)
        self.assertIn("Move main", lines[0])
        self.assertEqual(self.git("status", "--porcelain", "--branch"), before)
        with self.assertRaises(Refused) as caught:
            fetch.fetch(host, self.work, ["absent"])
        self.assertIs(caught.exception.error, Error.ERR_DOES_NOT_EXIST)


class TriageTest(unittest.TestCase):
    def test_a_pull_request_is_not_an_issue(self):
        one = {
            "number": 7,
            "updated_at": "2026-12-01T00:00:00Z",
            "comments": 2,
            "title": "A real issue",
        }
        rows = triage.issue_rows([one, {**one, "number": 8, "pull_request": {}}])
        self.assertEqual(rows, [["#7", "2026-12-01", 2, "A real issue"]])

    def pull(self, mergeable, state):
        head = {"ref": "branch", "sha": "a" * 40}
        counts = {"commits": 1, "changed_files": 2, "title": "One"}
        return {
            "number": 1,
            "draft": False,
            "mergeable": mergeable,
            "mergeable_state": state,
            "head": head,
        } | counts

    def test_mergeability(self):
        for mergeable, state, wanted in (
            (True, "clean", "yes"),
            (True, "behind", "yes, behind"),
            (False, "dirty", "no"),
            (None, "unknown", "GitHub has not said"),
        ):
            self.assertEqual(triage.pull_row(self.pull(mergeable, state))[2], wanted)

    def test_it_asks_again_until_github_has_said(self):
        hub = mock.Mock()
        hub.call.side_effect = [self.pull(None, "unknown"), self.pull(True, "clean")]
        self.assertTrue(triage.one_pull(hub, 1, pause=0)["mergeable"])
        self.assertEqual(hub.call.call_count, 2)


class LiveDeskTest(Scratch):
    def states(self, state):
        return dict.fromkeys(live_desk.UNITS, state)

    def call(self, before, after, *words, answers=True):
        found = [self.states(before), self.states(after)]
        started = []

        def wrap(command, folder):
            started.append(Path(command[1]).name)
            return Error.OK

        discovery = passed() if answers else Result(Error.ERR_CANT_CONNECT, "no answer")
        with (
            mock.patch.object(live_desk, "states", side_effect=found),
            mock.patch.object(live_desk, "script", lambda name: Path(name)),
            mock.patch.object(live_desk, "checkout", lambda: self.folder),
            mock.patch.object(live_desk, "wrap", wrap),
            mock.patch.object(live_desk, "discovery", lambda: discovery),
            mock.patch.object(flight.time, "sleep"),
        ):
            try:
                ended, _ = quiet(live_desk.live_desk, list(words))
            except Refused as refusal:
                ended = refusal.error
        return ended, started

    def test_up_and_down(self):
        self.assertEqual(
            self.call("inactive", "active", "up"), (Error.OK, ["live_desk_start.sh"])
        )
        self.assertEqual(
            self.call("active", "inactive", "down"), (Error.OK, ["live_desk_stop.sh"])
        )

    def test_a_desk_that_runs_is_left_alone(self):
        self.assertEqual(
            self.call("active", "active", "up"), (Error.ERR_ALREADY_IN_USE, [])
        )

    def test_check_starts_and_stops_nothing(self):
        self.assertEqual(
            self.call("inactive", "active", "up", "--check"),
            (Error.ERR_UNCONFIGURED, []),
        )
        self.assertEqual(
            self.call("active", "inactive", "down", "--check"),
            (Error.ERR_UNCONFIGURED, []),
        )

    def test_one_that_did_not_come_up_or_go_down(self):
        self.assertIs(self.call("inactive", "failed", "up")[0], Error.ERR_UNAVAILABLE)
        self.assertIs(
            self.call("inactive", "active", "up", answers=False)[0],
            Error.ERR_CANT_CONNECT,
        )
        self.assertIs(
            self.call("active", "active", "down")[0], Error.ERR_ALREADY_IN_USE
        )

    def test_the_units_are_those_of_the_script(self):
        path = Path(__file__).parent.parent / "client/desk/live_desk_stop.sh"
        if not path.is_file():
            self.skipTest("the desk alone is here, and not the checkout")
        for unit in live_desk.UNITS:
            self.assertIn(unit.removeprefix("atelier-live-desk-"), path.read_text())

    def test_line_ends_that_bash_refuses(self):
        (self.folder / "client/desk").mkdir(parents=True)
        (self.folder / "client/desk/one.sh").write_bytes(b"echo\r\n")
        with mock.patch.object(live_desk, "checkout", lambda: self.folder):
            for name, member in (
                ("one.sh", Error.ERR_FILE_CORRUPT),
                ("two.sh", Error.ERR_FILE_NOT_FOUND),
            ):
                with self.assertRaises(Refused) as caught:
                    live_desk.script(name)
                self.assertIs(caught.exception.error, member)


MUTATIONS = [
    (
        "the runner takes every result as passed",
        "FlightTest.test_the_first_failure_and_nothing_after_it",
        flight,
        "result_of",
        lambda check: check.run() and passed(),
    ),
    (
        "a member is told to be tried again that must not be",
        "FlightTest.test_only_what_advises_it_is_tried_again",
        error,
        "advice_for",
        lambda member: Advice.TRY_AGAIN,
    ),
    (
        "the scan for tokens finds none",
        "CommitChecksTest.test_secret",
        land,
        "SECRET",
        re.compile(r"(?!)"),
    ),
    (
        "the scan for private paths finds none",
        "CommitChecksTest.test_private_path",
        land,
        "PRIVATE_PATH",
        re.compile(r"(?!)"),
    ),
    (
        "the postflight does not compare main",
        "LandTest.test_postflight",
        land,
        "host_commit",
        lambda commit_of, branch, gated: passed(),
    ),
    (
        "a group that ended early counts as passed",
        "GatesTest.test_a_unit_that_ended_without_a_verdict_is_a_failure",
        gate_groups,
        "read_row",
        lambda written, taken, log, running, group: gate_groups.GateRow(
            Error.OK, "", taken, group
        ),
    ),
    (
        "the cache's key is not compared",
        "SetupTest.test_the_cache_down_closed_and_with_another_key",
        setup,
        "cache_answers",
        lambda machine: passed(),
    ),
    (
        "killed builds are not seen",
        "StoreProofTest.test_builds",
        store_proof,
        "builds_survived",
        lambda before, after: passed(),
    ),
]


def suite(name: str | None = None) -> unittest.TestResult:
    module, loader = sys.modules[__name__], unittest.defaultTestLoader
    loaded = (
        loader.loadTestsFromName(name, module)
        if name
        else loader.loadTestsFromModule(module)
    )
    with contextlib.redirect_stdout(io.StringIO()):
        return unittest.TextTestRunner(stream=io.StringIO(), verbosity=0).run(loaded)


def main(words: list[str]) -> Error:
    parser = Parser("self-test", __doc__)
    parser.add_argument(
        "--mutate",
        action="store_true",
        help="then break checks on purpose; the suite has to see each",
    )
    options = parser.parse_args(words)
    result = suite()
    for test, text in result.failures + result.errors:
        print(f"{Error.ERR_SCRIPT_FAILED.name}: {test}\n{common.redact(text)}")
    failed = len(result.failures) + len(result.errors)
    print(f"{result.testsRun} checks, {failed} failed")
    if failed or not result.testsRun:
        return Error.ERR_SCRIPT_FAILED
    if options.mutate:
        for name, test, module, attribute, broken in MUTATIONS:
            with mock.patch.object(module, attribute, broken):
                seen = not suite(test).wasSuccessful()
            print(f"control: {name}: {'caught' if seen else 'NOT CAUGHT'}", flush=True)
            if not seen:
                return Error.ERR_BUG
    return Error.OK
