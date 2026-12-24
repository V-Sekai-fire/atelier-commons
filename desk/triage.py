# triage.py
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

"""The open issues and pull requests, as triage needs them. It reads, and changes nothing.

  desk issues           number, last change, comments and title
  desk issues --text    with the start of each text
  desk pulls            whether each merges, its branch, its commit and its size
"""

import time

from common import Parser, table
from error import Error
from github import GitHub, connect


def issue_rows(found: list[dict]) -> list[list]:
    """GitHub lists a pull request as an issue too."""
    return [
        [f"#{one['number']}", one["updated_at"][:10], one["comments"], one["title"]]
        for one in found
        if "pull_request" not in one
    ]


def pull_row(pull: dict) -> list:
    merges = {True: "yes", False: "no", None: "GitHub has not said"}[pull["mergeable"]]
    if pull["mergeable"] and pull["mergeable_state"] != "clean":
        merges += f", {pull['mergeable_state']}"
    return [
        f"#{pull['number']}",
        "draft" if pull["draft"] else "ready",
        merges,
        pull["head"]["ref"],
        pull["head"]["sha"][:8],
        f"{pull['commits']} commits, {pull['changed_files']} files",
        pull["title"],
    ]


def one_pull(hub: GitHub, number: int, pause: float = 2) -> dict:
    """GitHub works out whether a pull request merges only when asked, so the first answer can lack it."""
    for _ in range(5):
        pull = hub.call("GET", f"/pulls/{number}")
        if pull["mergeable"] is not None:
            break
        time.sleep(pause)
    return pull


def every_page(hub: GitHub, path: str) -> list[dict]:
    found = []
    for page in range(1, 100):
        more = hub.call("GET", f"{path}&per_page=100&page={page}")
        found += more
        if len(more) < 100:
            break
    return found


def issues(words: list[str]) -> Error:
    parser = Parser("issues", __doc__)
    parser.add_argument("--text", action="store_true", help="the start of each text")
    options = parser.parse_args(words)
    found = every_page(connect(), "/issues?state=open")
    print(table(["Issue", "Changed", "Comments", "Title"], issue_rows(found)))
    if options.text:
        for one in found:
            if "pull_request" not in one:
                text = " ".join((one["body"] or "").split())
                print(f"\n#{one['number']} {one['title']}\n  {text[:420]}")
    return Error.OK


def pulls(words: list[str]) -> Error:
    Parser("pulls", __doc__).parse_args(words)
    hub = connect()
    numbers = [pull["number"] for pull in every_page(hub, "/pulls?state=open")]
    rows = [pull_row(one_pull(hub, number)) for number in numbers]
    headings = ["Pull", "State", "Merges", "Branch", "Commit", "Size", "Title"]
    print(table(headings, rows))
    return Error.OK
