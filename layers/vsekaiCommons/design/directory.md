# Directory

This page covers the map as the directory of worlds. Read [identity](identity.md) first. The map host's own
design is in [`fdbserver/spatial_fabric/design/CORE.md`](../../../fdbserver/spatial_fabric/design/CORE.md).

> Decided. Built and gated in the simulator: zones as map objects, and the read that gives a zone's address. No
> authority announces itself yet, and no client asks, so nobody has joined a world this way. See
> [What is built](#what-is-built).

## What is decided

- The map host is on the path. A person finds a world through the map, not through a list kept elsewhere.
- A zone is a map object that names a zone of the authority. This is the link from the map to a zone, and it
  replaces a separate registry of zones.
- The client reads the map in this order: session, login, root, children, and then an object's resource
  reference. It joins the zone that the object names.
- A listing of an avatar, a world, or a prop is a map object whose resource reference is a
  [content address](content_format.md#the-content-address).
  See [content format](content_format.md).
- An overlay would be a map object too. This is proposed, not decided. See
  [overlays](overlays.md#the-directory-and-islands).

## What is built

- An object of class 71, 72, or 73 names a zone when its resource reference is `zone:<number>`: decimal, below
  2^32, with no leading zero. An administrator writes it with the map's own actions, so the map has no new one.
- `GET /api/v1/directory/<class>/<index>` on the map host answers
  `{"zone","address":{"url","certificate_hash"}}`. The map guest reads the object, and the rule
  `directory_open` in [`MapRules.lean`](../../../fdbserver/spatial_fabric/lean/MapRules.lean) says where the
  zone is open. No session is needed, as none is needed to read the map.
- An object that names no zone is refused with `no_zone`, and a zone that nobody holds with `zone_closed`.
- The process that holds a zone announces its address every 5 seconds, and an announcement lasts 20
  (`fdbserver/spatial_fabric/directory_zone.h`). The number of the zone's lease decides between two holders, so
  an earlier holder that comes back late is told that it lost the zone.

Not built:

- netphysd and the authority role don't run the announcer. Each is to start `run_zone_announcer` with its
  lease's number, its address, and its certificate's hash.
- The flat client and the headset client join an address that they are given. Neither asks the map.
- Listings of avatars, worlds, and props.
- The host serves the route only when its accounts are switched on.

## Gates

The gate `directory` runs the first two rows and more in the simulator, on two seeds, twice each. In it the client
is a scripted reader of the map, which is told the address and doesn't connect to it.


| Gate                                        | Planted control, which must fail          |
| ------------------------------------------- | ----------------------------------------- |
| The client joins the zone the map names     | A map object that names no zone is joined |
| A zone whose authority is lost is closed    | An announcement that never runs out       |
