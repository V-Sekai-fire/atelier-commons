# Logic

> Decided, not yet built. The forms that exist today are named below.

This page covers the logic language in its four forms, and how a script is made by hand in 3D. Read
[verbs](verbs.md) first, and then [guest calls](guest_calls.md).

## One language, four forms

The logic language is one thing with four forms. A script can be held in any of them, and it has one meaning.

| Form               | What it's for                                                                          |
| ------------------ | -------------------------------------------------------------------------------------- |
| GuestRV            | The form that runs: an `rv64imac` guest on the authority.                              |
| gdrel              | The form a person reads and writes as text. It maps to and from GDScript for debugging. |
| glTF interactivity | The form that travels in a glTF file and is drawn as nodes and wires.                  |
| shrubbery          | The grouped token tree that the language's meaning is defined from. The relational kernel reads it. |

The kernel that searches the shrubbery is machinery, not a fifth form.

## Conversions

| Conversion                                  | State                                                    |
| ------------------------------------------- | -------------------------------------------------------- |
| gdrel to the relational kernel              | Exists, and is gated                                     |
| gdrel to GDScript                           | Exists                                                   |
| A guest to relational rules                 | Exists (`fdbserver/netphys/FlowRVKanren.h`)            |
| The relational engine on the authority      | Exists (`fdbserver/workloads/RelEngine.h`)               |
| glTF interactivity to GuestRV               | To build                                                 |
| An edit made in 3D back to the other forms  | To build                                                 |

A script converted around all four forms gives the same answers.

## Making a script in 3D

A person makes a script with their hands: take a node from a palette, place it in the world, pull a wire from
one node's port to another's, attach the graph to a prop, and it runs.

- A graph is world content. Each node and each wire is a committed object, placed by the same build as
  geometry. See [build and party](build_and_party.md). A second participant sees the graph appear and can wire
  it too, and it survives a restart.
- A graph is stored as the interactivity graph it is, so export and import are the same data.
- On each committed change, the authority lowers the graph to a guest and swaps it in on the next tick. A graph
  that doesn't type-check or doesn't lower is shown as broken on the node, and the last good version keeps
  running.
- A rule is made the same way. It's a row of slots filled from the palette (who, may do what, to what), shown
  as a card in the world.
- The palette is on the wrist. A wire is one grab and one release. A mistake is undone by pulling the wire off.
  Nothing needs a keyboard.

The first palette has about six nodes: on press, on tick, set a property, move, play a sound, and send to an
outside port. See [outside](outside.md). The first rule card has one fixed shape.

## Pointing

One way of pointing serves everything: grabbing a prop, landing a wire on a port, pressing a slot of a card,
and using a flat panel in the headset.

- The selection is the lasso, in C++, from the `archived/lasso` branch of `V-Sekai-fire/entities-godot`. It
  pulls the pointer to the intended target among nearby points of interest.
- `V-Sekai/interaction_system` maps a 3D hit to 2D coordinates on a panel. Where the two overlap, the lasso
  takes priority.
- If the lasso doesn't build in time, the client picks the nearest target, with the same inputs and outputs.

## Gates

| Gate                                                                                  | Planted control, which must fail       |
| ------------------------------------------------------------------------------------- | -------------------------------------- |
| One script answers the same questions in each of the four forms                       | A swapped edge in the graph; a dropped rule in gdrel; a changed instruction in the guest |
| Three nodes and two wires on a cube: the committed effect equals the reference walk   | A wire between ports of different types is accepted |
| A graph edited by one session is seen changed by the other                            | With the commit dropped, the other sees it |
| A pointer aimed a few degrees off each of several close targets selects the intended one | With the lasso off, a near-miss selects the wrong target |
| A 3D hit on a panel gives the expected 2D point at its corners and center             | A flipped axis                         |
