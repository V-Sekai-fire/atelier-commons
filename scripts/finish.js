const fs = require("fs");
const d = "layers/vsekaiCommons/design/";
const rd = (f) => fs.readFileSync(f, "utf8").replace(/\r\n/g, "\n");
const rep = (s, o, n) => { if (!(o instanceof RegExp ? o.test(s) : s.includes(o))) throw new Error("missing: " + o); return s.replace(o, n); };
const head = (doc, first) => doc.slice(0, doc.indexOf("\n## " + first + "\n") + 1);

let core = head(rd(d + "CORE.md"), "Overview");
core = rep(core, "This document gives the plan on one sheet, and then the contract.",
	"This document gives the plan on one sheet, and then one line for each page of the contract.");
core = rep(core, "branch for one\n  kind only.", "branch for one\n  kind only. See [bots and players](bots_and_players.md).");
const state = (task, from, to) => {
	const re = new RegExp("^(\\| " + task.replace(/[`*]/g, "\\$&") + " \\|.*\\| )" + from + "( \\|)$", "m");
	core = rep(core, re, "$1" + to + "$2");
};
state("`split`", "Taken", "Landed");
state("`study_engine`, `study_guests`, `study_uro`, `study_logic`, `study_rest`, `actor_audit`", "Ready", "Taken");
for (const t of ["`stand_ins`", "`live_desk`", "`client_flat`", "`map_merge`"]) state(t, "Ready", "Taken");
state("`headset_bot`", "Ready after `client_flat`, `live_desk`, `stand_ins`", "Taken");
state("`documents_rewrite`", "Ready after `split`", "Taken");
core += `## Pages

Each page has one subject, and says at its top what it covers and what to read first. A page marked "Decided,
not yet built" holds decisions, not a description of what runs.

- [verbs](verbs.md): the closed set the core is made of, and the six verbs.
- [world](world.md): the one world, strata and layers, and the migration path.
- [presence](presence.md): what every player sees, the halos, and the visibility check.
- [tick](tick.md): the tick, its stamps, its cost, and its capacity.
- [build and party](build_and_party.md): SCULPT, the build loop, and the party that follows building.
- [logic](logic.md): the logic language in its four forms, and scripts made in 3D.
- [avatars and props](avatars_and_props.md): a participant's body, and the things in the world.
- [inventory](inventory.md): a person's things and logic.
- [voice](voice.md): speech and spatial audio as recruited actors.
- [identity](identity.md): accounts, providers, and sessions.
- [directory](directory.md): the map as the directory of worlds, and zones.
- [front door](front_door.md): the landing site, the portals, and the certificates.
- [interop](interop.md): glTF, VRChat in and out, and files.
- [outside](outside.md): scripts that reach outside.
- [bots and players](bots_and_players.md): the one interface that both use.
- [gate](gate.md): how a step is judged.
- [limits](limits.md): the limits the design sets on itself.
- [notes on the design](design_notes.md): notes that explain a choice and bind nothing.
- [PROTOCOL.md](PROTOCOL.md): the front page of the wire, with its own pages.
`;
fs.writeFileSync(d + "CORE.md", core);

let protocol = head(rd(d + "PROTOCOL.md"), "Transport");
protocol = rep(protocol, "(CORE.md#the-ecall-abi)", "(guest_calls.md#the-ecall-abi)");
protocol += `## Pages of the wire

The conventions above hold on every page. Units are stated once: positions are in [world](world.md), and the
scales of the packet's fields are in [entity packet](entity_packet.md).

- [wire transport](transport.md): how a client reaches the authority.
- [entity packet](entity_packet.md): the fixed 100-byte message, its classes, and its rotation.
- [commands](commands.md): the layout of a command, and the heartbeat.
- [guest calls](guest_calls.md): the calls between a guest and its host.
- [content format](content_format.md): the content artifact and its kinds.
- [geometry codes](geometry_codes.md): the operations, the bases, and the loop.
- [tick](tick.md): the tick's stamps on the wire, with the rest of the tick.

A machine-read form of these pages, \`asyncapi.yaml\`, is coming. It isn't in the tree yet.
`;
fs.writeFileSync(d + "PROTOCOL.md", protocol);

fs.appendFileSync(d + "build_and_party.md", `
## The build loop, and the party that follows it

> Decided, not yet built.

- A build command commits one geometric term in its tick, and the build reaches every halo-0 feed in that
  tick.
- The party is a result of the build loop. Its next point is chosen from where building happened. With no
  building, it falls back to the seed.
- Everything a person places is a build: geometry, an entry pulled from the [inventory](inventory.md), and the
  nodes and wires of a script. See [logic](logic.md).

| Gate                                              | Planted control, which must fail               |
| ------------------------------------------------- | ---------------------------------------------- |
| The build is in every halo-0 feed in its tick     | With the commit dropped, a feed shows it       |
| The party's next point is where building happened | With building ignored, the point is the seed's |
`);
fs.appendFileSync(d + "commands.md", `
## Commands to come

> Decided, not yet built.

The commands for MOVE, a build, and the party aren't numbered yet. The task \`interfaces\` of
[the plan](CORE.md#the-plan) reserves each number once, in [\`core.json\`](core.json) and on this page.
`);

let json = rd(d + "core.json");
for (const [o, n] of [
	["(CORE.md -> The world)", "(world.md -> The world)"],
	["(CORE.md -> What every player sees)", "(presence.md -> What every player sees)"],
	["(CORE.md -> Overview)", "(build_and_party.md -> The party)"],
	["(CORE.md -> Strata and layers)", "(world.md -> Strata and layers)"],
	["(CORE.md -> The migration path)", "(world.md -> The migration path)"],
	["(CORE.md -> SCULPT)", "(build_and_party.md -> SCULPT: the committed action)"],
	["(PROTOCOL.md -> The GuestRV ECALL ABI)", "(guest_calls.md -> The GuestRV ECALL ABI)"],
	["(CORE.md -> Capacity and passing)", "(tick.md -> Capacity and passing)"],
	["(PROTOCOL.md -> Geometry codes)", "(geometry_codes.md -> Geometry codes)"],
	["(PROTOCOL.md -> The entity packet)", "(entity_packet.md -> The entity packet)"],
	["Pointer to PROTOCOL.md -> Geometry codes: the geometric IR.", "Pointer to the geometric IR (geometry_codes.md -> Geometry codes)."],
	["The numbers CORE.md fixes.", "The numbers the pages of CORE.md fix."],
]) json = rep(json, o, n);
if (/(CORE|PROTOCOL)\.md ->/.test(json)) throw new Error("core.json still names an old heading");
JSON.parse(json);
fs.writeFileSync(d + "core.json", json);

let cff = rd(d + "CITATION.cff");
cff = rep(cff, "(CORE.md, The tick)", "(tick.md, The tick)");
cff = rep(cff, "(PROTOCOL.md, Geometry codes)", "(geometry_codes.md, Geometry codes)");
cff = rep(cff, "(PROTOCOL.md, Geometry codes)", "(geometry_codes.md, Geometry codes)");
const a = cff.indexOf("  Files (each holds a description"), b = cff.indexOf("  - CITATION.cff - this file.");
if (a < 0 || b < 0) throw new Error("CITATION.cff files block");
cff = cff.slice(0, a) + `  Files (each holds a description, not a byte oracle). The documents are a set
  of one-subject pages with two front pages; until 2026-12-24 they were two
  documents, and that text is in the git history:
  - CORE.md     - the front page: the plan on one sheet, then one line for each
                  page of the contract (verbs.md, world.md, presence.md, tick.md,
                  build_and_party.md, logic.md, avatars_and_props.md,
                  inventory.md, voice.md, identity.md, directory.md,
                  front_door.md, interop.md, outside.md, bots_and_players.md,
                  gate.md, limits.md, design_notes.md).
  - PROTOCOL.md - the front page of the wire: the conventions that hold
                  everywhere, then one line for each wire page (transport.md,
                  entity_packet.md, commands.md, guest_calls.md,
                  content_format.md, geometry_codes.md).
  - core.json   - the numbers the pages fix, that the gate / CUA / netphys check.
` + cff.slice(b);
fs.writeFileSync(d + "CITATION.cff", cff);

let acc = rd("guests/microcKernel/ACCELERATOR.md");
acc = rep(acc, "([CORE.md → The tick](../../layers/vsekaiCommons/design/CORE.md#the-tick))", "([tick.md → The tick](../../layers/vsekaiCommons/design/tick.md#the-tick))");
acc = rep(acc, "ABI ([CORE.md](../../layers/vsekaiCommons/design/CORE.md))", "ABI ([guest_calls.md](../../layers/vsekaiCommons/design/guest_calls.md))");
fs.writeFileSync("guests/microcKernel/ACCELERATOR.md", acc);

let agents = rd("AGENTS.md");
agents = rep(agents, /two documents: CORE, which opens with the plan on one sheet, and PROTOCOL\)/,
	"a set of one-subject pages with two front pages: CORE, which opens with the plan on one sheet, and PROTOCOL)");
fs.writeFileSync("AGENTS.md", agents);
