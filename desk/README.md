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
| `fetch` | Brings GitHub's branches into the checkout's `origin/` refs, where git has no login of its own |
| `land` | Rebases a branch onto `main`, checks it, gates it, pushes it, and proves that `main` is what was gated |
| `issues`, `pulls` | The open issues; the open pull requests, and whether each merges |
| `release` | Publishes a folder of programs as a GitHub release, with checksums and licences |
| `documents` | Gates, scans and deploys the documents, and checks the live pages; `--rollback` goes back |
| `engine` | Builds the client's engine from the commits pinned in `desk/engine.nix`, ready for `release` |
| `live-desk` | Starts, stops or looks at a cluster, the authority and a bot |
| `skeleton` | The live desk and two participants in the client, with a verdict; it needs Windows with WSL |
| `long-haul` | Sites an ocean apart, simulated on one desk |
| `self-test` | Every command's offline checks, and with `--mutate` the faults planted for them |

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

## Publish a program

```bash
nix run .#desk -- release <folder> --repository V-Sekai-fire/<name> --commit <source commit> --name <what it is> --check
```

The folder holds the programs, `BUILD-INFO.txt` and `licences/`. Run it again without `--check` to publish. It prints
the lines that pin each file in `flake.nix`. What a release looks like is in
[storage](../layers/vsekaiCommons/design/storage.md#releases).

## Publish the documents

```bash
nix run .#desk -- documents --check       # gate, build and scan the commit that is checked out
nix run .#desk -- documents               # and deploy it, and compare every live file with the one built
nix run .#desk -- documents --live        # only compare
nix run .#desk -- documents --rollback    # put the image of the release before back
```

A deploy ships the web editor too, because the two are one deployment. Afterwards the new row is in
[the table of releases](../layers/vsekaiCommons/documentation/README.md) of the checkout: commit it and land it.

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
| `ERR_ALREADY_IN_USE` | The rebase conflicts: `main` changed the same lines; or a live desk already runs |
| `ERR_ALREADY_EXISTS` | Everything on the branch is on `main`; GitHub's branch has commits that yours has not; or the release exists |
| `ERR_DOES_NOT_EXIST` | No such branch, commit, gate, or run |
| `ERR_INVALID_DATA` | A token, a key, or a private path in what would be published; or a result, such as a live page, that isn't the expected one |
| `ERR_FILE_CORRUPT` | A file came, and not with our signature or not the same bytes; or a script has Windows line ends |
| `ERR_FILE_MISSING_DEPENDENCIES` | The folder to publish lacks a program, its build note, or its licences |
| `ERR_PARAMETER_RANGE_ERROR` | A file is larger than a release takes |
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

## Still by hand

| Procedure | Why it isn't a command |
| --- | --- |
| Install Nix; turn systemd on in WSL | It comes before the flake can run |
| Install a token program and its certificate | They belong to one desk and its secret store, and aren't in this repository |
| Issue a server certificate, or rebuild the store's revocation list | It needs the secret store's root, which a person approves |
| Push a work branch; open or edit a pull request | Its text is written by a person. `land` pushes what is finished; the push recipe is in `AGENTS.md` |
| Merge parts into a new engine, and fix the conflicts | Which parts go in is a decision. Push the merge, then change the pins in `desk/engine.nix` |
| Pin a new release in `flake.nix` | `release` prints the lines; which outputs move to it is a decision |
| Commit the row of a deployed release | `documents` writes it, and it lands like any other change |
| A session with a headset; the stand-in's XR Pilot | A person wears it. `client/desk/headset_session.ps1` and `client/desk/xr_pilot_resident.ps1` run on Windows |
| The client's own checks | `client/desk/client_checks.sh` needs an engine that you choose. `client/README.md` says how |
| Prove the long haul's simulated network | `client/desk/long_haul/long_haul_check.sh` takes minutes for each route, and changes the machine's network |
| The loop of edit and build | An interactive shell: `nix-dev.md` |
| The map host on real ports, for a person's browser | It needs a certificate from the secret store, and its layout still changes |
| Install FoundationDB as Windows services | It needs an elevated prompt on Windows: `packaging/windows/README.md` |
| The Docker image | One command of its own: `packaging/nix-docker/README.md` |
| The leader and the bench on fly.io | Parked. `packaging/fly/` has their scripts, and that of the bench names paths of one desk |
