<!-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# The desk's commands

Every procedure of the desk is a command of the one flake. Run them on Linux, or in WSL, from a checkout that git can
read there:

```bash
nix run .#desk -- list                # each command in one line
nix run .#desk -- <command> --help    # what it does and takes
nix run .#desk -- <command> --check   # for one that changes a machine or GitHub: say what it would do
nix run .#desk -- self-test           # every command's offline checks, in under a minute; gates/desk.sh runs it
```

| Command | What it does |
| --- | --- |
| `setup` | Brings a machine to the state of this desk: the binary cache, the compiler store, the build sandbox |
| `status` | What the machine is doing: programs, services, gate runs, the compiler store, simulators |
| `gates` | Runs the gates of a commit in groups side by side, each in its own clone, and reads them as one table |
| `land` | Rebases a branch onto `main`, checks it, gates it, pushes it, and proves that `main` is what was gated |

## First use on a new machine

1. Install Nix in its multi-user form, and in WSL turn systemd on.
2. Clone this repository inside Linux. A worktree that Git for Windows made can't be read from WSL, because its path is
   a Windows one.
3. Run `nix run .#desk -- setup --check`. It lists what is missing, and changes nothing. A machine that won't push,
   publish, or deploy takes `--without-tokens`.
4. Run `nix run .#desk -- setup`. It checks again before it touches anything, and proves the result at the end.

## Land a branch

```bash
nix run .#desk -- land <branch> --gates no_fnv,layers --check   # everything but the push
nix run .#desk -- land <branch> --gates no_fnv,layers           # and the push
```

A gate that passed at the same commit isn't run twice, so the second is quick when `main` hasn't moved.

## How a command ends

The last line is a member of the Godot Engine's `Error`, and the exit status is that member's own number. A plain
reason follows the name when it isn't `OK`. The members here:

| Member | What it means in these commands |
| --- | --- |
| `OK` | It's so: every check passed, or everything is in place |
| `ERR_UNCONFIGURED` | Something isn't set up. With `--check`: there's something to do |
| `ERR_UNAVAILABLE` | A program or a kernel feature isn't there; or a gate's group ended before its result |
| `ERR_UNAUTHORIZED` | A credential is missing or refused; or a commit's author or committer isn't the one in `AGENTS.md` |
| `ERR_CANT_CONNECT`, `ERR_CANT_RESOLVE`, `ERR_TIMEOUT` | A host or a service doesn't answer, has no address, or is too slow |
| `ERR_BUSY` | A gate still runs; or `main` moved since the gates ran |
| `ERR_LOCKED` | Another run of the same command holds it |
| `ERR_SKIP` | Not run: a gate that waits for its turn, no gate was named, or the command was stopped |
| `ERR_SCRIPT_FAILED`, `ERR_COMPILATION_FAILED`, `ERR_LINK_FAILED` | A gate, a hook, or a program failed, by what failed in it |
| `ERR_INVALID_DECLARATION` | A commit's subject or message isn't as `AGENTS.md` asks |
| `ERR_CYCLIC_LINK` | A merge commit in the branch |
| `ERR_ALREADY_IN_USE` | The rebase conflicts: `main` changed the same lines |
| `ERR_ALREADY_EXISTS` | Everything on the branch is on `main`; or GitHub's branch has commits that yours has not |
| `ERR_DOES_NOT_EXIST` | No such branch, commit, gate, or run |
| `ERR_INVALID_DATA` | A token, a key, or a private path in an added line; or a result that isn't the expected one |
| `ERR_FILE_CORRUPT` | A file came, and not with our signature or not the same bytes |
| `ERR_CANT_ACQUIRE_RESOURCE` | The binary cache gave none of the programs that were asked for |
| `ERR_FILE_CANT_WRITE`, `ERR_OUT_OF_MEMORY` | Not enough disk, or not enough memory |
| `ERR_FILE_NOT_FOUND` | The command wasn't started in a checkout |
| `ERR_INVALID_PARAMETER`, `ERR_METHOD_NOT_FOUND` | It can't read its words; or there's no such command |
| `ERR_QUERY_FAILED`, `ERR_PARSE_ERROR` | A host or a program answered, and not in a way that can be used |
| `ERR_BUG` | A state that should be impossible |

`desk/error.py` says for each member of the engine whether to try again, call a person, or stop. Only what advises to
try again is tried again.

A command that changes something begins with a preflight ("can this start?") and ends with a postflight ("did this
finish provably sound?"). A preflight that fails stops for a person and repairs nothing.
