# The stock map, as read

What the stock map database and service do, read from their source and checked against the vendor's own
documents. The Lean model's procedures are written from these files, and each claim in them cites a file and
line of the source.

All but one of the files were learned by reading and not by running. `measured.md` is the one: it holds what the
stock procedures answered when the model's script was replayed through them once, on 2026-12-23. Where it and
another file disagree about what the stock database does, `measured.md` is right, and the other file says
"inferred" at that place.

## What was read

| Source | Commit |
| --- | --- |
| `MetaversalCorp/MSF_Map_Db`, branch `version-003` | `8fd13614cf66a068da11f2593d7a855050b74df7` |
| `MetaversalCorp/MSF_Map_Svc`, branch `version-003` | `315d1b0c91b29477ac640bae933dddad64f42273` |
| The vendor's documents: `MSF_Map_Db/Docs`, the project wiki, `MetaversalCorp/SneezeDoc`, `MetaversalCorp/start-fabric` | As of 2026-12-23 |

Both are Apache-2.0. No normative specification of the wire exists. The closest is a draft in `SneezeDoc`
(`docs/spec/msf-node-tree.md`), and its map section uses names that neither the service nor the browser uses.

## The files

| File | Covers |
| --- | --- |
| `root.md` | The 9 root actions |
| `celestial.md` | The 20 celestial actions |
| `terrestrial.md` | The 14 terrestrial actions |
| `matrix.md` | The matrix arithmetic the terrestrial actions use |
| `physical.md` | The 11 physical actions |
| `search.md` | Search, for every class |
| `service.md` | The service: sessions, `subscribe`, `unsubscribe`, `recover`, `refresh`, `login`, `logout` |
| `fabric.md` | The fabric file, and how a module asks for a map service |
| `browser_client.md` | What the stock browser's engine sends and expects, read from its source at an earlier commit |
| `measured.md` | What the stock procedures answered when run: what held, what the model had wrong, what is newly found broken |

That's 56 actions, with `login` and `logout` beside them.

## The rules for writing the model from them

These were decided on 2026-12-23, and rule 9 on 2026-12-25.

1. Where the code plainly can't do what it means to, the model does what was meant. Each file lists these
   under "Plainly broken".
2. Where the vendor's documents and working code disagree, the model follows the documents.
3. Where neither says what happens (closing an object through a parent that isn't its own, a move that would
   make an object its own ancestor), the model does what the stock code does.
4. A rule the documents state and the code never checks isn't enforced. It's listed.
5. `unsubscribe` ends the subscription and is acknowledged with `{"nResult":0,"aResultSet":[]}`.
6. A string is stored as sent and written out by the rules of JavaScript's `JSON.stringify`.
7. Every JSON text is read and written as JavaScript does. A number's digits are the fewest that read back as
   it: the Godot engine's `grisu2` prints them, and they are shortened when they are not the fewest.
8. A request's value has the type JavaScript's `typeof` gives it once `JSON.parse` has read it, and nothing is
   converted: a string sent where a number is wanted is refused, and so is a number sent where a string is
   wanted. This is a decided departure. The stock database converts both (`"2.5"` is the whole number 3, and
   1e21 is the name `1e21`), and the stock service takes the text `"70"` for the class 70.
9. The four logs of changes, `RMRootLog`, `RMCObjectLog`, `RMTObjectLog` and `RMPObjectLog`, are left out. This is
   a decided departure. The stock database writes a row to one of them with each change, with the operation, the
   persona, the object and the caller's address. No action reads them. The map writes no such row, and the model has
   no log.

> Warning: Rule 2 can make an answer differ from what the stock service sends. The stock browser was written
> against the service, so each such difference is tested with the browser before it's relied on.

## The rules, as the gate checks them

The rules above are prose. Their machine-checked form is the table `departures` in `lean/StockCompare.lean`:
one entry for each decision that makes the model differ from the stock text, with the rules it rests on and
the place in these notes that decides it. `spatial_fabric_stock_compare` runs the stock procedures, transcribed
from their SQL into Lean, beside the model, and lays every step that differs to an entry. A difference no entry
accounts for fails the gate `spatial_fabric_model`, and so does an entry no step needs. So a departure that
isn't written down can't stay, and one that's written down and no longer happens can't either.

The transcription is written from the stock SQL by `tools/stock_transcription.py`, at the `MSF_Map_Db` commit in
the table above. The changes each decision makes to the stock text are in `tools/stock_repairs.py`.

For what the comparison found and what is still open, read the gate's output. It isn't repeated here.
