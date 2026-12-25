# Inventory

This page covers a person's inventory: their things and their logic. Read [identity](identity.md) first, and
then [build and party](build_and_party.md), because pulling an entry out is a build.

> Decided. The first slice of the store is built, and its suite hasn't passed whole yet: entries as rows on an account, and the
> rule of who may take them. Nothing shows an inventory to a person yet. See [What is built](#what-is-built).

## What it holds

- Things: props, avatars, worlds, and files that the person brought in.
- Logic: scripts, rule cards, and pieces of graphs to use again. A script is kept in the glTF interactivity
  form and converts to the other three forms of [logic](logic.md).
- One entry is a name, a kind, a small picture, an owner, and a
  [content address](content_format.md#the-content-address). The content is kept once,
  however many people hold it. The address doesn't change with where the content is kept. The entry also says
  where it's fetched from: a client gets it by a plain GET. See [storage](storage.md).

## Owner and attribution

> Decided. An entry has its owner. The attribution isn't built.

An entry has an owner and an attribution, and they aren't the same thing. The owner is the account that holds
the entry. The attribution is the circle and the creator name that the work was published under, and it stays
with the work when a copy is given to someone else. Only a circle's owner publishes under its name, and one
content address is published under one circle only, so an entry has one circle and may credit several creator
names. See
[Creators: the circle and the creator name](identity.md#creators-the-circle-and-the-creator-name).

## Where it lives

The inventory is rows on the person's account in the map host, so it follows the person across worlds and
sessions and survives a restart. An avatar from a provider and anything imported arrive as entries, so the
inventory is the one place that "in" lands. See [interop](interop.md).

A relational store over the database already has a tuple codec and a catalog whose later versions only
append columns. Both are gated, and the scene rows are their only user. See
[the store's tuple codec and catalog](innovations_authority.md#the-stores-tuple-codec-and-catalog).

## How it's used

- In the headset, it opens from the wrist, beside the node palette.
- Pull an entry out, and it becomes a build in the world. Others see it at once.
- Grab something in the world and drop it on the wrist to keep it: a prop, or a whole wired script.
- Drop a script onto a prop to attach it. Pull an avatar onto yourself to wear it.
- Hand an entry to another person to give a copy, where its terms allow.
- In the flat client and the user portal, the same inventory is a list. An upload in the portal adds an entry.

Nothing needs a keyboard. Pointing is the same everywhere.

## Who may do what

The rules of the logic language decide who may take, copy, give, or delete an entry, as they decide every
other permission. An entry carries the terms it came with: an avatar that may not be redistributed can be worn
but not given or exported.

The one rules question, what is built of it, and its gap are in [Who may do it](verbs.md#who-may-do-it).

## Order

Before accounts exist, each session has a fixed starter inventory, shown on the wrist: a few props, one avatar,
and two example scripts. Keeping things and owning them arrive with accounts.

## What is built

- An entry is a row on the account: a name, a kind (`thing` or `logic`), a content address, where it's fetched
  from, and the content address of a small picture. The last two may be absent.
- The map host serves it to whoever is signed in (`fdbserver/spatial_fabric/inventory_service.h`):
  `GET /api/v1/inventory` lists it, `POST` there adds an entry, and `GET` and `DELETE /api/v1/inventory/<entry>`
  read one and take one out.
- The rule `inventory_may` in [`MapRules.lean`](../../../fdbserver/spatial_fabric/lean/MapRules.lean) says who may
  read an entry and who may take it, and is asked in the transaction that acts on the answer. Today it's the owner
  and nobody else. Another account is told that the entry isn't there.
- An entry that was acknowledged is there after the hub and the cluster's machines restart.

Not built:

- The content itself. The host keeps an address and doesn't check that anything has it, since the store for
  content isn't built. See [storage](storage.md).
- Giving a copy, terms, the circle and the creator name, and the starter inventory.
- The wrist, the list in the flat client and the portal, and avatars arriving from a provider.
- An entry isn't pulled out into the world or put back from it.

## Gates

The gate `inventory` runs the row about another's inventory in the simulator, and the row about a restart for an
entry that was added over the map host's routes, not dropped on a wrist. The other rows have no gate yet.


| Gate                                                                          | Planted control, which must fail          |
| ----------------------------------------------------------------------------- | ----------------------------------------- |
| A pulled entry is in every halo-0 feed in its tick and is still in the inventory | With the commit dropped, a feed shows it |
| A thing dropped on the wrist is in the inventory after a restart               | With the row not committed, it's still there |
| A script pulled out gives the same answers as before it was stored             | A changed instruction in the stored script |
| A person can't take from another's inventory                                   | With the rule removed, they can           |
| An entry whose terms forbid giving is refused                                  | With the terms ignored, it's given        |
| A tampered content address isn't drawn                                         | A tampered address that is drawn          |
