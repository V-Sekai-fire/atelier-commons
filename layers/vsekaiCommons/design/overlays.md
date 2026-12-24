# Overlays

> Proposed, not yet decided. This page makes one concept of two that were defined apart: the strata of the
> world, and the overlay of the map host. Its open choices are listed at the end, and nothing here changes a
> key, a verb's number or a wire field.

This page covers the overlay: whose state a thing is, who answers for it, and what is beneath it. Read
[world](world.md) first. The map host's side is in
its own design, `fdbserver/spatial_fabric/design/CORE.md`, under "The overlay".

## What it's for

A plaza, a stage and a workshop are in one world, and each has its own builds, its own members and its own
rules. A map of ours can also be laid over a map that somebody else runs. These are one arrangement: something
laid over what was already there, without copying it and without hiding it. With one concept there's one rule
to build, one question to put to the rules, and one gate to pass.

## The definition

An overlay is a named set of committed rows laid over exactly one other layer, its base. It has one rule:

> What the overlay holds, it answers. Everything else is its base's.

- To hold a thing is to have its row. An overlay holds what was made on it: builds, placements, files, its own
  rules, and the rows that say who is on it.
- The base is whatever is directly beneath. It's another overlay in the same cluster, or a service at another
  origin.
- The stack of an overlay is the overlay, its base, that base's base, and so on down to a layer that has no
  base.
- The bottom layer of the world is the default overlay. It's everywhere, everyone holds it, and a participant
  starts on it.
- A participant is on exactly one overlay at a time.

A stratum is an overlay of the world. An overlay over another map service is the same thing, with its base at
another origin.

## The words

| Word            | Meaning                                                                               |
| --------------- | ------------------------------------------------------------------------------------- |
| overlay         | A named set of committed rows laid over one base                                      |
| base            | The layer directly beneath an overlay                                                 |
| upstream origin | A base that is a service at another origin. The map host's word, kept for that case   |
| stack           | An overlay and everything beneath it                                                  |
| default overlay | The bottom layer of the world                                                         |
| hold            | To have a thing's row                                                                 |
| pass down       | To hand a request to the base unchanged, and hand its answer back unchanged           |
| on              | Where a participant's writes land and whose rules take them. One overlay at a time    |
| enter           | To change the overlay a participant is on. In the world it's the verb `LAYER`         |
| locked          | Not held by a participant until product content opens it                              |

"Stratum" and "strata" are the old words for an overlay of the world. They stay only in the names of
[`core.json`](core.json) that code reads, until those are renamed. "Layer" alone means any level of a stack.
The FoundationDB Tuple layer, the product layer, and the libraries under `layers/` are other senses of the
word and have nothing to do with this page.

## The rules

- Hold, or pass down. A request names the thing it acts on. If the overlay holds that thing, the overlay
  answers by its own rules. If it doesn't, the request goes to the base unchanged, writes included, and the
  answer comes back unchanged. The overlay is always asked first.
- A thing belongs to the overlay it was made on. A build made while a participant is on an overlay is that
  overlay's, and the authority doesn't let it land in another. An overlay never copies a thing of its base in
  order to change it.
- An action on a thing held lower is decided by the layer that holds it, under that layer's rules, and that
  layer may refuse.
- Each participant is itself at every layer. A request passed down is made as that participant, in a session
  of their own at the base, never as the overlay acting for everyone. A bot and a player are treated alike.
- Identifiers never clash. An overlay numbers what it makes so that no number is also the base's. See
  [Identifiers](#identifiers).
- Being on an overlay never decides what a participant sees. Sight is by distance in world space, and it
  crosses overlays: a participant sees a peer within halo 0 whichever overlay that peer is on. See
  [presence](presence.md#what-every-player-sees). This is the rule that nothing is localized, and it's why an
  overlay isn't an instance.
- Sight reaches as far as the answering service does. An authority that holds a whole stack shows all of it. A
  base at another origin knows nothing of what is laid over it, so a participant who asks that base directly
  sees the base alone.
- Entering is one act with one question. The target must be exposed where the participant is, and the
  participant must hold it. The rules answer both parts, and they are rows. Entering the overlay you're on
  does nothing. A refusal is an answer.
- A locked overlay is opened by product content: a role earned, or a place granted. A core operation alone
  never opens one. A lock shapes where people go. It hides nobody from the authority.
- Membership is committed state. Which overlay a participant is on is a row, read in key order, so a world
  that is stepped again or moved places everyone as they were. Entering is an action: it's acknowledged after
  its commit. See [verbs](verbs.md#motion-or-action).
- An overlay keeps working when its base can't be reached. What it holds is answered as before. A request
  that would be passed down fails and says so. The overlay never answers for its base from an old copy.

Entering is asked of the one rules question that every action uses. What is built of it is in
[Who may do it](verbs.md#who-may-do-it).

## Identifiers

| Where                 | How a clash is prevented                                                    | State    |
| --------------------- | --------------------------------------------------------------------------- | -------- |
| The map host          | Its own indexes start at 2^40, above anything the base has given out        | Built    |
| Two maps in a cluster | Each has its own key prefix                                                 | Built    |
| The world             | The overlay is a part of the key of each row, beside the zone               | Proposed |
| A stack of three      | Level _n_ of a stack starts its indexes at _n_ × 2^40                       | Proposed |

The map host needs a range because the stock wire has one flat index for each class, and a client must be
able to read it exactly. The world's wire names a thing by a zone and a number, each of 32 bits, and has no
field for an overlay today. See [Open choices](#open-choices).

## The directory and islands

- An overlay is a map object, so the [directory](directory.md) lists overlays as it lists worlds. A zone object
  under it names a zone of the authority where the overlay runs.
- An island is where state is stepped. An overlay is whose state it is. The two aren't merged: an island
  steps things of several overlays under one lease, and the things of one overlay are stepped on as many
  islands as its crowd needs. Moving an island moves no overlay, and entering an overlay moves no island.
- The party is in the default overlay. Everyone holds the default overlay and it's exposed everywhere, and
  this is what "reachable" means. A smaller party for one overlay is in that overlay. See
  [party](party.md#the-party-as-an-event).
- Another party's map can be the base and ours the overlay. The reverse needs nothing from us: their overlay
  reaches our map as any client does.

## What the stock map model has

The stock model is described in the map host's notes under `fdbserver/spatial_fabric/design/stock/`.

| Notion in the stock model | What it is                                                                                 |
| ------------------------- | ------------------------------------------------------------------------------------------ |
| Containment               | One tree in one service: a root, then celestial, terrestrial and physical objects          |
| Attachment point          | An object of subtype 255 that stands for another fabric, named by its resource reference   |
| A fabric's map service    | A fabric file names a map service by address, and one object in it as its root             |

None of these is an overlay. Containment and the attachment point put one thing inside another: the other
fabric is mounted at a node, as a child. A fabric file points at a service. Nothing in the stock model lays one
map over another and lets what the upper doesn't hold fall through to the lower. That rule is the map host's
own. An attachment point and an overlay can be used together.

## The two it was made from

Each cell names its source. "Not stated" means that no source says. Paths under `fdbserver/spatial_fabric/`
are given without that prefix, and their line numbers are those of the map host's branch at commit `a5c81b1`.
Line numbers of this contract's pages and of `NetphysVisCheck.h` are those of commit `9b5da38`, before this
page. `PRD` and `CORE` at commit `7487182` are the earlier, fuller text of this contract.

| Axis | Strata, in the contract | Overlay, in the map host |
| --- | --- | --- |
| What a layer holds | The participants on it (`world.md` 30, 39). A build lands on its owner's stratum (`PRD` 91-92 at `7487182`). Nothing else is stated | Object rows and files (`design/PROTOCOL.md` 506-507) |
| What is beneath it | An "under-layer" is named and never defined (`presence.md` 22). The open default is one stratum everywhere (`CORE` 79-80 at `7487182`) | One upstream origin, another map service (`upstream_origin.h` 21; `map_dispatch.h` 221) |
| Who answers a read | Not stated. There's one authority | The map, when it holds the row or the file. Otherwise the upstream (`map_dispatch.h` 610; `design/CORE.md` 319-321) |
| Who takes a write | The authority. A build is clamped to its owner's stratum (`PRD` 91-92) | The same test as a read. An open under an upstream parent is the upstream's write (`design/CORE.md` 320-321) |
| How identifiers don't clash | Not stated. The vis-check carries a 32-bit `layer` (`NetphysVisCheck.h` 35) | The map's own indexes start at 2^40 (`design/CORE.md` 322; `suites/overlay_suite.h` 44; `design/PROTOCOL.md` 513-514) |
| How a participant comes to be on it | By `LAYER`, when the target is exposed where the player is and the player holds it. A default on joining (`world.md` 30, 34-35) | By connecting to the upper map. A login is tried there and also sent to the upstream (`design/PROTOCOL.md` 508) |
| On several at once | No. Exactly one (`world.md` 30; `core.json` `layers_per_player` 1) | Not stated for maps. Each client has one session at the upstream (`design/CORE.md` 323) |
| Seeing several at once | Yes. A peer on any stratum is seen within halo 0 (`world.md` 37-38; `NetphysVisCheck.h` 30) | The upper map's client sees both maps. A client of the lower map sees the lower alone (`suites/overlay_suite.h` 173-229) |
| What visibility does across it | Nothing. Distance is in world space and the layer never gates it (`core.json` `aoi_crosses_layers`; `NetphysVisCheck.h` 30-31) | Upstream pushes are relayed beside the map's own events, in order (`design/CORE.md` 323-324; `map_dispatch.h` 833-834) |
| When the lower layer is unavailable | Not stated | A forwarded action fails, a forwarded file is a 502, and what the map holds keeps working (`design/CORE.md` 325-326; `design/PROTOCOL.md` 517-520) |
| Who may create one | The product (`world.md` 30-31). No operation is stated | Whoever runs the map host, by setting an upstream. It's off otherwise (`design/CORE.md` 328-329) |
| Who may enter | A player who holds it. Product content opens a locked one, and a role can (`world.md` 36; `PRD` 165-166) | Anyone who connects. A write needs the rules' leave (`design/CORE.md` 127) |
| How deep the stack goes | Not stated | One upstream for each map. A chain isn't refused and isn't gated: the gate has two maps (`map_dispatch.h` 221; `suites/overlay_suite.h` 21-22) |
| Where it's stored | "Durable tuple state" (`CORE` 91-92 at `7487182`). No row exists | Rows under the map's prefix: `("msf", "object", …)`, `("msf", "file", …)`, `("msf", "index_base")` (`design/PROTOCOL.md` 506-514) |

## What this changes

- A stratum gains content. Before, only who is on it was stated. Now it holds its builds, placements, files
  and rules as well.
- "Under-layer" gains a meaning: the base, or a layer lower in the stack. Before, no order among strata was
  stated.
- The rule for sight is said for every layer, not only for a lower one. The vis-check already works this way.
- The map host's overlay gains the idea of being on it, and a rule for entering. Before, whoever connected was
  on it.
- The map host's rule is said for any base, not only for one at another origin.
- No key, verb number or wire field changes. See [Names that would change](#names-that-would-change).

## What exists

| Part                                                    | State                                                                |
| ------------------------------------------------------- | -------------------------------------------------------------------- |
| A map laid over an upstream origin                      | Built, with the gate `reverse_proxy_overlay`. Its plan step is in progress |
| The vis-check's rule that sight crosses layers          | Built and gated. The layer is a number in the oracle and in the gate's roster, and it gates nothing |
| `LAYER` in the authority                                | Not built. No request carries it                                     |
| Membership rows                                         | Not built. No key holds one                                          |
| A field for an overlay in the wire                      | None. A request is an action, a zone, a number and a player          |
| Locked overlays, and roles that open them               | Not built                                                            |
| An overlay over a base in the same cluster, by the rule | Built for two maps under two prefixes, in the gate only              |
| An overlay over a third party's stock service           | Not run. The gate uses two of our own maps                           |

## Gates

The first two exist. The rest are proposed.

| Gate                                                                                 | Planted control, which must fail                                   |
| ------------------------------------------------------------------------------------ | ------------------------------------------------------------------ |
| `reverse_proxy_overlay`: the upper map answers what it holds and forwards the rest   | No upstream; upstream asked first; no relay; everything forwarded; indexes from 1 |
| The vis-check: a peer on another layer is seen within halo 0                          | Distance taken for each layer apart                                |
| Entering commits, and a restored world places the participant on the same overlay    | Membership kept in memory only                                     |
| A locked overlay refuses, and opens after product content grants it                  | The rules aren't asked                                             |
| A build made on an overlay is in its rows and not in its base's                      | The build is written to the base                                   |
| An action on a thing of the base changes the base's rows alone                       | The overlay answers it from a copy                                 |
| A stack of three: each layer answers what it holds                                   | The top layer numbers from the middle layer's start                |
| With the base away, what the overlay holds is served and the rest fails as said      | An old answer of the base is served as new                         |
| The authority and the map host give one answer to one table of cases                 | One of the two asks the base first                                 |

## Names that would change

None of these is changed by this page. Each is a rename to approve.

| Name today                                               | Proposed                         |
| -------------------------------------------------------- | -------------------------------- |
| `strata` in `core.json`                                  | `overlays`                       |
| `strata.layers_per_player`                               | `overlays.overlays_per_participant` |
| `strata.aoi_crosses_layers`                              | `overlays.sight_crosses_overlays` |
| `event.stratum`, value "reachable default"               | `event.overlay`, value "default" |
| The verb `LAYER`                                         | Kept. It changes the layer of the stack you're on |
| `layer` in the vis-check, its gate and the roster column | `overlay`                        |
| `p_crossLayers`, `p_viewerLayer` in the vis-check        | `cross_overlays`, `viewer_overlay` |
| `upstream`, `UpstreamOrigin`, `index_base` in the map host | Kept. An upstream origin is one kind of base |
| A wire field                                             | None exists to rename            |

## Open choices

Each can be answered in a word.

1. Does "overlay" replace "stratum" everywhere, with "stratum" left only in key names until they're renamed?
   Proposed: yes.
2. Is the verb still called `LAYER`? Proposed: yes.
3. Does a participant see builds of an overlay they aren't on, as they see its people? Proposed: yes, because
   nothing is localized.
4. May an overlay hold a row that hides a thing of its base with the same name? Proposed: for a file, yes, as
   the map host does today. For an object, no.
5. May an overlay have more than one base? Proposed: no.
6. Is the depth of a stack bounded by a number in `core.json`? Proposed: yes. The number isn't chosen.
7. In the world, is the overlay a part of the row's key, with the wire unchanged until players are on the tick?
   Proposed: yes.
8. May a participant create an overlay, or only the product and whoever runs the map host? Proposed: only the product
   and whoever runs the map host, for now.
9. Is entering asked of the same rules engine in the authority and in the map host? Proposed: yes.
10. Is an overlay listed in the map as an object of its own, with its zones under it? Proposed: yes. Its class
    and type aren't chosen.
11. When a base at another origin is away, may the overlay show the last thing it saw there, marked as old?
    Proposed: no.
