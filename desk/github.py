# github.py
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

"""GitHub's interface, for one organisation, with the token kept in this process."""

import json
import urllib.error
import urllib.request

from common import REPOSITORY, github_token, not_there
from error import Error, Refused


def http_error(error: Exception) -> Error:
    """The member for a request that failed."""
    if isinstance(error, urllib.error.HTTPError):
        if error.code >= 500:
            return Error.ERR_CANT_CONNECT
        if error.code in (401, 403):
            return Error.ERR_UNAUTHORIZED
        return Error.ERR_DOES_NOT_EXIST if error.code == 404 else Error.ERR_QUERY_FAILED
    return not_there(str(getattr(error, "reason", error))) or Error.ERR_CANT_CONNECT


class GitHub:
    def __init__(self, token: str, repository: str = REPOSITORY):
        self.token = token
        self.repository = repository

    def call(self, method: str, path: str, body: dict | None = None):
        request = urllib.request.Request(
            f"https://api.github.com/repos/{self.repository}{path}",
            method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={
                "Authorization": f"Bearer {self.token}",
                "Accept": "application/vnd.github+json",
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=40) as answer:
                return json.load(answer)
        except (urllib.error.URLError, TimeoutError) as error:
            raise Refused(
                http_error(error), f"GitHub, asked to {method} {path}: {error}"
            ) from None

    def branch_commit(self, branch: str) -> str:
        return self.call("GET", f"/git/ref/heads/{branch}")["object"]["sha"]

    def open_pulls(self, branch: str) -> list[dict]:
        owner = self.repository.split("/")[0]
        return self.call("GET", f"/pulls?state=open&head={owner}:{branch}")

    def close_pull(self, number: int, line: str) -> None:
        self.call("POST", f"/issues/{number}/comments", {"body": line})
        if self.call("GET", f"/pulls/{number}")["state"] == "open":
            self.call("PATCH", f"/pulls/{number}", {"state": "closed"})


def connect(repository: str = REPOSITORY) -> GitHub:
    return GitHub(github_token(), repository)
