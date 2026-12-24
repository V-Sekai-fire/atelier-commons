const fs = require("fs");
const d = "layers/vsekaiCommons/design/";
const rd = (f) => fs.readFileSync(f, "utf8").replace(/\r\n/g, "\n");
let core = rd(d + "CORE.md");
let plan = rd(process.argv[2]).replace(" See [bots and players](bots_and_players.md).", "");
const a = core.indexOf("## The plan\n"), b = core.indexOf("## Overview\n");
core = core.slice(0, a) + plan.replace(/\n+$/, "") + "\n\n" + core.slice(b);
const rep = (s, o, n) => { if (!s.includes(o)) throw new Error("missing: " + o); return s.replace(o, n); };
core = rep(core, "yet. Each island waits on its commit. Step 5 of the plan removes the wait.",
  "yet. Each island waits on its commit. The task `commit_overlap` of the plan removes the wait.");
fs.writeFileSync(d + "CORE.md", core);
let p = rd(d + "PROTOCOL.md");
p = rep(p, "netphysd sends only `prop` and `command` today. Step 3 of [the plan](CORE.md#the-plan) adds the player classes.",
  "netphysd sends only `prop` and `command` today. The task `players_on_tick` of [the plan](CORE.md#the-plan) adds the\nplayer classes.");
fs.writeFileSync(d + "PROTOCOL.md", p);
