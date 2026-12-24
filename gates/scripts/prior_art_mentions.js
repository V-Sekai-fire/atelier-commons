// Builds curated.json from the area pages and checks that every repository they name is public.
//   node prior_art_mentions.js <listings directory> <design directory> <curated.json out> [extra markdown file to check...]
// A name of the form `Organisation/repository` in a page must be in the public lists read without a token.
const fs = require("fs");
const path = require("path");
const [dataDir, designDir, outFile, ...extra] = process.argv.slice(2);
const orgs = ["V-Sekai-fire", "V-Sekai", "V-Sekai-archive", "sinew-mocap", "chibifire-stages"];
const known = new Set();
for (const org of orgs) for (const l of fs.readFileSync(path.join(dataDir, org + ".tsv"), "utf8").split("\n")) if (l.trim()) known.add(org + "/" + l.split("\t")[0]);
const pattern = /(V-Sekai-fire|V-Sekai-archive|V-Sekai|sinew-mocap|chibifire-stages)\/([A-Za-z0-9._-]+)/g;
const areaPages = fs.readdirSync(designDir).filter((n) => /^prior_art_(?!list_)[a-z_]+\.md$/.test(n)).sort();
const curated = {};
let failures = 0, seen = 0;
const check = (file, record) => {
	const text = fs.readFileSync(file, "utf8");
	for (const m of text.matchAll(pattern)) {
		const key = m[1] + "/" + m[2].replace(/\.$/, "");
		seen += 1;
		if (!known.has(key)) { failures += 1; console.log(`FAIL ${path.basename(file)}: ${key} is not in the public lists`); continue; }
		if (record && !curated[key]) curated[key] = path.basename(file);
	}
};
for (const n of areaPages) check(path.join(designDir, n), true);
check(path.join(designDir, "prior_art.md"), false);
for (const f of extra) check(f, false);
if (outFile !== "-") fs.writeFileSync(outFile, JSON.stringify(curated, null, 1));
console.log(`mentions: ${seen} names checked, ${Object.keys(curated).length} repositories described on ${areaPages.length} area pages`);
console.log(failures === 0 ? "PASS" : `FAIL (${failures})`);
process.exit(failures === 0 ? 0 : 1);
