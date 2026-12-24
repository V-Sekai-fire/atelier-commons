# Logic

This page covers the logic language in its four forms, the conversions between them, one script as the worked
example, and how a script is made by hand in 3D. Read [verbs](verbs.md) first, and then
[guest calls](guest_calls.md).

> Decided. One script is held in three of the four forms and gated. The form that runs is not built for it yet.
> Making a script in 3D is not built.

## One language, four forms

The logic language is one thing with four forms. A script can be held in any of them, and it has one meaning.

| Form               | What it's for                                                                          |
| ------------------ | -------------------------------------------------------------------------------------- |
| GuestRV            | The form that runs: an `rv64imac` guest on the authority.                              |
| gdrel              | The form a person reads and writes as text. It maps to and from GDScript for debugging. |
| glTF interactivity | The form that travels in a glTF file and is drawn as nodes and wires.                  |
| shrubbery          | The grouped token tree that the language's meaning is defined from. The relational kernel reads it. |

The kernel that searches the shrubbery is machinery, not a fifth form.

gdrel has two spellings of one program: the gdrel text, and a GDScript text that a GDScript editor reads. The
logic language's tools turn either into the same graph.

## Conversions

The logic language's own tools are pinned in the flake (`logic_language_tools`, `logic_language_diagrams`).
Each state below is one of four:

- Gated here: the conversion exists, and a gate in this tree runs it.
- Upstream: it exists in the logic language's tools, and no gate here runs it.
- Partial: it exists upstream for some scripts, and not for the worked example.
- Missing: no tool does it.

| From      | To        | State      | How                                                                     |
| --------- | --------- | ---------- | ----------------------------------------------------------------------- |
| gdrel     | glTF      | Gated here | `gdrel_to_json`, from the gdrel text, and with `--gd` from the GDScript text. Both must give the same bytes. |
| gdrel     | shrubbery | Gated here | `gdrel_to_json --shrubbery`. The tree is also read and written again with `--sexp`, unchanged. |
| gdrel     | GDScript text | Gated here | `gdrel_to_json --to-gd`. No tool writes the gdrel text from the GDScript text. |
| glTF      | gdrel     | Upstream   | A script of the logic language's tools that reads plain operations only. It isn't in the flake. |
| glTF      | GuestRV   | Partial    | `vkrc` writes a program into a guest built in advance. See "What the guest form lacks". |
| gdrel     | GuestRV   | Partial    | By composition: gdrel to glTF, then glTF to GuestRV.                    |
| shrubbery | gdrel     | Missing    | `--sexp` prints a tree again. It doesn't write a program from one.      |
| shrubbery | glTF      | Missing    | Only inside the compiler, in memory.                                    |
| glTF      | shrubbery | Missing    |                                                                         |
| shrubbery | GuestRV   | Missing    |                                                                         |
| GuestRV   | glTF      | Missing    | Not planned. A guest is made from a script, and not the other way.      |
| GuestRV   | gdrel     | Missing    | Not planned.                                                            |
| GuestRV   | shrubbery | Missing    | Not planned.                                                            |

Two more things exist, and neither is one of these conversions:

- `fdbserver/netphys/FlowRVKanren.h` turns a guest into relational rules, one for each basic block, and a gate
  checks it against the interpreter. The rules are rows for the relational engine. They aren't a shrubbery tree.
- The relational engine on the authority (`fdbserver/netphys/RelEngine.h`, and the copy the simulation's
  workloads use, `fdbserver/workloads/RelEngine.h`) evaluates rule rows. No tool writes those rows from gdrel,
  from a shrubbery tree, or from a graph. The map's rules reach it from a Lean model, which prints both the
  rows and the GDScript text that the logic language's kernel is asked.

A script converted around all four forms gives the same answers.

## The worked example: a cube that toggles

`layers/vsekaiCommons/logic/` holds one script in each form that exists for it. Node 0 is a cube. A press on
it toggles `lit`, and sets the base colour of material 0 to a warm colour when lit and a dark one when not.

| File               | Form                | Written by                                         |
| ------------------ | ------------------- | -------------------------------------------------- |
| `toggle.gdrel`     | gdrel, as gdrel text | A person. It's the text the others are written from. |
| `toggle.gd`        | gdrel, as GDScript text | `gdrel_to_json --to-gd toggle.gdrel`            |
| `toggle.gltf`      | glTF interactivity  | `gdrel_to_json toggle.gdrel`, and the same bytes from `gdrel_to_json --gd toggle.gd` |
| `toggle.shrubbery` | shrubbery           | `gdrel_to_json --shrubbery toggle.gdrel`           |
| `questions.txt`    | The questions, with the answers written by hand |                        |

The graph has `event/onStart`, and `event/onSelect` on node 0 from `KHR_node_selectability`. The press flows to
`variable/set`, fed by `math/not` of `variable/get`, and then to `pointer/set` of
`/materials/0/pbrMetallicRoughness/baseColorFactor`, fed by a `math/select` between two colours. The file holds
the graph alone. The cube and its material come from the scene the graph is put in.

The questions are a start, then presses in order:

| Pressed   | `lit` | Base colour          |
| --------- | ----- | -------------------- |
| Nothing   | false | Not written          |
| 0         | true  | (1, 0.8, 0.2, 1)     |
| 0, 0      | false | (0.2, 0.2, 0.2, 1)   |
| 0, 0, 0   | true  | (1, 0.8, 0.2, 1)     |
| 1         | false | Not written          |
| 1, 0      | true  | (1, 0.8, 0.2, 1)     |

Two programs answer them, and this is exactly what each can answer:

- The logic language's graph runner (`gdrel_diagrams --select`) starts a graph, presses the nodes, and says
  what the variables and the written glTF properties end as. It answers all six, for the GDScript text, the
  gdrel text, and the committed graph.
- The relational kernel (`vkrc`, then `vkr_native`) runs the start only. It has no entry for a press. It
  answers one question, what the script logs at start, for the same three.

The shrubbery tree isn't asked. No tool reads a tree back into a program, so the gate checks that the committed
tree is the one the tool writes, and that it reads and writes back unchanged.

## What the guest form lacks

`vkrc`, at the flake's pin, can't yet make a guest that runs the press. Each of these was read in its source or
seen by running it:

- It has no entry for `event/onSelect`. Its entries are the start, the tick, and a custom event that is a
  relation. A press handler is never reached, so it's left out of the program without an error.
- It has no `pointer/set`. A flow operation that it doesn't know ends the flow as a success, without an error.
- It has no `math/not` and no `math/select`. A value operation that it doesn't know stops the compile, so the
  press would fail there once it's reached.
- An inline value must be one number or one boolean. The two colours are four numbers each.
- It writes the program into a guest built in advance for `rv64gc` with hardware floating point, and the flake
  doesn't build that guest. The authority's machine is `rv64imac`.
- That guest calls a host of its own (a write, an exit, and a tick call) and not the calls of this tree's
  interpreter. See [guest calls](guest_calls.md).

The smallest change that makes the press run, in order:

1. In `vkrc`, a select entry: a relation for each `event/onSelect` node, untabled as the tick's is, found by
   its `nodeIndex`.
2. `math/not` and `math/select` as value operations, and an inline value of several numbers.
3. `pointer/set` as an effect that the guest gives its host: the path and the numbers.
4. The runtime built for `rv64imac` with software floating point, and the press delivered the way the tick
   is. Until the guest runs, the kernel's native build could take the presses as arguments, which would be enough to
   ask it the six questions.
5. Unsupported operations stop the compile. Today a script can lose a handler without anyone being told.

## What has landed

- The worked example in three forms, with the gate `four_forms` (`gates/four_forms.sh`).
- The committed graph is valid against the Khronos schemas of `KHR_interactivity`, taken from the glTF
  repository's `draft-2.1` branch at commit `8f63bfc62dd12d242f7c77944191725e4086785f`, path
  `extensions/2.0/Khronos/KHR_interactivity/schema`.
- Not landed: the GuestRV form of the example, a tool that reads a shrubbery tree back, and everything in the
  next section.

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
| One script answers the same questions in each form that runs (`four_forms`: three forms today) | Exchanged wires in the graph; the toggle line dropped from the text. To come: a changed instruction in the guest |
| The committed forms are what the tools write from the gdrel text                      | A graph edited by hand compares equal  |
| The committed graph is valid `KHR_interactivity`                                      | A node without its declaration is accepted |
| Three nodes and two wires on a cube: the committed effect equals the reference walk   | A wire between ports of different types is accepted |
| A graph edited by one session is seen changed by the other                            | With the commit dropped, the other sees it |
| A pointer aimed a few degrees off each of several close targets selects the intended one | With the lasso off, a near-miss selects the wrong target |
| A 3D hit on a panel gives the expected 2D point at its corners and center             | A flipped axis                         |

## Prior art for logic

None of this is in the tree. Each is in the inventory of prior art.

- Function block diagrams as programs. See [logic](prior_art_guests.md#logic).
- Sample graphs of glTF interactivity, and a planner whose domains are such graphs. See
  [interactivity authoring](prior_art_guests.md#interactivity-authoring-one-line-each).
- A compiler from the engine's script language to guests. See
  [the common guest contract](prior_art_guests.md#the-common-guest-contract).

The relational engine has two copies in the tree. The one in `fdbserver/netphys/RelEngine.h` stands. The one
under `fdbserver/workloads/` serves only the interpreter workloads.
