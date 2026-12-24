const fs = require("fs");
const old = process.argv[2], out = process.argv[3];
const rd = (f) => fs.readFileSync(f, "utf8").replace(/\r\n/g, "\n");
const core = rd(old + "/CORE.md"), protocol = rd(old + "/PROTOCOL.md");
const used = new Set();
// One "## " section of a document, heading included.
function section(doc, heading) {
	const a = doc.indexOf("\n## " + heading + "\n");
	if (a < 0) throw new Error("no section " + heading);
	let b = doc.indexOf("\n## ", a + 1);
	if (b < 0) b = doc.length;
	used.add(heading);
	return doc.slice(a + 1, b).replace(/\n+$/, "") + "\n";
}
function cut(text, piece) {
	if (!text.includes(piece)) throw new Error("no piece: " + piece.slice(0, 50));
	return text.replace(piece, "");
}
function relink(text, from, to) {
	if (!text.includes(from)) throw new Error("no link " + from);
	return text.split(from).join(to);
}
const page = (name, title, covers, parts) =>
	fs.writeFileSync(out + "/" + name, "# " + title + "\n\n" + covers + "\n\n" + parts.join("\n").replace(/\n+$/, "") + "\n");

// CORE.md
let overview = section(core, "Overview");
const party = "The party is the one mechanic the core schedules. It's a seeded point that pulls the crowd together and jumps\non a fixed cadence, so the hot island changes through a session. The authority announces it as a `command`,\nnot as a new primitive. It's the moving crowd that the halos and the migration path must survive. For its\nschedule, see `event` in [`core.json`](core.json).\n";
overview = cut(overview, "\n" + party);
overview = relink(overview, "(PROTOCOL.md#geometry-codes)", "(geometry_codes.md#geometry-codes)");
page("verbs.md", "Verbs",
	"This page covers the closed set the core is made of and its six verbs. Read [CORE.md](CORE.md) first. The build\nverb has its own page, [build and party](build_and_party.md).",
	[overview]);
page("build_and_party.md", "Build and party",
	"This page covers SCULPT, the one committed action, and the party, the one mechanic the core schedules. Read\n[verbs](verbs.md) first, then [the tick](tick.md).",
	[section(core, "SCULPT: the committed action"), "## The party\n\n" + party]);
page("world.md", "World",
	"This page covers the one shared world, its strata and layers, and how a world moves from one node to another.\nRead [CORE.md](CORE.md) first.",
	[relink(section(core, "The world"), "(#the-tick)", "(tick.md#the-tick)"), section(core, "Strata and layers"), section(core, "The migration path")]);
page("presence.md", "Presence",
	"This page covers what every player sees: the halos and the visibility check. Read [world](world.md) first.",
	[section(core, "What every player sees")]);
let ticks = section(protocol, "Ticks");
ticks = relink(ticks, "(CORE.md#the-tick)", "(#the-tick)");
page("tick.md", "Tick",
	"This page covers the tick: its model, its stamps on the wire, what it costs, and what holds its capacity. Read\n[world](world.md) first.",
	[section(core, "The tick"), section(core, "Capacity and passing"), ticks]);
page("guest_calls.md", "Guest calls",
	"This page covers the guest call interface: the closed set of calls between a guest and its host. Read\n[PROTOCOL.md](PROTOCOL.md) first. The numbers are `abi` in [`core.json`](core.json).",
	[relink(section(core, "The ECALL ABI"), "(PROTOCOL.md#the-guestrv-ecall-abi)", "(#the-guestrv-ecall-abi)"), section(protocol, "The GuestRV ECALL ABI")]);
page("gate.md", "Gate",
	"This page covers how a step is judged. Read [CORE.md](CORE.md) first: every row of its plan names a gate and a\nplanted control.",
	[section(core, "The gate")]);
page("limits.md", "Limits",
	"This page covers the limits the design sets on itself. Read [verbs](verbs.md) first. The limits of what runs\ntoday are under \"Current condition\" in [the plan](CORE.md#the-plan).",
	[section(core, "Rules")]);
page("design_notes.md", "Notes on the design",
	"This page covers notes that explain a choice and bind nothing. Read [verbs](verbs.md) and\n[geometry codes](geometry_codes.md) first.",
	[section(core, "Design notes")]);

// PROTOCOL.md
page("transport.md", "Wire transport",
	"This page covers how a client reaches the authority. Read [PROTOCOL.md](PROTOCOL.md) first. The landing site\nthat serves the certificate hash is in [front door](front_door.md).",
	[section(protocol, "Transport")]);
let packet = section(protocol, "The entity packet");
const command = "A `command` has no position, velocity, acceleration, or rotation. Its data is bytes 4–39 followed by bytes\n56–97, read as one run of 78 bytes. The low 16 bits of `sub_index` are the command type, and the high 16 bits\nare the number of bytes used. Anything larger goes to the chunk store, and the run holds its digest.\n";
const heartbeat = "- The island heartbeat is `command` type 1. The authority sends it to every session several times a second.\n  Its run carries `zone` (u32), `owner` (u64, the node that holds the lease), `epoch` (u64, the fence token of\n  the lease), `tick` (u64), and `durable_tick` (u64, the last committed tick). Its `class_owner` is\n  `0x80000000`, and its `sub_index` is `0x00240001`.\n";
packet = cut(packet, "\n" + command);
packet = cut(packet, heartbeat);
page("entity_packet.md", "Entity packet",
	"This page covers the fixed 100-byte message, its classes, and its rotation. Read [PROTOCOL.md](PROTOCOL.md)\nfirst. The layout of a command and the heartbeat are in [commands](commands.md).",
	[packet]);
page("commands.md", "Commands",
	"This page covers the `command` class: how a command lies in the entity packet, and the commands that exist.\nRead [entity packet](entity_packet.md) first.",
	["## The layout of a command\n\n" + command, "## The heartbeat\n\n" + heartbeat]);
page("content_format.md", "Content format",
	"This page covers the content face: what an artifact is and how a client fetches one. Read\n[PROTOCOL.md](PROTOCOL.md) first.",
	[section(protocol, "The content artifact format")]);
page("geometry_codes.md", "Geometry",
	"This page covers the codes of the geometric IR: the operations, the bases, and the loop. Read\n[verbs](verbs.md) first.",
	[section(protocol, "Geometry codes")]);

// The front pages keep what comes before their first moved section.
const head = (doc, first) => doc.slice(0, doc.indexOf("\n## " + first + "\n") + 1);
fs.writeFileSync(out + "/CORE.head.md", head(core, "Overview"));
fs.writeFileSync(out + "/PROTOCOL.head.md", head(protocol, "Transport"));
const all = (doc) => [...doc.matchAll(/^## (.+)$/gm)].map((m) => m[1]);
for (const h of all(core).concat(all(protocol))) if (!used.has(h) && h !== "The plan") throw new Error("section not moved: " + h);
console.log("moved sections: " + [...used].join("; "));
