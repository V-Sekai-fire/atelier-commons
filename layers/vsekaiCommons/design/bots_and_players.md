# Bots and players

This page covers the one interface that bots and players share. Read [wire transport](transport.md) first.

> Decided, not yet built. Today's bot is a load client with a roster shortcut
> (`fdbserver/netphys/tools/netphys_loadclient.cpp`). The first session uses it.

There's one way into the world, and a bot uses exactly what a person's client uses. Nothing on the authority,
the wire, or the front door knows which it's talking to, or can find out.

## One wire

A bot opens the same session, and sends the same datagrams and streams, the same classes, commands, and verbs,
at the same rates and limits. It receives the same feed for its halo. There's no bot channel, no bot message,
no bot flag, no class of its own, no field that only one kind fills in, and no shortcut that writes rows from inside.

## One way of being someone

A bot signs in through the same routes as a person, and gets the same kind of session and account. See
[identity](identity.md). It holds an [inventory](inventory.md), owns what it builds, and is bound by the same
rules. If staff need to know which accounts are automated, that's a fact about the account in the staff
portal. The world and other clients are never told, and it never changes what the authority does.

## One body

A bot has a head and hands on the tick, an avatar, and a voice stream if it speaks. It's seen, heard, and
built beside exactly as a person is. The stand-in that drives the headset path, the scripted second client,
and the load bots are the same thing at different sizes: a participant whose inputs come from a script.

## One code path

No branch on the authority tests for a bot. The client and the bot share one implementation of the packet
layouts, so they can't drift apart. Every level of the plan's frontier is exercised through this one
interface, so a level can't pass by a path that a person doesn't have.

## Gates

| Gate                                                                                       | Planted control, which must fail |
| ------------------------------------------------------------------------------------------ | -------------------------------- |
| Committed state and every other feed are identical whether inputs come from the client or from a script replaying them (one seed, one `Unseed`) | A bot-only field is accepted |
| A scan finds no message, field, or route that only one kind uses                           | A planted bot-only route         |
| A scan finds no branch on kind                                                             | A planted branch on kind         |
| Two recorded sessions with the same inputs differ on the wire only by timing within the stated bounds | A planted bot-only field |

The second gate's method already exists for another wire. The map host's gate holds its AsyncAPI document to
its code by action name in both directions, with a planted control. It doesn't check the document's schemas
against the answers the code gives. See [the wire as an AsyncAPI document](innovations_map_host.md#the-wire-as-an-asyncapi-document).

A driver of OpenXR with no person in the headset exists as prior art, and the stand-in session uses it. See
[interaction](prior_art_avatars.md#interaction). Planners and personas exist as prior art for a bot that acts
like someone. See [planners and personas](prior_art_guests.md#planners-and-personas).

## Limit

This page is about the interface and what the system does. Whether a person who watches a bot can tell that it
isn't human depends on how the bot acts. This design doesn't claim that.
