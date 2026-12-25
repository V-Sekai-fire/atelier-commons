// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Makes Mire's VRM 1.0, with springs and colliders by the standard, from her author's VRM 0. The author's file is read and
// not changed. Run:  node tools/make_mire_vrm.mjs VRM_mire.vrm OUT.vrm
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {VrmFile, after} from './vrm_file.mjs'
import {depth_in, fit} from './body_colliders.mjs'
import {between, bind, divide, end_chains, from_root, hang, hang_skirt, onto_cloth, ride} from './hang_springs.mjs'
import {HUMANOID, expressions, face_ahead, look_at, record, stand_in_t_pose} from './vrm_one.mjs'

const LICENSE = 'https://www.apache.org/licenses/LICENSE-2.0'

// The skirt hangs from here down, in metres over the soles, and goes over from the waistband in this much.
const DRESS = 'Mire.Mt.Fleure.Dress', WAIST = 1.015, OVER = .04, SLEEVE = .025
// Nothing here may bounce or flutter: a person is seen from close by, and calm hair is better than lively hair.
const HAIR = {drag: .7, lean: 28, parts: ['head']}
// Most over the thigh, a half each in the middle, less at the sides, hardly any behind.
const RIDE = round => .6 * Math.max(.1, Math.cos(Math.max(-Math.PI / 2, Math.min(Math.PI / 2, (round - .5) * .95)))) ** 1.5
const SKIRT = ['F', 'F.L', 'S.L', 'B.L', 'B.R', 'S.R', 'F.R']

export function read_author(path) {
	const cache = readFileSync(new URL('../cube_sandbox/avatar_cache.gd', import.meta.url), 'utf8'), wanted = /MIRE_SHA256 := "(.*)"/.exec(cache)[1]
	const has = createHash('sha256').update(readFileSync(path)).digest('hex')
	if (has !== wanted) throw Error(`${path} is not the avatar of client/cube_sandbox/avatar_cache.gd: ${has}`)
	const file = VrmFile.read(path)
	if (file.json.extensions.VRM.meta.otherLicenseUrl !== LICENSE) throw Error('The avatar no longer says it is under the Apache License 2.0')
	return file
}

// The vertices of the dress's lowest piece.
function skirt_of({places, indices}) {
	const own = new Map, up = [], id = [], find = i => up[i] === i ? i : (up[i] = find(up[i]))
	for (let v = 0; v < places.length / 3; v++) {
		const key = [0, 1, 2].map(c => Math.round(places[3 * v + c] * 1e4)).join()
		if (!own.has(key)) own.set(key, up.push(up.length) - 1)
		id.push(own.get(key))
	}
	for (let t = 0; t < indices.length; t += 3) for (const k of [1, 2]) up[find(id[indices[t + k]])] = find(id[indices[t]])
	const lowest = indices.reduce((best, v) => places[3 * v + 1] < places[3 * best + 1] ? v : best)
	return new Set(indices.filter(v => find(id[v]) === find(id[lowest])))
}

export function make(path) {
	const file = read_author(path), {meta, humanoid} = file.json.extensions.VRM
	const bones = Object.fromEntries(humanoid.humanBones.map(({bone, node}) => [HUMANOID(bone), node]))
	delete file.json.extensions.VRM
	file.json.extensionsUsed = file.json.extensionsUsed.filter(name => name !== 'VRM')
	face_ahead(file)
	stand_in_t_pose(file, bones)
	record(file, 'VRMC_vrm', {
		meta: {name: meta.title, version: `${meta.version}, with springs and colliders`, authors: [meta.author], contactInformation: meta.contactInformation,
			references: [meta.reference, 'https://github.com/chibifire-stages/character-mire'], licenseUrl: 'https://vrm.dev/licenses/1.0/', otherLicenseUrl: LICENSE,
			thirdPartyLicenses: 'A changed form of Mille Feuille by Mohka Noir - Café Mohka, Apache License 2.0: made a VRM 1.0 in the T-pose, and given spring bones, colliders and skin weights for the skirt.',
			avatarPermission: 'everyone', allowExcessivelyViolentUsage: true, allowExcessivelySexualUsage: true, commercialUsage: 'corporation',
			allowPoliticalOrReligiousUsage: false, allowAntisocialOrHateUsage: false, creditNotation: 'required', allowRedistribution: true,
			modification: 'allowModificationRedistribution'},
		humanoid: {humanBones: Object.fromEntries(Object.entries(bones).map(([bone, node]) => [bone, {node}]))},
		expressions: expressions(file, file.node('Body'), {aa: 'vrc.v_aa', ih: 'vrc.v_ih', ou: 'vrc.v_ou', ee: 'vrc.v_e', oh: 'vrc.v_oh', blink: 'face_blink',
			blinkLeft: 'face_wink_L', blinkRight: 'face_wink_R', happy: 'face_smile', angry: 'face_angry', sad: 'face_sad', surprised: 'face_shock', relaxed: 'face_nagomi'}),
		lookAt: look_at(file, bones, 10),
	})
	const dress = file.surfaces().find(({material}) => material === DRESS), skirt = skirt_of(dress)
	const chains = between(file, SKIRT.map(name => file.node(`Skirt.${name}`)))
	divide(file, chains, 2)
	onto_cloth(file, chains, dress, v => skirt.has(v))
	ride(file, chains, [bones.leftUpperLeg, bones.rightUpperLeg], RIDE)
	const hung = hang_skirt(file, chains, dress, v => skirt.has(v), {waist: WAIST, over: OVER, keeps: [bones.hips, bones.spine]})
	bind(file, chains.flatMap(chain => from_root(file, chain)))
	const pair = (name, how) => ['L', 'R'].map(side => ({...how, name: `${name}.${side}`}))
	const wanted = [
		...pair('Hair.Middle', HAIR), ...pair('Hair.Side', HAIR), ...pair('SideBang', {...HAIR, lean: 24, parts: ['head', 'trunk', 'upper_arm']}), ...pair('Ear', {drag: .8, lean: 15, thick: .026, parts: ['head', 'upper_arm', 'forearm']}),
		{...HAIR, name: 'Hair.Back', parts: ['head', 'trunk', 'upper_arm']}, {...HAIR, name: 'Ahoge'}, {name: 'Tail', drag: .8, lean: 15, parts: ['trunk', 'thigh']},
		...chains.map(start => ({name: file.json.nodes[start].name, drag: .9, lean: 14, thick: .016, center: bones.hips, parts: ['trunk', 'thigh', 'sleeve']})),
	]
	end_chains(file, wanted.map(({name}) => file.node(name)), [file.node('Hair.Back')]).forEach((line, k) => { wanted[k].line = line })
	const places = file.places(), skin = file.surfaces().filter(({material}) => !/Hair|Sheep/.test(material)).map(surface => ({places: file.posed(surface, places), bones: surface.bones,
		weights: surface.weights, indices: surface.material === DRESS ? surface.indices.filter(v => !skirt.has(v)) : surface.indices}))
	const deep = depth_in(skin), hanging = wanted.flatMap(({line}) => line.slice(1).map(index => places[index].place)).filter(p => deep(p) < -.002)
	const {shapes, report} = fit(file, bones, skin.map(surface => ({...surface, used: [...new Set(surface.indices)]})), hanging)
	// A wrist is thinner than the way between two chains of the skirt, and would go in between: for them it is wider.
	shapes.push(...shapes.filter(({part}) => ['forearm', 'hand'].includes(part)).map(shape => ({...shape, part: 'sleeve', radius: shape.radius + SLEEVE})))
	// The author's own way of standing: the arms a fifth of a half turn down.
	const down = ['left', 'right'].map((side, k) => [bones[side + 'UpperArm'], after([0, 0, (k ? 1 : -1) * Math.sin(Math.PI / 10), Math.cos(Math.PI / 10)], file.json.nodes[bones[side + 'UpperArm']].rotation)])
	const said = hang(file, shapes, wanted, [[], down])
	return {file, bones, shapes, report, said, hung}
}

if (process.argv[1]?.endsWith('make_mire_vrm.mjs')) {
	const {file, shapes, report, said, hung} = make(process.argv[2])
	for (const [part, {median, p05, p95}] of Object.entries(report)) console.log(`${part}: the skin is ${[p05, median, p95].map(x => (1e3 * x).toFixed(1)).join(' / ')} mm outside its colliders (5% / half / 95% of it)`)
	console.log(`${shapes.length} colliders, ${hung} vertices of the skirt on its chains`)
	for (const line of said) console.log(line)
	file.write(process.argv[3])
}
