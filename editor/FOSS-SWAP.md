# FOSS swap roadmap

Goal: swap **every non-FOSS feature** in this editor to FOSS. Tracking doc for the `foss-swap` branch; each
unit lands as its own commit, each behind the gate below. Draft PR until all units land.

The repo's own code is MIT. The non-FOSS is **external content the code integrates** (UE/MetaHuman packs,
SAFE-Hair / USC-HairSalon data, non-FOSS illustrations/textiles), plus features whose FOSS replacements are
either already in-tree or named below. Audit basis: the `anime-atelier-licensing` record.

## Units (each: a build + `test:public`-gated commit)

### 1. Speech → local model  (DONE — solver swapped, both panels kept)
Since 2026-12-22 both panels bake with **NVIDIA Audio2Face-3D v3.0** (NVIDIA Open Model License: commercial
use and redistribution allowed with its notice, but not an open-source licence) because LAM-A2E leaves the
brows and eyes still. The history of the LAM-A2E swap follows; saved LAM takes still play.

LAM-A2E now powers **both** voice surfaces. The Epic UE5.9 Speech2Face *solver* (operator-local
models) is removed, but `src/app/voice-panel.js` is **kept**: instead of removing it (the original
plan), it bakes with LAM and converts the Unified-Expression output back onto the MetaHuman rig, so
the epic voice bake keeps its full-rig animation (face, body, clothes, hair) and GLB export. On a
Momentum character the Animation tab still renders `src/app/lipsync-panel.js` (LAM → MHR face).
Landed on `fly-library-host` (commit `e8fb2fc`); deployed to anime-atelier.fly.dev.
- new `src/motion/metahuman-face.js` — Unified Expressions → MetaHuman `rawControls`, reusing the
  rig's own ARKit poses (`src/rig/morphs.js` `poses`/`poseRaw`); test `tests/motion/metahuman-face.test.mjs`
- removed: `scripts/speech/metahuman.py` (+ `requirements.txt`), the `/api/voice/bake` bake in
  `services/speech.mjs`, the MetaHuman `voice` probe/`voiceCommand`/`voiceInstalled` in
  `companion/native.mjs`, the `/api/voice/bake` route in `companion/server.mjs`, the `voice`
  feature in `src/platform/web/companion.js`, the `metahuman.py` bundle entry in `companion/build.mjs`
- kept: `readVoice` (UHV1) in `src/motion/voice.js` for already-saved MetaHuman takes
- `companion/install.mjs` auto-installs the LAM model + voice pixi runtime at first run
- tests updated: `tests/companion/{native,server,windows-build}.test.mjs`
- open: when unit 2 removes the Epic character path, the epic voice-panel goes dormant without
  Epic data; the Momentum lipsync-panel remains the voice surface.

### 2. Character → Momentum / Open-Character  (remove Epic/UE)
Remove the `engine==='epic'` / MetaHuman character path; default to the in-tree FOSS Momentum Human Rig /
Open-Character (Apache-2.0 / MIT):
- `src/epic/**`; the Epic branches in `src/app/asset-terms.js`, `src/app/export.js`, `src/app/download.js`,
  `src/studio/rig-export.js`, `src/studio/material-export.js`, `src/conform/topology.js`
- UE pins in `services/character-catalog.mjs` + `services/character-pins.json`
- `public/licenses/Unreal-Engine.txt` + its rows in `LICENSES.md` / `public/licenses/index.html`

### 3. Hair → Perm  (MIT strand model; one in-place swap)
Replace SAFE-Hair's model with **Perm** (`c-he/perm`, MIT) as the parametric strand representation +
single-view fit, keeping the hair pipeline/interface. Perm yields real scalp strands (not HairDeck's "helmet"
cards). Retire SAFE-Hair:
- `src/hair-studio/safe-hair.js` + its dynamic import in `src/hair-studio/panel.js`
- `researchHair` / research consent in `src/hair-studio/export-terms.js`; the portrait row in
  `src/app/asset-terms.js`
- `services/safe-hair-*.mjs`; `scripts/hair-studio/safe-hair.py` + `build-safe-template.py`
- `LICENSES/SAFE-Hair.txt`, `public/licenses/SAFE-Hair.txt`; the `safe-hair-assets` imports in
  `scripts/package-audit.mjs` + `tests/platform/packages.test.mjs`; the companion/build manifest + the
  `LICENSES.md` / `public/licenses/index.html` rows
- Keep the FOSS manual / AnyHair (Apache) strand hair throughout.

**Status, 2026-12-24.** AnyHair 1.4.0 is now the default way to make hair: a new character opens on
**Hair mesh** (`src/hair-studio/methods.js`). SAFE-Hair stays as an option under **Generate**, by the
operator's decision, so the retirement list above is not scheduled. AnyHair starts from a mesh and does not
replace the fit from a photo; that part still needs Perm or something like it.

**Weights are the gating constraint.** Perm ships no checkpoints, and its only data (Hair20K) is
USC-HairSalon-derived (non-commercial). Every public strand dataset/model surveyed is NC/research: DiffLocks
(NC), SAFE-Hair (NC), HairStep (CC-BY-NC), TANGLED/MultiHair (CC-BY-NC-ND), GaussianHaircut (CC-BY-NC-SA),
GeomHair/Strands400 (research + NPHM-derived); HairDeck is the only permissive one and it outputs cards. So
**FOSS weights must be trained on permissive data we generate/own** (e.g. a procedural Blender groom set
authored in-house). Hair is therefore a research/training sub-project — decide the data strategy before
training.

### 4. Content & licence cleanup
Drop non-FOSS content references (stocking / After-Hours textiles, the Sunburst illustrations) and reconcile
REUSE / `public/licenses` so a licence check is clean.

## Replacement licences (verified via GitHub API)
- LAM-A2E — `aigc3d/LAM_Audio2Expression` — Apache-2.0 (used until 2026-12-22, replaced by NVIDIA Audio2Face-3D).
- Perm — `c-he/perm` — MIT (code only; no released weights — see unit 3).
- Momentum Human Rig / Open-Character — Apache-2.0 / MIT (already in `public/body/`).

## Gate (per unit)
`npm run build` (vite `--mode web`) compiles; `npm run test:public` is green; a licence check passes with a
**planted non-FOSS file that must be caught**. Nothing merges that isn't FOSS and green.
