// Generates the complete per-organisation lists of public repositories for the prior-art catalogue.
//   node prior_art_lists.js <listings directory> <design directory> <curated.json>
// prior_art_lists.sh runs it. A row names its repository with the organisation, so that the gate's rule for
// repository names reads every row.
// Input rows come from the public API read without a token. Host descriptions are not copied into the pages.
const fs = require("fs");
const path = require("path");
const [dataDir, designDir, curatedFile] = process.argv.slice(2);
const curated = JSON.parse(fs.readFileSync(curatedFile, "utf8"));

const AREAS = {
	engine: ["engine and rendering", "prior_art_engine.md"],
	splats: ["splats, impostors and level of detail", "prior_art_engine.md"],
	avatars: ["avatars", "prior_art_avatars.md"],
	interaction: ["interaction", "prior_art_avatars.md"],
	voice: ["voice and audio", "prior_art_avatars.md"],
	guests: ["guests", "prior_art_guests.md"],
	logic: ["logic", "prior_art_guests.md"],
	physics: ["physics and bodies", "prior_art_physics.md"],
	networking: ["networking and servers", "prior_art_servers.md"],
	storage: ["content and storage", "prior_art_servers.md"],
	world: ["world building", "prior_art_world.md"],
	docs: ["documentation", "prior_art_world.md"],
	operations: ["operations", "prior_art_world.md"],
	models: ["datasets and models", null],
	assets: ["assets", null],
	tools: ["tools", null],
	unrelated: ["unrelated", null],
};

// First match wins. [pattern on the name, area, note].
const RULES = [
	[/roundtable/i, "storage", "content addressing, a store or a database"],
	[/transparency/i, "engine", "the engine, its modules or add-ons, or rendering"],
	[/quicklook|parsers|line_renderer|math_util|openapi|shape-cast|^charts$|platform-test/i, "tools", "a library, proof or tool"],
	[/^cog-|qengine|generative-engine|hierarchical-reasoning|TEST_sample_template/i, "models", "a machine-learning model, dataset or its runtime"],
	[/vrtist/i, "interaction", "interaction, tracking or an XR device"],
	[/gallery|selfies|jellybelle|^persona-fire$|^blog$|photo/i, "unrelated", "personal or community media"],
	[/game-jam|visual-novel|bullet-train|^entities-ink|starforged|guildmasters|war-chronicles|cross-universe|swiss-family|crappy-contraptions|farm-chickens|catlin|bird-plane|mascot|summer-island|fps-tutorial|interactive.?book|schedule-play|hop-dance|loop-slice|wmf-game|tech-fair|vket|dance|^razcore/i, "unrelated", "a game, a demonstration or an event project"],
	[/discord|vast-market|recommend|renpho|tackler|rotten-tomatoes|starvote|ballots|parsec|deskpin|touch-companion|ranktration|itch\.io|liquid-feedback|neurips|avatar_wellness|idea-prompts|inspirator|logoscale|penpot|photon-probe|popcorn|appium|usbip|(^|-)ble-|tropes|unslop|humanizer$|abliteration|godmode|architext|smol-slimes|juan-mosaic|gyre|middleham|ward$|crucible|epsilon|didactic|redroid|^exhort|^pict$|^rivet$|^gaia$|^breeze$|^CCTV$|^sddn$|^NAF$|^ion$|^angle$|^wax$|^nif$|^egit$|^xdp$|^udp$|^json$|^Storages$|^Multirun$|^squeez$|svgcleaner|paints-undo|light-house|terraform|lingbot|maya-ace|metaversedev|orb-link|blueprint-self/i, "unrelated", "outside the project's subject"],
	[/-guest$|-guest-|guest-|elf-programs|sandbox-programs|elf-recipes|guest$/i, "guests", "a guest program or its support"],
	[/godot-sandbox|sandbox-module|sandbox-gdextension|sandbox-web|libriscv|riscv|gdscript-compiler|wasgo|godot-wasm|container2wasm|wamr|unity-roundtable|godot-enet-sandbox|byte-code/i, "guests", "sandbox or instruction-set runtime work"],
	[/^hidama-|netphys|cube-sandbox/i, "networking", "the hidama authority line"],
	[/speech|voip|audio|whisper|opus|flac|viseme|tortoise|music_source|talking_face|openmpt|csfxr/i, "voice", "speech, audio or lip movement"],
	[/3dgs|gaussian|splat|impost|seurat|mesh_lod|nanite|pano-renderer/i, "splats", "splats, impostors or level of detail"],
	[/anny|soma|muscle|mujoco|jolt|avbd|cloth|garment|dress|drape|cage|physics|sinew|ipc-toolkit|polysolve|preconditioner|hydro|ragdoll|verlet|determinism|rope|g1-sim|gait|wholebody|locomotion|mount-drift|^solve$|^measure$|^driver$|^viewer$|^vr-bridge$|osc-tester|charuco|hm08|rotation-star|humanoid-rom|vehicle/i, "physics", "bodies, cloth or rigid-body physics"],
	[/lasso|interaction|canvas_plane|canvas_extension|gui-in-vr|xr|openvr|oculus|steamvr|osc|tobii|eye|tracker|tracking|babble|bfi_|pose|mediapipe|keyboard|joystick|input_manager|faceless|oxrsys|monado|controller|openseeface|kalido|vive|frame-controller|virtual_desktop|vignette|planar_reflection|healthkit|reboslime|multistroke/i, "interaction", "interaction, tracking or an XR device"],
	[/vrm|avatar|unidot|udon|unity|vrc|humanoid|mtoon|toon|character|springbone|shader.?motion|mmd|pmx|renik|many_bone|many-bone|ewbik|ik-|-ik$|retarget|skeleton|skel-|rignet|rig_net|rig-inversion|morig|skin|weight|hair|headfit|face|blendshape|dem-bones|bone|model-explorer|obstacle-course|explorer-core|omi-|mixamo|motion-player|root-motion|motion-matching|motion_matching|animation|ganimator|walk-the-dog|vat3|tailor|creator/i, "avatars", "avatars, rigs, animation or their import and export"],
	[/logic|taskweft|planner|htn|goap|behavio|fbd|function-block|interactiv|visual_script|visual-script|orchestrator|rebac|persona|pyhop|^aria-|interactor-aria|janet|javascript|luau|typescript|block_coding|minizinc|^plans$|limbo|sympy|pcg|^godex$|combat|loot|progression|lean-shared|temporal|^actor$|tla-|solverl|hierarchical/i, "logic", "logic, planning, scripting or rules"],
	[/multiplayer-fabric|^fabric|zone|(^|[-_])uro([-_]|$)|relay|webtransport|quic(?!k)|picoquic|enet|network|rollback|webrtc|zenoh|(^|[-_])mmo|gateway|ingest|fanout|transport-ring|transport-bus|transport-client|contract-wt|contract-protocol|connection|http3|http_pool|interest|entity|contract-bus|contract-command|iceoryx|ecal|^mixer|weft|authority|crowd|tidepool|garrison|nexus|media-mtx|rtmps|signaling|datachannel|matrix|pixel-stream|sns-streamer|world-kit|vertex$|patrol/i, "networking", "networking, a server or a transport"],
	[/casync|desync|seaweed|versity|storage|sqlar|chunks|mvsqlite|sqlite|libsql|foundationdb|fdb|cockroach|crdb|duckdb|datasource-store|datasource-commons|codegraph|peat|postgres|ycsb|tpcc|ipfs|tuple-lake|relation-ingest|parqview|flatbuffers|asset-library|package_manager|objectstore|datasource-queen/i, "storage", "content addressing, a store or a database"],
	[/csg|(^|[-_])sdf|manifold|meshing|cassie|sketch|curvenet|geometr|triangul|quad|remesh|subdiv|voxel|terrain|slicer|-ply$|primitive|coacd|geodes|intrinsic|xatlas|station|scene|world|vsk_map|map_template|env-|usd|gltf|fbx|bake|splerger|merge|mesh|openvdb|libigl|libsatsuma|min-deviation|contesse|poly-green|biharmonic|udim|texture|orbit-views|billboard|room-|cafe|classroom|hut$|shop$|waterways|sky|trim-sheet|concept|rhino|wings|polygonjs|qodot|gardener|mfx|bmesh/i, "world", "geometry, scenes, file formats or world building"],
	[/^godot$|godot-4|^entities-godot$|entities-zone$|entities-assembly|entities-images|godot-mirror|world-|engine|groups|build|materialx|mtlx|shader|otel|open-?telemetry|tracy|video|av1|cineform|movie|lottie|thorvg|slug|msdf|mtsdf|font|theme|webgpu|wgpu|vulkan|granite|pyrowave|godot-cpp|gdextension|libgodot|godot-modules|module|double-precision|godot-tests|godot-benchmarks|demo-projects|gd3to4|godot-bvh|bvh|spatial-oracle|godot_psd|ffmpeg|webm|webp|nv-codec|hlsl|okhsl|debug-draw|specular|motion_blur|explosion|drawable|paint|svg|webview|qrcode|sentry|console|log_manager|debug_manager|graphics_manager|screenshot|performance|gd_util|date_and_time|error_manager|singleton|translation|texturerect|cmark|godot-python|godot-tri|ShaderToHuman|jsondiffpatch|godot-json|godot_summator|vsk_|vsk-|sar1_|^gdextension|vsekai|v-sekai-game|sdk/i, "engine", "the engine, its modules or add-ons, or rendering"],
	[/rfd|request-for-discussion|manual|docs|logbook|style-guide|awesome|agreements|\.github|proposals|pr-template|checklist|public-inventory|study-data|planner$|taxonomy|dag_amendment|skills/i, "docs", "design records or documentation"],
	[/quadlet|bao|keychain|scoop|homebrew|packaging|deploy|dokku|flux|docker|container|bootc|gha|runner|sccache|backup|infrastructure|hermes|^dot-|\.vscode|claude|beads|flightcheck|nix|manifest|crossbuild|osxcross|sysroot|launcher|central|hex-ops|steamdeck|linux-base|gocd|k3s|ayon|workspace|bootstrap|quickstart|livebook|runpod|shepherd|oauth|macaroons|observability|freehand|cua|win64|powershell|workflow-|github-backup|gitim|test-github|sdks|usd-core-wheels|cuda-wheels|extension-pack|FBXSDK|burrito|harvester|obs-broadcast|ansible|service-side|repository-side/i, "operations", "operations, packaging or desk tooling"],
	[/ggml|ninfer|llama|llm|language|trellis|pixal|omnigen|editscore|seethrough|see-through|rf-?detr|cog-|samesh|sampart|sam_2|sam3|grounded_sam|diffusion|flux|kimodo|motion|mesh-?gpt|meshgpt|maskscore|embed|slat|fsq|turboquant|litert|executorch|onnx|iree|stablehlo|mlx|hailo|quant|bonsai|qwen|gemma|vision|dataset|corpus|coco|objaverse|^nx|rwkv|hidream|wan2|moge|dinov2|part|holo|voxhammer|star-?vector|vtracer|cyclegan|krea|minicpm|generative|jsonformer|instructor|graphrag|grpo|autogluon|easy-diffusion|latents|semantic-ids|tosa|nvdiff|mitsuba|utils3d|cubvh|cumesh|flexgem|torchsparse|viser|autoremesh|clip_interrogator|blip|super_resolution|remove_background|iopaint|sdcpp|sd-ggml|gpu-trace|gpu-unlock|alchemy|reinforcement|shader-?gpt|anomaly|caption|text-to-mesh|image-to-3d|hymotion|poseswap|bumblebee|qengine|truth-research/i, "models", "a machine-learning model, dataset or its runtime"],
	[/lean|witness|plausible|trust|anvil|yaml|mcp|a2a|quicklook|blender|tool|rapidcheck|auto-rewrite|flowref|kaitai|parse_trans|eflatbuffers|ftxui|eigen|lbfgs|quaternion|hinge|deform-exact|tensor-copy|test-|TEST_|sample|template|notebook|scripting|git|curl/i, "tools", "a library, proof or tool"],
	[/^datasource-|^ANIM|^SK_|^S_|^T_|stage$|^character-|model|kenney|quaternius|assets?$|FONT/i, "assets", "an asset or a test asset"],
];

function classify(org, name, fork) {
	const key = org + "/" + name;
	if (curated[key]) return { area: "tools", page: curated[key], curated: true, note: "described" };
	for (const [pattern, area, note] of RULES) if (pattern.test(name)) return { area, curated: false, note };
	return { area: "unrelated", curated: false, note: "not placed by its name" };
}

function rows(org) {
	return fs.readFileSync(path.join(dataDir, org + ".tsv"), "utf8").split("\n").filter((l) => l.trim() !== "").map((l) => {
		const c = l.split("\t");
		return { name: c[0], archived: c[2] === "archived", fork: c[3] === "fork", pushed: c[4], licence: c[5], language: c[6] };
	});
}

function licence(spdx) {
	if (spdx === "None") return "none reported";
	if (spdx === "NOASSERTION") return "not recognised by the host";
	return spdx;
}

const counts = {};
function page(file, title, intro, orgs) {
	const out = [`# ${title}`, "", ...intro, ""];
	for (const org of orgs) {
		const list = rows(org);
		const count = { total: list.length, entries: 0, placed: 0, unrelated: 0 };
		out.push(`## ${org}`, "");
		const body = [];
		for (const r of list) {
			const c = classify(org, r.name, r.fork);
			if (c.curated) count.entries += 1;
			else if (c.area === "unrelated") count.unrelated += 1;
			else count.placed += 1;
			const [areaName, areaPage] = AREAS[c.area];
			const state = [r.fork ? "fork" : "own", r.archived ? "archived" : "open", r.pushed].join(", ");
			let where = areaName;
			if (c.curated) where = `described in [${c.page.replace(/^prior_art_|\.md$/g, "").replace(/_/g, " ")}](${c.page})`;
			else if (c.area === "unrelated") where = `unrelated: ${c.note}`;
			else where = `${areaName}: ${r.fork ? "a fork, " : ""}${c.note}`;
			body.push(`| [\`${org}/${r.name}\`](https://github.com/${org}/${r.name}) | ${state} | ${licence(r.licence)} | ${where} |`);
		}
		out.push(`${count.total} public repositories: ${count.entries} described on an area page, ${count.placed} placed in an area by this list alone, ${count.unrelated} marked unrelated.`, "");
		out.push("| Repository | Kind of repository, state, last push | License the host reports | Area |", "|---|---|---|---|", ...body, "");
		counts[org] = count;
	}
	fs.writeFileSync(path.join(designDir, file), out.join("\n"));
}

const head = (what) => [
	`This page lists every public repository of ${what}, so that the catalogue in [prior art](prior_art.md) is complete.`,
	"",
	"State: a list, read on 23 December 2026 from the host's public interface without a sign-in. A repository that the",
	"public interface does not return is not here.",
	"",
	"Each row has the same four cells. \"Own\" means the repository is not a fork on the host; it can still hold a copy of",
	"someone else's work. The license is the one the host reports, which it derives from one file; an area page gives what",
	"the files say for the repositories it describes. Where an area page describes the repository, the row links to that page. Elsewhere the area",
	"is assigned from the repository's name by rule, and nothing of the repository was read, so a row can be in the wrong",
	"area. \"Unrelated\" means that nothing in the name connects it to a page of the contract.",
];

page("prior_art_list_v_sekai_fire.md", "Prior art: every public repository of V-Sekai-fire", head("the organisation `V-Sekai-fire`"), ["V-Sekai-fire"]);
page("prior_art_list_v_sekai.md", "Prior art: every public repository of V-Sekai", head("the organisation `V-Sekai`"), ["V-Sekai"]);
page("prior_art_list_v_sekai_archive.md", "Prior art: every public repository of V-Sekai-archive", head("the organisation `V-Sekai-archive`"), ["V-Sekai-archive"]);
page("prior_art_list_others.md", "Prior art: every public repository of sinew-mocap and chibifire-stages", head("the organisations `sinew-mocap` and `chibifire-stages`"), ["sinew-mocap", "chibifire-stages"]);
console.log(JSON.stringify(counts, null, 1));
// Names a curated key that is not in the public lists: such a key must not exist.
const known = new Set();
for (const org of ["V-Sekai-fire", "V-Sekai", "V-Sekai-archive", "sinew-mocap", "chibifire-stages"]) for (const r of rows(org)) known.add(org + "/" + r.name);
let bad = 0;
for (const key of Object.keys(curated)) if (!known.has(key)) { bad += 1; console.log("FAIL curated key not in a public list: " + key); }
process.exit(bad === 0 ? 0 : 1);
