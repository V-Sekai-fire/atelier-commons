# Social

This page covers what makes the world live for the people in it: seeing everyone nearby, names, talk that stays
local, roles, the live feed, and the density map. Read [presence](presence.md) first, for halo 0, then
[build and party](build_and_party.md). This is the product on top of the core, not a rule that the core imposes.

> Decided, not yet built. On `main` a participant is the cubes it holds, and nothing on this page exists. Being
> built: other people as walking bodies, and their places sent however far they are. No number is reserved for
> a name, for chat, for an emote, or for the feed.

## Seeing everyone nearby

- Each player is an `avatar`, with `tracked_part` entities for the head, the hands, and the hips. So other
  people see where you look, where you point, and where you stand, with what you're building. See
  [avatars and props](avatars_and_props.md) and [entity packet](entity_packet.md). The hips are in the contract, and
  the client doesn't send them.
- Everybody is shown. Distance lowers the detail and how often a person is sent, and never takes them away. Full
  detail starts within 50 meters and is kept to 52; the next step is at 200 meters, kept to 208. See
  [What every player sees](presence.md#what-every-player-sees).
- People are sent as intents. The authority says where a person is after a tick and at which velocity they walk, and
  it and every client step them from there with [the same whole-number arithmetic](moving.md#the-step). It says it
  again when the intent changes, and once a second in any case.
- The authority says when a person has left. Silence alone removes them only after about 3 seconds, so nobody
  vanishes because a few datagrams were lost, or because they stood still.
- The goal is a crowd of about 2,000 people in a place, 500 of them on one screen. Nothing has reached it yet. A
  crowd that is too large for the budget lowers detail and rate, and leaves nobody out.
- Presence adds no role. The authority relays each player's tracked parts to the others without a commit for each
  tick. Only an avatar's resting place is committed, at the rate of a silent island.
- A bot is a player. It sends tracked parts and reads its peers under the same vis-check, so bots carry the
  presence gate before any headset does. See [bots and players](bots_and_players.md) and [gate](gate.md).
- A guide or a performer that runs from a script is a participant too, and nothing on the wire says so.

## Nameplates

A nameplate sends a name once, when a player comes into view. The name shown is the creator name, with the
circle, never an account or a sign-in. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name). That the
nameplate shows these two names is a reading of that decision, to be confirmed.

No message carries a name yet. Until one does, the client being built shows "Guest" and a number that it makes itself.
A nameplate fades out with distance, and the person under it doesn't.

## Talk that stays local

Spatial voice, local chat, and emotes fall off with distance in the world, so a conversation stays with the
people near you. The radius is that of full detail, halo 0: a person farther away is seen and not heard. Voice has its own page, [voice](voice.md).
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
