# World

This page covers the one shared world, its strata and layers, and how a world moves from one node to another.
Read [CORE.md](CORE.md) first.

## The world

- There's one shared 3D world. Orientation is `SO3`. Positions are 64-bit integer micrometers, so precision is
  uniform across a frame of ±61 astronomical units. Everyone is in the world at the same time.
- Nothing is localized. There are no shards, instances, or copies. Two players next to each other always see
  each other, wherever and whenever they joined. The gate checks this.
- You can split the work. Inside the authority, divide the world however you like—Morton tiles, cores that own
  slices, or islands with their own lease—as long as players can't tell.
- Re-step is stateless. A world's working state lives in the FoundationDB Tuple layer, not in the interpreter.
  Each tick reads its state, advances, writes it back, and commits, so the virtual machine between ticks is
  disposable.
- The target is 64 ticks a second, a budget of 15.6 ms. The FoundationDB commit dominates that budget. The
  reference rate is 20 ticks a second, and a physics island measures 30 to 40. See [The tick](tick.md#the-tick).

## Strata and layers

A player is on exactly one stratum at a time and starts on a default one. A stratum is whatever the product
makes it: a plaza, a stage, or a workshop.

- There's no terrain grid. The world is the built, committed state, so you can go where something was built.
- To switch strata, use `LAYER`. The switch is valid when the target stratum is exposed where the player is and
  the player holds it. Asking for the stratum you're on does nothing.
- Product content opens a locked stratum. A core operation alone never does.
- Visibility crosses strata. The vis-check uses world-space distance, so a player sees a peer on an under-layer
  within halo 0.
- Membership is committed state, so a re-stepped or migrated world places everyone identically.

## The migration path

A node holds a world, or an island of it, under an owner-key lease, and the durable state is in FoundationDB. A
fresh node takes the lease, reads the committed state, and resumes the tick bit-identically. No virtual-machine
state crosses between them.

The acceptance test has three parts. Node A commits through its budget and reports 64. Node B, a fresh
interpreter, resumes and reaches 128, which is twice the budget. The planted `NO_RESUME` control reaches 64 and
fails. See `migration` in [`core.json`](core.json).
