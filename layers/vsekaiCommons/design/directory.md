# Directory

This page covers the map as the directory of worlds. Read [identity](identity.md) first. The map host's own
design is in [`fdbserver/spatial_fabric/design/CORE.md`](../../../fdbserver/spatial_fabric/design/CORE.md).

> Decided, not yet built.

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

## Gates

| Gate                                        | Planted control, which must fail          |
| ------------------------------------------- | ----------------------------------------- |
| The client joins the zone the map names     | A map object that names no zone is joined |
