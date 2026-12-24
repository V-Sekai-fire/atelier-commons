# Outside

This page covers how a script reaches outside the world. Read [logic](logic.md) first, and then
[guest calls](guest_calls.md).

> Decided, not yet built. An outbound HTTPS post under a grant exists today
> (`fdbserver/netphys/NetphysMetricsPost.h`).

## What is decided

- A script reaches outside through rows. It writes an outbox row, and it reads an inbox row.
- One host actor drains the rows, under a grant, through one granted port. Without the grant, nothing leaves.
- There's no new guest call. A guest stays deterministic, because it sees only committed rows.
- In the 3D editor, "send to an outside port" is one node of the first palette.
- This has no other owner. It's a task of [the plan](CORE.md#the-plan), as are files in and out and body and
  devices. Scene export is other work; see [interop](interop.md).

## Gates

| Gate                                                  | Planted control, which must fail      |
| ----------------------------------------------------- | ------------------------------------- |
| An outbox row leaves through the granted port, once   | Without the grant, something leaves   |
