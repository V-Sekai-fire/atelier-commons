// Checks for the plan sheet and the split of CORE.md and PROTOCOL.md. Kept outside the tree.
//   node check.js table <CORE.md>
//   node check.js lines <old CORE.md> <old PROTOCOL.md> <design directory> [--drop page.md]
//   node check.js links <design directory> [more markdown files...]
const fs = require("fs");
const path = require("path");
const read = (f) => fs.readFileSync(f, "utf8").replace(/\r\n/g, "\n");
const pages = (dir) => fs.readdirSync(dir).filter((n) => n.endsWith(".md")).sort();
let failures = 0;
const fail = (message) => { failures += 1; console.log("FAIL " + message); };

function table(file) {
	const lines = read(file).split("\n");
	const start = lines.findIndex((l) => l.startsWith("| Task | What it is |"));
	if (start < 0) return fail("no plan table in " + file);
	let rows = 0;
	for (let i = start + 2; i < lines.length && lines[i].startsWith("|"); i += 1) {
		const cells = lines[i].split("|").slice(1, -1).map((c) => c.trim());
		rows += 1;
		if (cells.length !== 5) fail(`row ${cells[0]}: ${cells.length} cells, not 5`);
		cells.forEach((c, n) => { if (c === "") fail(`row ${cells[0] || i + 1}: cell ${n + 1} is empty`); });
		if (!/^(Landed|Taken|Ready|Cut|Ready after .+)$/.test(cells[4] || "")) fail(`row ${cells[0]}: state "${cells[4]}"`);
	}
	console.log(`table: ${rows} rows read`);
}

// A line counts as moved when it is in the new pages as often as in the old documents, either
// byte for byte or with only its link targets changed.
const loosen = (l) => l.replace(/\]\([^)]*\)/g, "](*)");
function lines(oldCore, oldProtocol, dir, drop) {
	const core = read(oldCore).split("\n");
	const contract = core.slice(core.findIndex((l) => l === "## Overview"));
	const old = contract.concat(read(oldProtocol).split("\n")).filter((l) => l.trim() !== "");
	const fresh = [];
	const where = new Map();
	for (const name of pages(dir)) {
		if (name === drop) continue;
		for (const l of read(path.join(dir, name)).split("\n")) {
			if (l.trim() === "") continue;
			fresh.push(l);
			for (const key of new Set([l, loosen(l)])) {
				if (!where.has(key)) where.set(key, []);
				where.get(key).push(name);
			}
		}
	}
	const count = (list, f) => { const m = new Map(); for (const l of list) m.set(f(l), (m.get(f(l)) || 0) + 1); return m; };
	const oldExact = count(old, (l) => l), newExact = count(fresh, (l) => l);
	const oldLoose = count(old, loosen), newLoose = count(fresh, loosen);
	let exact = 0, relinked = 0, missing = 0, extra = 0;
	const seen = new Set();
	for (const l of old) {
		if (seen.has(l)) continue;
		seen.add(l);
		const want = oldExact.get(l);
		if ((newExact.get(l) || 0) >= want) {
			exact += want;
			if (newExact.get(l) > want && !/^\|[ -|]*$/.test(l) && l !== "```") { extra += 1; fail(`in more pages than before (${where.get(l).join(", ")}): ${l}`); }
		} else if ((newLoose.get(loosen(l)) || 0) >= oldLoose.get(loosen(l))) {
			relinked += want;
			console.log(`link fixed (${where.get(loosen(l)).join(", ")}): ${l}`);
		} else { missing += want; fail("missing: " + l); }
	}
	console.log(`lines: ${old.length} old non-blank lines; ${exact} unchanged, ${relinked} with only a link target changed, ${missing} missing, ${extra} duplicated`);
}

const slug = (heading) => heading.trim().toLowerCase().replace(/[^\p{L}\p{N} _-]/gu, "").replace(/ /g, "-");
const anchors = (file) => new Set(read(file).split("\n").filter((l) => /^#{1,6} /.test(l)).map((l) => slug(l.replace(/^#+ /, ""))));
const headings = (file) => new Set(read(file).split("\n").filter((l) => /^#{1,6} /.test(l)).map((l) => l.replace(/^#+ /, "").trim()));
function links(dir, more) {
	let checked = 0;
	const files = pages(dir).map((n) => path.join(dir, n)).concat(more);
	for (const file of files) {
		const text = read(file).replace(/```[\s\S]*?```/g, "");
		for (const m of text.matchAll(/\[[^\]]*\]\(([^)\s]+)\)/g)) {
			const target = m[1];
			if (/^[a-z]+:/.test(target)) continue;
			checked += 1;
			const [rel, anchor] = target.split("#");
			const to = rel === "" ? file : path.join(path.dirname(file), rel);
			if (!fs.existsSync(to)) { fail(`${file}: ${target}: no such file`); continue; }
			if (anchor !== undefined && !anchors(to).has(anchor)) fail(`${file}: ${target}: no such heading`);
		}
	}
	// References by name: "page.md -> Heading" in core.json, "page.md, Heading" in CITATION.cff.
	for (const name of fs.readdirSync(dir).filter((n) => /\.(json|cff)$/.test(n))) {
		const text = read(path.join(dir, name));
		for (const m of text.matchAll(/([A-Za-z_]+\.md)(?: -> |, )([A-Z][^)"]*)\)/g)) {
			checked += 1;
			const to = path.join(dir, m[1]);
			if (!fs.existsSync(to)) { fail(`${name}: ${m[1]}: no such page`); continue; }
			if (!headings(to).has(m[2].trim())) fail(`${name}: ${m[1]} -> ${m[2].trim()}: no such heading`);
		}
		for (const m of text.matchAll(/\b([A-Za-z_]+\.md)\b/g)) {
			if (m[1] === "VERIFY.md" || m[1] === "PROVENANCE.md" || m[1] === "SERIALS.md" || m[1] === "AGENTS.md" || m[1] === "ACCELERATOR.md") continue;
			checked += 1;
			if (!fs.existsSync(path.join(dir, m[1]))) fail(`${name}: ${m[1]}: no such page`);
		}
	}
	console.log(`links: ${checked} references checked in ${files.length} markdown files and the data files`);
}

const [mode, ...rest] = process.argv.slice(2);
if (mode === "table") table(rest[0]);
else if (mode === "lines") lines(rest[0], rest[1], rest[2], rest[3] === "--drop" ? rest[4] : undefined);
else if (mode === "links") links(rest[0], rest.slice(1));
else fail("unknown mode");
console.log(failures === 0 ? "PASS" : `FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
