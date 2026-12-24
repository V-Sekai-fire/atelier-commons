# World

This page covers the one shared world, how it starts, its overlays, and how a world moves from one node to
another. Read [CORE.md](CORE.md) first. How a person moves through it is in [moving](moving.md).

## The world

- There's one shared 3D world. Orientation is `SO3`. Positions are 64-bit integer micrometers, so precision is
  uniform across a frame of ±61 astronomical units. Everyone is in the world at the same time.
- The frame is integer, not floating-point. A hair strand resolves the same beside the origin and out past
  Neptune. A floating-point frame can't promise that, because it loses precision far from its center.
- There's no map file. The world is whatever was built and committed into it, so its terrain is the committed
  rows, byte-identical on every node. That's why two players who stand next to each other always agree on what
  is there.
- Nothing is localized. There are no shards, instances, or copies. Two players next to each other always see
  each other, wherever and whenever they joined. The gate checks this, so a split world fails the vis-check on
  its own.
- You can split the work. Inside the authority, divide the world however you like—Morton tiles, cores that own
  slices, or islands with their own lease—as long as players can't tell.
- An island is restorable from its rows at any committed tick. A world's working state lives in the
  FoundationDB Tuple layer, not in the interpreter, so the virtual machine is disposable. This is what
  "re-step is stateless" meant: a guest that's stepped again from the rows agrees with the one that was lost.
- Memory is a cache, and the rows are the truth. The authority may keep an island's state in memory only as a
  cache of what it has itself committed, plus the motion it hasn't committed yet. The cache is valid only
  while every commit reads the lease. A holder that loses the lease throws the cache away and reads the rows
  again; it never trusts that cache again. A decision that depends on rows another writer can change is read
  inside the transaction that commits its effect, never from the cache. See
  [The lease under a stall](tick.md#the-lease-under-a-stall).
- The tick is 32 a second, a period of 31.25 ms, and physics runs as two substeps of 1/64 second inside it.
  Every other rate is stated in ticks. By design the commit is off the tick's path. The programs of today were
  written for 64 ticks a second and wait on a commit in every tick, so an island in play measures 28 to 38 a
  second, unevenly, under load. Nothing runs at 20. See [The rate](tick.md#the-rate).

- There are two Morton codes. One is three-dimensional and written by hand, for placing islands. The other is
  two-dimensional and proved in Lean, for the reference game. Each stands for its own use, and neither is
  proved to agree with the other.
- There are two leases: a guest's guarded commit on a key, and the island lease. The island lease stands for
  islands.

## The start state

A zone's opening world is data, not code. It's `scene_place` rows, read at reset and applied as PLACE
operations in one input buffer. So a fresh world, or a migrated one, rebuilds its start state
deterministically. netphysd does this today (`fdbserver/netphys/NetphysScene.h`).

What a player builds is committed to this one world and stays. There's no instance, copy, or shard for one
player. A viewer pays only for what is near, so the world can be as large as it likes. See
[presence](presence.md).

A ready world to stand in exists as prior art. See
[scenes and stages](prior_art_world.md#scenes-and-stages-one-line-each).

## Overlays

The world is a stack of overlays, which earlier text called strata. The definition, the rules and the open
choices are on one page, [overlays](overlays.md). This section holds only what is particular to the world.

- A player is on exactly one overlay at a time and starts on the default overlay, which is everywhere. An
  overlay is whatever the product makes it: a plaza, a stage, or a workshop.
- There's no terrain grid. The world is the built, committed state, so you can go where something was built.
- To change overlay, use `LAYER`. It's valid when the target is exposed where the player is and the player
  holds it. Product content opens a locked overlay, and a core operation alone never does.
- Sight crosses overlays. The vis-check uses world-space distance, so a player sees a peer on any overlay
  within halo 0.
- Which overlay a player is on is committed state, so a re-stepped or migrated world places everyone
  identically.
- A refused change is the overlay's form of a wall. Locking an overlay shapes where players go. It can't hide
  the crowd from the authority.

## The migration path

A node holds a world, or an island of it, under an owner-key lease, and the durable state is in FoundationDB. A
fresh node takes the lease, reads the committed state, and resumes the tick bit-identically from the last
committed tick. No virtual-machine state crosses between them. This is the fence that netphysd's islands
migrate under. Motion after that tick is lost, within the
durability window, and clients are told the tick to discard motion after. See
[Restoring or moving an island](tick.md#restoring-or-moving-an-island).

The acceptance test has three parts. Node A commits through its budget and reports 64. Node B, a fresh
interpreter, resumes and reaches 128, which is twice the budget. The planted `NO_RESUME` control reaches 64 and
fails, which shows that the resume is what carries the result. See `migration` in [`core.json`](core.json).

The rows that a restored island reads can use the store that already has a gated tuple codec and catalog. See
[the store's tuple codec and catalog](innovations_authority.md#the-stores-tuple-codec-and-catalog).
