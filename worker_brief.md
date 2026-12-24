# Common brief for every worker (read fully before starting)

You are one of several workers on `V-Sekai-fire/atelier-commons` (a V-Sekai fork of FoundationDB 8.0).
Today is 24 December 2026. Funding ends on 25 December. The operator has approved a plan and asked that the
work run WITHOUT their interaction: never stop to ask; take the stated default, record what you chose, go on.

## Read first
1. The approved plan: `C:\Users\ernest.lee\.claude\plans\i-want-to-write-abundant-unicorn-of-ff9076b4-bd47-4bf9-b2d5-ef9054a893dc.md`
   (long; read "Context", "Running without you", "Every step is functional", "Three methods together",
   "Bots and players use one interface", "Dependency order", and the parts that concern your task).
2. `AGENTS.md` at the repository root (fork conventions).

## Rules that bind every worker
- **Every step is functional (Gall's law).** Deliver the smallest addition that leaves a working system; never
  a half-converted part. Thin and whole before wide. If a slice cannot work, cut it smaller.
- **Frontier learning.** State what success means, as something a script can check, BEFORE you build; include
  at least one planted control that must fail; keep a change only if it makes that check pass without
  breaking an earlier one. Report what you chose on your own.
- **Flow actors only** for anything on the server side: C++20 coroutines on the one run loop, state machines
  with mailboxes in the manner of `fdbserver/spatial_fabric/state_machine.h` (branch
  `spatial-fabric-version-003`), no threads, thread pools, mutexes, private event loops, blocking calls or
  wall-clock reads; deterministic iteration order.
- **Bots and players are indistinguishable**: one wire, one sign-in, no bot-only message, field, route or
  branch.
- **No FNV hashing** anywhere you add or touch; use BLAKE3 (formats that fix another digest by their own
  specification keep it; say so).
- **Snake case** for every name you introduce; no abbreviations; no `auto` in C++; tabs, 120 columns;
  `clang-format-19` for C++.
- **Documentation**: no person's name and no internal infrastructure name (hosts, machine names, tailnet or
  internal domains, secret-store paths, private repository names used as infrastructure) in anything under
  `layers/vsekaiCommons/design/`. Attribution of quoted or reused material is passed through unaltered from
  its source (copyright line and licence), never retyped.
- **Licences**: bring nothing into the tree without its licence; say what licence each reused piece has.
- **Secrets**: never print a token, key or secret; never commit one. To READ private repositories of the
  organisation use, in WSL, `bao-mint-github --owner V-Sekai-fire --token-only` (GET requests only; hold it
  in a shell variable; never echo it). Do not push with it. Send no personal or project details to outside
  services. Do not run the AsyncAPI command-line tool (it uploads usage data).
- **Do not push, do not deploy, do not open or edit pull requests or issues.** Commit on your own branch in
  your own worktree and report; the coordinator pushes.
- **Commits**: author AND committer `K. S. Ernest (iFire) Lee <fire@users.noreply.github.com>`, set with the
  `GIT_AUTHOR_NAME/EMAIL` and `GIT_COMMITTER_NAME/EMAIL` environment variables (the configured address is
  private and must not appear). Sentence-case imperative subject; no `feat:`-style or component prefixes; no
  AI attribution lines; plain `git`. Documentation commits separate from code commits.
- **This machine is overloaded** (8 cores, load near 18). Use at most 4 build jobs; prefer reading, modelling
  and tests on existing builds; never start a second copy of a long build.
- **Isolation**: use your own worktree and, for Linux builds, your OWN clone under WSL home. NEVER touch
  `~/atelier-omb` in WSL while `systemctl --user is-active atelier-gates.service` says `active` (the gate
  runner builds from that clone's working tree). Never run `nix run .#gates`. Never stop a process you did not
  start (a live cluster and listeners run under `~/omb-live`). Never put a `pkill -f` pattern on a command
  line; run long jobs as `systemd-run --user` units in WSL.
- **Windows checkout hazards**: the worktree is on Windows with CRLF risk; build Linux things from an LF clone
  in WSL; committed blobs must be LF.
- **If blocked for more than a few minutes** (a build, a credential, a missing device), write down exactly
  what blocks, deliver what works, and stop so the coordinator can hand you or another worker the next task.

## Report format (your final message)
- What a participant can now do that they could not before (or, for a study, the answer), in one paragraph.
- Branch, commits, files; what you ran with its final lines; what you did NOT run.
- The success check and its planted control, and their results.
- Defaults you took; anything that would have needed the operator; licences of what you reused.
- The next smallest functional step you would take.
