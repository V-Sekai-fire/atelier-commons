# Voice

This page covers speech between participants and spatial audio. Read [presence](presence.md) first, for halo 0,
and then [wire transport](transport.md).

> Decided, not yet built.

## What is decided

- A voice frame is an Opus frame, sent as an unreliable datagram. Voice is never sent in order on a stream.
- Voice isn't on the tick. A frame is 20 ms of sound, so a speaker sends 50 frames a second, and each frame is
  forwarded as it arrives. Only a source's position is read on the tick.
- A frame relayed through an island's authority travels the speaker's path to it and then the listener's.
  Across an ocean that passes ITU-T G.114's limit of 400 ms and misses its 150 ms. See
  [Hearing](distance.md#hearing).
- Both parts are actors on recruited roles. Neither is a feature of the client alone, and neither is a service
  beside the cluster.
- The server owns each source's position and the traced reverb. The client does the last step, from that
  description to two ears, because that step must follow the head within a frame.

- A design for running guest kernels on a processor or a graphics card, as a recruited role, already exists.
  It's a design: only the printer that its graphics path depends on is built. Traced reverb and speech can use
  it. See [the accelerator design](innovations_physics_and_scale.md#the-accelerator-design).
- A relay that forwards without reading a frame, and models of a router and an observer, exist as prior art.
  See [relays and transports](prior_art_servers.md#relays-and-transports).

## The speech actor

The speech actor takes each session's voice frames, decides who hears whom from halo 0, and forwards the
frames. It's a state machine with a mailbox, on the role that owns the datagram sessions.

- It keeps no audio. Membership and mutes are committed rows, so an actor that restarts comes back identical.
- The codec and the voice logic run as a guest that the actor hosts. The prior art is
  `V-Sekai-fire/interactor-voice-guest` (MIT license): Opus encoding and decoding as a RISC-V guest.

## The spatial audio actor

The spatial audio actor owns what must be the same for everyone. For each zone, it holds the traced reverb of
the built geometry, and each source's position on the tick. It publishes them to listeners as an ambisonic
description. It runs beside the island authority that holds the zone's lease.

- The reverb is traced again when a build commits.
- A long trace is cut into steps that yield. There's no thread pool.

## The engine

The client's engine build carries the `dev/speech` branch of `V-Sekai-fire/godot-4-8-stable`, and the client
doesn't use it yet. The `dev/spatial-audio` branch is in no build. A build that adds it replaces the present one
when it passes the same play-through.

## Order

1. Voice forwarded within halo 0, before voice placed in space.
2. The direct path, placed at the speaker's head and head-tracked, before traced reverb.

On the WebSocket fallback of [front door](front_door.md), voice arrives late and in order. The client says
plainly when it's on the fallback.

## Gates

| Gate                                                                         | Planted control, which must fail      |
| ---------------------------------------------------------------------------- | ------------------------------------- |
| A speaker's frames reach exactly the listeners the oracle names              | With interest off, a far listener hears |
| A killed role is recruited again, and voice resumes                          | With recruitment off, it doesn't      |
| The reverb description is a function of the committed geometry and the seed  | A build that the tracer ignores       |
