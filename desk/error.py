# error.py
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

"""How anything here ends: a member of the Godot Engine's `Error` enumeration, by name.

The names and their order are those of core/error/error_list.h in V-Sekai-fire/godot-4-8-stable at commit
2f0795f5b226e00af2a628bffcea62cbd31bbb42 (MIT; its notice is in godot_error_list.txt, the copy that `desk self-test`
compares this with). So the numbers are the engine's own. No member is made up here, and ERR_MAX, which the engine
never returns, is left out. A member's number is used in one place, where the program ends (desk.py).
"""

import enum


class Advice(enum.Enum):
    """What to do about a result. A dependency that is down and one that is set wrongly must stay apart."""

    GO_ON = "go on"
    TRY_AGAIN = "try again"
    PERSON = "a person must act"
    STOP = "do not go on"


class Error(enum.Enum):
    def _generate_next_value_(name, start, count, last_values):  # noqa: B902
        return count

    OK = enum.auto()
    FAILED = enum.auto()
    ERR_UNAVAILABLE = enum.auto()
    ERR_UNCONFIGURED = enum.auto()
    ERR_UNAUTHORIZED = enum.auto()
    ERR_PARAMETER_RANGE_ERROR = enum.auto()
    ERR_OUT_OF_MEMORY = enum.auto()
    ERR_FILE_NOT_FOUND = enum.auto()
    ERR_FILE_BAD_DRIVE = enum.auto()
    ERR_FILE_BAD_PATH = enum.auto()
    ERR_FILE_NO_PERMISSION = enum.auto()
    ERR_FILE_ALREADY_IN_USE = enum.auto()
    ERR_FILE_CANT_OPEN = enum.auto()
    ERR_FILE_CANT_WRITE = enum.auto()
    ERR_FILE_CANT_READ = enum.auto()
    ERR_FILE_UNRECOGNIZED = enum.auto()
    ERR_FILE_CORRUPT = enum.auto()
    ERR_FILE_MISSING_DEPENDENCIES = enum.auto()
    ERR_FILE_EOF = enum.auto()
    ERR_CANT_OPEN = enum.auto()
    ERR_CANT_CREATE = enum.auto()
    ERR_QUERY_FAILED = enum.auto()
    ERR_ALREADY_IN_USE = enum.auto()
    ERR_LOCKED = enum.auto()
    ERR_TIMEOUT = enum.auto()
    ERR_CANT_CONNECT = enum.auto()
    ERR_CANT_RESOLVE = enum.auto()
    ERR_CONNECTION_ERROR = enum.auto()
    ERR_CANT_ACQUIRE_RESOURCE = enum.auto()
    ERR_CANT_FORK = enum.auto()
    ERR_INVALID_DATA = enum.auto()
    ERR_INVALID_PARAMETER = enum.auto()
    ERR_ALREADY_EXISTS = enum.auto()
    ERR_DOES_NOT_EXIST = enum.auto()
    ERR_DATABASE_CANT_READ = enum.auto()
    ERR_DATABASE_CANT_WRITE = enum.auto()
    ERR_COMPILATION_FAILED = enum.auto()
    ERR_METHOD_NOT_FOUND = enum.auto()
    ERR_LINK_FAILED = enum.auto()
    ERR_SCRIPT_FAILED = enum.auto()
    ERR_CYCLIC_LINK = enum.auto()
    ERR_INVALID_DECLARATION = enum.auto()
    ERR_DUPLICATE_SYMBOL = enum.auto()
    ERR_PARSE_ERROR = enum.auto()
    ERR_BUSY = enum.auto()
    ERR_SKIP = enum.auto()
    ERR_HELP = enum.auto()
    ERR_BUG = enum.auto()
    ERR_PRINTER_ON_FIRE = enum.auto()

    @property
    def advice(self) -> Advice:
        return advice_for(self)


def advice_for(error: Error) -> Advice:
    """The three meanings of V-Sekai-fire/flightcheck, for every member. A member without one is a fault here."""
    match error:
        case Error.OK:
            return Advice.GO_ON
        case (
            Error.ERR_TIMEOUT
            | Error.ERR_CANT_CONNECT
            | Error.ERR_CANT_RESOLVE
            | Error.ERR_CONNECTION_ERROR
            | Error.ERR_CANT_ACQUIRE_RESOURCE
            | Error.ERR_CANT_FORK
            | Error.ERR_FILE_ALREADY_IN_USE
            | Error.ERR_LOCKED
            | Error.ERR_BUSY
        ):
            return Advice.TRY_AGAIN
        case (
            Error.ERR_UNAVAILABLE
            | Error.ERR_UNCONFIGURED
            | Error.ERR_UNAUTHORIZED
            | Error.ERR_PARAMETER_RANGE_ERROR
            | Error.ERR_OUT_OF_MEMORY
            | Error.ERR_FILE_NOT_FOUND
            | Error.ERR_FILE_BAD_DRIVE
            | Error.ERR_FILE_BAD_PATH
            | Error.ERR_FILE_NO_PERMISSION
            | Error.ERR_FILE_CANT_OPEN
            | Error.ERR_FILE_CANT_WRITE
            | Error.ERR_FILE_CANT_READ
            | Error.ERR_FILE_MISSING_DEPENDENCIES
            | Error.ERR_CANT_OPEN
            | Error.ERR_CANT_CREATE
            | Error.ERR_QUERY_FAILED
            | Error.ERR_ALREADY_IN_USE
            | Error.ERR_INVALID_PARAMETER
            | Error.ERR_ALREADY_EXISTS
            | Error.ERR_DOES_NOT_EXIST
            | Error.ERR_DATABASE_CANT_READ
            | Error.ERR_DATABASE_CANT_WRITE
            | Error.ERR_METHOD_NOT_FOUND
            | Error.ERR_SKIP
            | Error.ERR_HELP
        ):
            return Advice.PERSON
        case (
            Error.FAILED
            | Error.ERR_FILE_UNRECOGNIZED
            | Error.ERR_FILE_CORRUPT
            | Error.ERR_FILE_EOF
            | Error.ERR_INVALID_DATA
            | Error.ERR_COMPILATION_FAILED
            | Error.ERR_LINK_FAILED
            | Error.ERR_SCRIPT_FAILED
            | Error.ERR_CYCLIC_LINK
            | Error.ERR_INVALID_DECLARATION
            | Error.ERR_DUPLICATE_SYMBOL
            | Error.ERR_PARSE_ERROR
            | Error.ERR_BUG
            | Error.ERR_PRINTER_ON_FIRE
        ):
            return Advice.STOP
        case _:
            raise NotImplementedError(f"no advice for {error}")


class Refused(Exception):
    """A command that stops on purpose, with the reason for people and the member for programs."""

    def __init__(self, error: Error, message: str):
        super().__init__(message)
        self.error = error
