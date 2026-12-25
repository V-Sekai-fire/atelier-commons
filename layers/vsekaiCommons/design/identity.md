# Identity

This page covers accounts, sign-in providers, and sessions. Read [bots and players](bots_and_players.md) first:
there's one way of being someone, and a bot uses it too.

> Decided. Sessions, the device grant, both provider flows, and two providers on one account are built in the map
> host and gated in the simulator against scripted providers. No real provider has been asked, and a running host
> has no way yet to be given a provider's client id and secret. Circles and creator names aren't built. See
> [`fdbserver/spatial_fabric/design/accounts.md`](../../../fdbserver/spatial_fabric/design/accounts.md).

## What is decided

- There's one system. The account service is part of the map host, in `fdbserver/spatial_fabric/`. No second
  service runs beside it.
- It's written as actors. Each stateful part is a state machine with a mailbox, supervised and restarted, with
  its state in FoundationDB rows.
- One account can hold several providers. The first two are GitHub and VRoid Hub.
- An account can have no e-mail address. No placeholder address is made up for a provider that gives none.

## Creators: the circle and the creator name

> Decided, except where a line says it's a reading or open. Nothing is built: no row holds a circle or a
> creator name.

The decision, in its own words: "creators are defined by pen-name (creator circle) and by creator name. This is
like Japanese doujinshi culture."

- A work is published under a circle and credits a creator name. The circle is the pen-name that the work comes
  out under. The creator name is the name of the one who made it.
- What follows here is a reading of that sentence, to be confirmed. Neither name is the account or the sign-in
  identity, which stays private. What the world and other people see on a build is the circle and the creator
  name, never the provider identity.
- One owner. A circle is a group of creators with one owner, who is its representative. Only the owner
  publishes under the circle's name, and members contribute through the owner. A circle may be one person.
- One work, one circle. The same content is published under one circle only. A collaboration picks one circle
  and credits each contributor's creator name. Publishing identical content, which is the same
  [content address](content_format.md#the-content-address),
  under a second circle is refused.
- These are open: whether a person may own or belong to several circles; whether a circle's name is unique
  across the world; whether a name can be changed, and what then happens to the attributions made under the old
  one; how a member's contribution reaches the owner; and whether companies and other commercial bodies are a
  track apart from individual creators and their circles.
- A suggestion for the member's contribution, not a decision: the member hands the entry to the owner through
  the [inventory](inventory.md), and the published build credits the member's creator name.

| Gate                                                                      | Planted control, which must fail                 |
| ------------------------------------------------------------------------- | ------------------------------------------------ |
| A publish under a circle by a member who isn't its owner is refused       | With the owner check removed, it publishes       |
| A second publish of the same content address under another circle is refused | With the check removed, both exist            |

Where the names show: on a build ([build and party](build_and_party.md#who-made-a-build)), on an entry of the
[inventory](inventory.md#owner-and-attribution), and on the ladder of [sustainability](sustainability.md).

The two refusals in the gates above are to be answers of the one rules question. See
[Who may do it](verbs.md#who-may-do-it).

## The machines

| Machine                 | What it does                                                                |
| ----------------------- | --------------------------------------------------------------------------- |
| Session                 | Holds a signed-in session. Without a valid token, a session commits nothing. |
| Device grant            | Shows a code that the person enters elsewhere. This suits a headset.        |
| Authorization-code flow | Waits for the browser, exchanges the code, and ends done or expired.        |
| Native-app flow         | The client opens a browser and receives a one-time code on a local port.    |

A call to a provider goes out through the TLS client path the map host already has.

The manner of these machines is already a header: `fdbserver/spatial_fabric/state_machine.h`. A machine has
named states and one event handler that touches no clock and no socket, an actor with a mailbox runs it, and a
timeout is an event. See [state machines with mailboxes](innovations_map_host.md#state-machines-with-mailboxes).

How another role asks whether a session is valid:
the role reads the session's rows in its own transaction, or asks with the digest of the token. The authority
is to ask that way. See [accounts and the device grant](innovations_map_host.md#accounts-and-the-device-grant).

## The providers

- GitHub signs in by the authorization-code flow in a browser. The callback path is
  `/api/v1/login/github/callback`. A headset uses the host's own device grant, which a person approves from any
  session, however they signed in.
- VRoid Hub signs in by the native-app flow. The callback path is `/api/v1/login/native/vroid/callback`. The
  provider is `hub.vroid.com`, with the header `X-Api-Version: 11` and the scope `default`. The account is read
  from `/api/account`.
- In the native-app flow, the client receives a one-time code and exchanges it with the service. The
  provider's access token never crosses the local port in a URL.
- Not built: after sign-in with VRoid Hub, the client can list and download the person's avatars. They arrive as entries
  in the [inventory](inventory.md).

## Prior art

The specification to port from is `V-Sekai-fire/contract-zone-backend` (MIT license) and pull request 122 of
`V-Sekai/uro`. Their source is read, not run.

A security readiness document also exists as prior art. See
[the hidama line](prior_art_servers.md#the-hidama-line).

## Order

Each flow is usable when it lands: a session with a fixed test account, then GitHub, then VRoid Hub, then
several providers on one account, then the zone registry and the listings of [directory](directory.md).
Passkeys and identity proofs come after sign-in works.

## Gates

The provider is played by a scripted actor in the simulator. A sign-in with a real provider is run once, when
its credentials are present. If they aren't, the plan records the flow as built and gated, but not exercised.

| Gate                                                           | Planted control, which must fail |
| -------------------------------------------------------------- | -------------------------------- |
| A session without a valid token commits nothing                | A forged token                   |
| A device code expires                                          | A stopped clock                  |
| Two providers end on one account                               | A second account is made         |
| A killed role is recruited again; a sign-in resumes or fails cleanly, and never doubles | Recruitment off |
