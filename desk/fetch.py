# fetch.py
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

"""Fetch branches of GitHub into this checkout's origin/ refs, where git has no login of its own.

  desk fetch                  main
  desk fetch <branch> ...     these branches

Only the refs under origin/ move: no branch of yours and no file changes.
"""

from common import REPOSITORY, Parser, checkout, output
from error import Error, Refused
from land import Host, github_credentials


def fetch(host: Host, folder, branches: list[str]) -> list[str]:
    lines = []
    for branch in branches:
        commit = host.fetch(folder, branch, f"refs/remotes/origin/{branch}")
        if not commit:
            raise Refused(Error.ERR_DOES_NOT_EXIST, f"GitHub has no branch {branch}")
        said = output(["git", "log", "-1", "--format=%h %cs %s", commit], folder=folder)
        lines.append(f"origin/{branch} {said}")
    return lines


def main(words: list[str]) -> Error:
    parser = Parser("fetch", __doc__)
    parser.add_argument("branches", nargs="*", default=["main"])
    options = parser.parse_args(words)
    host = Host(f"https://github.com/{REPOSITORY}.git", github_credentials)
    print("\n".join(fetch(host, checkout(), options.branches or ["main"])))
    return Error.OK
