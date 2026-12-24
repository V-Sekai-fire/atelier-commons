# Notes on the design

This page covers notes that explain a choice and bind nothing. Read [verbs](verbs.md) and
[geometry codes](geometry_codes.md) first.

## Design notes

- One factored primitive covers geometry, motion, and behavior. The basis picks the use case. Point clouds and
  Gaussian splats are bases, not new primitives.
- Looped keyframes are casync in time. A quiet entity commits nothing per tick, because viewers extrapolate
  from its last keyframe. A loop ships only if its extrapolation satisfies the vis-check bit-exactly.
- One content primitive composes everything. Assets, the engine image, geometry, and motion are all the same
  content-addressed artifact, not separate stacks. It's kept in two classes of format, one to rebuild from and
  one to deliver. See [content format](content_format.md).
- Combat isn't a subsystem. It composes from the physics guest and the six verbs, like everything else, and
  it's an optional later mode.
- Composition comes before subsystems. No feature adds a subsystem, and nothing is left open to extend. You can
  build any game, as long as it's made from this set.
- The accelerator design is beside its code, in
  [`guests/microcKernel/ACCELERATOR.md`](../../../guests/microcKernel/ACCELERATOR.md). It cuts a guest run at
  its ECALLs into jobs, sends latency-bound work to the CPU and throughput-bound work to the GPU, and produces
  the same bytes either way.

## Scope

- The near-term goal is one running slice that can be watched as it's played. The rest is many changes.
- Any capacity number is a desk measurement and a modelled projection, not a run in a cloud.
- Presence in VR is first. Bots carry its gate, and a person in a headset is the final check, because a
  play-through driver wears no headset.
- Guests are purpose-built now, and the whole engine comes later. The guests of the near term are `rv64imac`
  ELFs on the ECALL ABI, with no Linux userland. Running the whole engine binary as a guest, with its program
  arguments and its file system in the Tuple layer too, is a later generalization and isn't in scope. It would
  wrap the engine as a file system for `riscv64` over a read-only file system of content-addressed blocks in
  FoundationDB, behind a deterministic subset of Linux system calls.
- Building, being seen by everyone, and saving and sharing need only the tick kernel, SCULPT, the vis-check, and
  the content primitive.
- Scale is two concerns, kept apart. The figure of 22,000 bots over UDP, and the pass marks at 20 ticks a
  second, belong to a separate entry in a challenge for massively multiplayer servers. Its reference game is
  under `layers/vsekaiCommons/game/`, with its own data file. The Commons owns the model of entity capacity
  for one shared world, measured for one core on a desk. See [No rate is 20](tick.md#no-rate-is-20) and
  [Capacity and passing](tick.md#capacity-and-passing).
- One new subsystem only: accounts and identity. The earlier text kept it minimal, for the client's sign-in and
  nothing else. It has since grown into the account service in the map host, with the inventory and the
  directory on it. See [identity](identity.md).

- The organisation keeps a design record with serial numbers. It's prior art for these pages and isn't in this
  tree. See [content and storage](prior_art_servers.md#content-and-storage).
- Some ideas of the earlier product document were not brought back by the restoration, and nothing records a
  decision against them. See
  [the list](innovations_removed.md#ideas-of-the-earlier-documents-that-no-page-carries).

## The machine

| Part         | What it is                                                                                              |
| ------------ | ------------------------------------------------------------------------------------------------------- |
| Fork         | FoundationDB 8.0, with Flow as plain C++20 coroutines. The authority is netphysd                        |
| Guests       | Game-logic guests are Lean4 MicroC, proved in Lean and emitted as C. The physics guest is AVBD          |
| Artifacts    | Every guest ELF the system runs is a pinned release of its source repository, checked against its hash  |
| Build        | The client library builds from the nix flake. `fdbserver` builds with cmake and ninja in the nix shell  |
| Content edge | Content artifacts served over HTTP/3. A content edge and a run on a cheap server are backlog            |

The authoritative guest machine is `rv64imac`. The engine is fetched at a pinned commit and isn't carried in
the tree.

## The layers rule

Every directory under `layers/` is a FoundationDB layer: it puts its state in the database. A directory whose
files never touch the client library is a library that happens to sit in `layers/`, and then the word stops
meaning one thing. `gates/scripts/check_layers_are_fdb.py` enforces the rule, with a planted control that
shows the gate can fail. That's why the game's own code, the Morton key space, and these pages are inside one
Commons layer, `layers/vsekaiCommons`.

## Gall's law

A complex system that works is invariably found to have evolved from a simple system that worked. So each task
adds one small thing to a system that already runs from end to end. See the methods under
[Countermeasures and plan](CORE.md#countermeasures-and-plan).
