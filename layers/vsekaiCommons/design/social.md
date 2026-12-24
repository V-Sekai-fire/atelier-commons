# Social

This page covers what makes the world live for the people in it: seeing everyone nearby, names, talk that stays
local, roles, the live feed, and the density map. Read [presence](presence.md) first, for halo 0, then
[build and party](build_and_party.md). This is the product on top of the core, not a rule that the core imposes.

> Decided, not yet built. Today a participant is the cubes it holds. Nothing on this page exists in an
> authority or in the client, and no command number is reserved for any of it.

## Seeing everyone nearby

- Each player is an `avatar`, with `tracked_part` entities for the head, the hands, and the hips. So other
  people see where you look, where you point, and where you stand, with what you're building. See
  [avatars and props](avatars_and_props.md) and [entity packet](entity_packet.md).
- Presence adds no role. The authority relays each player's tracked parts to the players in halo 0 on its tick,
  without a commit for each tick. Only an avatar's resting place is committed, at the rate of a silent island.
- A bot is a player. It sends tracked parts and reads its peers under the same vis-check, so bots carry the
  presence gate before any headset does. See [bots and players](bots_and_players.md) and [gate](gate.md).
- A guide or a performer that runs from a script is a participant too, and nothing on the wire says so.

## Nameplates

A nameplate sends a name once, when a player comes into view. The name shown is the creator name, with the
circle, never an account or a sign-in. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name). That the
nameplate shows these two names is a reading of that decision, to be confirmed.

## Talk that stays local

Spatial voice, local chat, and emotes fall off with distance in the world, so a conversation stays with the
people near you. The radius is the one the vis-check draws: halo 0. Voice has its own page, [voice](voice.md).
Local chat and emotes are on no other page.

## Roles and overlays

A role can open an overlay, such as a stage or a back room, through the product's own content and never through
a core operation. The earlier text called an overlay a stratum. The roles come from an earlier reference
design of social roles and points of interest. The rules are on [overlays](overlays.md). Going to a friend closes distance across a large world in one
jump. See [moving](moving.md#going-to-a-friend).

## The live feed

One feed for the whole world carries builds committed, spaces opened, and party alerts. So creation is a social
event, and the crowd knows where the party is. It's a broadcast of the product over the content face, not core
state.

## The density map

The authority sends the party's position with a coarse map of where players are, so the client can show where
the crowds are. Drawn as dots, it's the picture of the whole world at once. The feed and the density map also
show where the [Likes](build_and_party.md#the-like) are landing.
