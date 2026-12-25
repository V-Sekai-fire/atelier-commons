# flight.py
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

"""Preflight ("can this start?") and postflight ("did this finish provably sound?").

The pattern is that of the library V-Sekai-fire/flightcheck (MIT), written again here in the language of the desk: a
check is a small function that returns a Result. A preflight that fails stops for a person, or for whoever called the
command: nothing here repairs what a check found.
"""

import time
from collections.abc import Callable
from dataclasses import dataclass

from error import Advice, Error, Refused


@dataclass
class Result:
    error: Error
    detail: str = ""


@dataclass
class Check:
    name: str
    run: Callable[[], Result]


def passed(note: str = "") -> Result:
    return Result(Error.OK, note)


def result_of(check: Check) -> Result:
    try:
        return check.run()
    except Refused as refusal:
        return Result(refusal.error, str(refusal))


def fly(
    title: str,
    checks: list[Check],
    every: bool = False,
    attempts: int = 1,
    pause: float = 5,
) -> Result:
    """Run the checks in order. The answer is that of the first failure, and nothing runs after it; with `every`, the
    rest still run and each failure is listed. A check whose failure advises to try again is asked up to `attempts`
    times; no other is asked twice."""
    first = passed()
    failed = []
    for check in checks:
        print(f"Checking {check.name}... ", end="", flush=True)
        result = result_of(check)
        for _ in range(attempts - 1):
            if result.error.advice is not Advice.TRY_AGAIN:
                break
            time.sleep(pause)
            result = result_of(check)
        if result.error is Error.OK:
            print(f"OK ({result.detail})" if result.detail else "OK")
            continue
        print(f"{result.error.name}: " + result.detail.replace("\n", "\n  "))
        if first.error is Error.OK:
            first = result
        failed.append(check.name)
        if not every:
            break
    if failed:
        print(
            f"\n{title}: {'; '.join(failed)}: {first.error.name}, {first.error.advice.value}",
            flush=True,
        )
    else:
        print(f"\nAll {title} checks passed.", flush=True)
    return first


def must_fly(title: str, checks: list[Check]) -> None:
    first = fly(title, checks)
    if first.error is not Error.OK:
        raise Refused(first.error, first.detail.splitlines()[0])
