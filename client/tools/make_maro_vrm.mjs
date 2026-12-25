// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Makes Maro's VRM 1.0, with springs and colliders by the standard, from her author's FBX and pictures. The author's
// files are read and not changed. Not finished: it makes a file, which check_springs.mjs does not pass (../README.md,
// "Where Mire and Maro stand"). Run:  node tools/make_maro_vrm.mjs FOLDER OUT.vrm
// FOLDER has the files that maro_sources.json names, each checked against its sum.
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {read_fbx, rest_of} from './fbx_file.mjs'
import {VrmFile, add, back, times, turn} from './vrm_file.mjs'
import {depth_in, fit} from './body_colliders.mjs'
import {bind, end_chains, hang, spread} from './hang_springs.mjs'
import {expressions, look_at, record, stand_in_t_pose} from './vrm_one.mjs'

export const SOURCES = JSON.parse(readFileSync(new URL('maro_sources.json', import.meta.url), 'utf8'))
const LICENSE = 'https://www.apache.org/licenses/LICENSE-2.0', FLOAT = 5126, SHORT = 5123, WHOLE = 5125

// What she wears: sweater, stockings and shoes. Of the bikini what is below the ribs, of the cow set the tail alone.
// The mesh that draws the hair's shadow is left out: it lies before the face, and two eyes would see it float there.
const WORN = {
	Body: {shapes: ['clothes_underwear', 'clothes_stockings', 'clothes_shoes', 'clothes_sleeves']}, Bikini: {below: 1.08}, Sweater: {}, Stockings: {}, Shoes: {}, Hair: {}, Cow: {only: /^Tail/},
}
const PICTURES = {'Maro.Mt.Body': 'Body.1', 'Maro.Mt.Face': 'Face.1.Freckles', 'Maro.Mt.Eyes': 'Eyes.Cherry', 'Maro.Mt.Hair': 'Hair.Cherry', 'Maro.Tx.Bikini': 'Bikini.2.Black',
	'Maro.Mt.Sweater': 'Sweater.Cherry', 'Maro.Mt.Stockings': 'Stockings', 'Maro.Tx.Shoes': 'Shoes', 'Mar.Mt.CowAcc': 'Acc.Cow.Cherry'}
const FACE = {aa: 'vrc.v_aa', ih: 'vrc.v_ih', ou: 'vrc.v_ou', ee: 'vrc.v_e', oh: 'vrc.v_oh', blink: 'face_blink', blinkLeft: 'ウィンク', blinkRight: 'ウィンク右', happy: 'face_smile',
	angry: 'brow_angry', sad: 'brow_trouble', surprised: 'face_shock', relaxed: 'なごみ'}
const HUMANOID = (() => {
	const out = {hips: 'Hips', spine: 'Spine', chest: 'Chest', neck: 'Neck', head: 'Head'}
	for (const [side, s] of [['left', 'L'], ['right', 'R']]) {
		const hand = side === 'left' ? 'LeftHand' : 'RightHand'
		Object.assign(out, {[side + 'Eye']: `Eye_${s}`, [side + 'Shoulder']: `Shoulder.${s}`, [side + 'UpperArm']: `Upper_arm.${s}`, [side + 'LowerArm']: `Lower_arm.${s}`, [side + 'Hand']: hand,
			[side + 'UpperLeg']: `Upper_leg.${s}`, [side + 'LowerLeg']: `Lower_leg.${s}`, [side + 'Foot']: `Foot.${s}`, [side + 'Toes']: `Toe.${s}`})
		;['Metacarpal', 'Proximal', 'Distal'].forEach((part, k) => { out[`${side}Thumb${part}`] = `${hand}Thumb${k + 1}` })
		for (const finger of ['Index', 'Middle', 'Ring', 'Little']) ['Proximal', 'Intermediate', 'Distal'].forEach((part, k) => { out[side + finger + part] = `${hand}${finger === 'Little' ? 'Pinky' : finger}${k + 1}` })
	}
	return out
})()
// Nothing here may bounce or flutter: a person is seen from close by, and calm hair is better than lively hair.
const HAIR = {drag: .7, lean: 28, parts: ['head']}
const CHAINS = [
	...['FrontHairOuter_L.001', 'FrontHairOuter_R.001', 'FrontHairMiddle_L.003', 'FrontHairMiddle_R.003'].map(name => ({...HAIR, lean: 22, name, parts: ['head', 'trunk', 'upper_arm']})),
	...['FrontHairCenter.001', 'FrontHairMiddle_L.001', 'FrontHairMiddle_R.001', 'Ahoge_L', 'Ahoge_R'].map(name => ({...HAIR, name})),
	{name: 'Tail', drag: .8, lean: 15, thick: .02, parts: ['trunk', 'thigh']},
]

export function read_sources(folder) {
	const read = Object.fromEntries(Object.entries(SOURCES.files).map(([name, sum]) => {
		const bytes = readFileSync(join(folder, name.split('/').at(-1))), has = createHash('sha256').update(bytes).digest('hex')
		if (has !== sum) throw Error(`${name} is not the file that maro_sources.json names: ${has}`)
		return [name, bytes]
	}))
	return {fbx: read_fbx(join(folder, 'Marocchino.fbx')), pictures: Object.fromEntries(Object.entries(PICTURES).map(([material, name]) => [material, read[`Textures/Maro.Tx.${name}.png`]]))}
}

// A mesh's vertices as she wears it: {places, four} with at most four bones each, and the polygons that are kept.
function worn({places, weights, polygons, shapes}, {shapes: on = [], below = Infinity, only}, bones) {
	places = places.map(p => [...p])
	for (const name of on) for (const [v, way] of shapes.get(name)) places[v] = add(places[v], way)
	const four = weights.map(list => {
		const most = [...list].sort((a, b) => b[1] - a[1] || a[0] - b[0]).slice(0, 4), all = most.reduce((sum, [, w]) => sum + w, 0)
		return most.map(([bone, w]) => [bone, w / all])
	})
	const kept = polygons.filter(({corners}) => corners.every(({vertex: v}) => places[v][1] < below && (!only || four[v].some(([bone, w]) => w > .5 && only.test(bones[bone].name)))))
	return {places, four, kept}
}

export function make(folder) {
	const {fbx: {bones, meshes}, pictures} = read_sources(folder), rest = rest_of(bones), names = bones.map(({name}) => name)
	const json = {asset: {version: '2.0', generator: 'client/tools/make_maro_vrm.mjs'}, scene: 0, scenes: [{nodes: [names.indexOf('Hips')]}], accessors: [], bufferViews: [], meshes: [], materials: [], textures: [], images: [],
		samplers: [{magFilter: 9729, minFilter: 9987}], nodes: bones.map(({name, translation, rotation}, index) => {
			const children = bones.flatMap(({parent}, k) => parent === index ? [k] : [])
			return {name, translation, rotation, ...(children.length && {children})}
		})}
	const file = new VrmFile(json, Buffer.alloc(0))
	const matrices = Float32Array.from(rest.flatMap(({turn: q, place}) => {
		const inverse = back(q)
		return [...[[1, 0, 0], [0, 1, 0], [0, 0, 1]].flatMap(axis => [...turn(inverse, axis), 0]), ...turn(inverse, times(place, -1)), 1]
	}))
	json.skins = [{joints: bones.map((_, k) => k), skeleton: names.indexOf('Hips'), inverseBindMatrices: file.accessor(matrices, 'MAT4', FLOAT)}]
	const materials = new Map, material_of = name => materials.get(name) ?? (() => {
		const index = json.materials.length, image = json.images.push({name: `Maro.Tx.${PICTURES[name]}`, mimeType: 'image/png', bufferView: file.view(pictures[name])}) - 1, texture = json.textures.push({sampler: 0, source: image}) - 1
		json.materials.push({name, doubleSided: true, pbrMetallicRoughness: {baseColorTexture: {index: texture}, metallicFactor: 0, roughnessFactor: 1}, extensions: {VRMC_materials_mtoon: {
			specVersion: '1.0', shadeColorFactor: [.86, .74, .76], shadeMultiplyTexture: {index: texture}, shadingShiftFactor: -.05, shadingToonyFactor: .9, giEqualizationFactor: .9}}})
		materials.set(name, index)
		return index
	})()
	const FACE_MESH = meshes.find(({name}) => name === 'Body')
	for (const mesh of [FACE_MESH, ...Object.keys(WORN).map(name => meshes.find(one => one.name === `Maro.Ms.${name}.VRC`))]) {
		const short = mesh === FACE_MESH ? 'Face' : mesh.name.split('.')[2], {places, four, kept} = worn(mesh, WORN[short] ?? {}, bones), targets = short === 'Face' ? [...new Set(Object.values(FACE))] : []
		const ways = targets.map(name => new Map(mesh.shapes.get(name))), primitives = []
		for (const material of new Set(kept.map(polygon => polygon.material))) {
			const own = new Map, from = [], corners = [], indices = [], corner = one => {
				const key = [one.vertex, ...one.normal.map(x => x.toFixed(4)), ...one.uv].join()
				if (!own.has(key)) own.set(key, from.push(one.vertex) - 1), corners.push(one)
				return own.get(key)
			}
			for (const polygon of kept) if (polygon.material === material) for (let k = 2; k < polygon.corners.length; k++) indices.push(...[0, k - 1, k].map(c => corner(polygon.corners[c])))
			const numbers = (each, of) => Float32Array.from(from.flatMap((v, k) => of(v, k, each))), vertices = numbers(3, v => places[v])
			const position = file.accessor(vertices, 'VEC3', FLOAT, 34962)
			Object.assign(json.accessors[position], extent(vertices))
			const held = [0, 1, 2, 3]
			primitives.push({material: material_of(material), indices: file.accessor(Uint32Array.from(indices), 'SCALAR', WHOLE, 34963), attributes: {
				POSITION: position, NORMAL: file.accessor(numbers(3, (_, k) => corners[k].normal), 'VEC3', FLOAT, 34962), TEXCOORD_0: file.accessor(numbers(2, (_, k) => corners[k].uv), 'VEC2', FLOAT, 34962),
				JOINTS_0: file.accessor(Uint16Array.from(from.flatMap(v => held.map(k => four[v][k]?.[0] ?? 0))), 'VEC4', SHORT, 34962),
				WEIGHTS_0: file.accessor(numbers(4, v => held.map(k => four[v][k]?.[1] ?? 0)), 'VEC4', FLOAT, 34962)},
			...(targets.length && {targets: ways.map(way => {
				const moved = numbers(3, v => way.get(v) ?? [0, 0, 0]), index = file.accessor(moved, 'VEC3', FLOAT, 34962)
				Object.assign(json.accessors[index], extent(moved))
				return {POSITION: index}
			})})})
		}
		json.meshes.push({name: mesh.name, primitives, ...(targets.length && {extras: {targetNames: targets}, weights: targets.map(() => 0)})})
		json.scenes[0].nodes.push(json.nodes.push({name: mesh.name, mesh: json.meshes.length - 1, skin: 0}) - 1)
	}
	json.extensionsUsed = ['VRMC_materials_mtoon']
	const humanoid = Object.fromEntries(Object.entries(HUMANOID).map(([bone, name]) => [bone, file.node(name)]))
	stand_in_t_pose(file, humanoid)
	record(file, 'VRMC_vrm', {
		meta: {name: 'Marocchino', version: '1, with springs and colliders', authors: ['Mohka Noir - Café Mohka'], contactInformation: 'https://twitter.com/MohkaNoir',
			references: ['https://cafemohka.booth.pm/', `https://github.com/${SOURCES.repository}`], licenseUrl: 'https://vrm.dev/licenses/1.0/', otherLicenseUrl: LICENSE,
			thirdPartyLicenses: 'A changed form of Marocchino by Mohka Noir - Café Mohka, Apache License 2.0: made a VRM 1.0 in the T-pose from the FBX, dressed, and given spring bones and colliders.',
			avatarPermission: 'everyone', allowExcessivelyViolentUsage: true, allowExcessivelySexualUsage: true, commercialUsage: 'corporation', allowPoliticalOrReligiousUsage: false, allowAntisocialOrHateUsage: false,
			creditNotation: 'required', allowRedistribution: true, modification: 'allowModificationRedistribution'},
		humanoid: {humanBones: Object.fromEntries(Object.entries(humanoid).map(([bone, index]) => [bone, {node: index}]))},
		expressions: expressions(file, file.node('Body'), FACE), lookAt: look_at(file, humanoid, 10),
	})
	const locks = spread(file, file.node('BackHair'), file.places()[humanoid.head].place, [-70, -35, 0, 35, 70])
	bind(file, [])
	const wanted = [...CHAINS, ...locks.map(start => ({...HAIR, name: json.nodes[start].name, parts: ['head', 'trunk', 'upper_arm']}))]
	end_chains(file, wanted.map(({name}) => file.node(name))).forEach((line, k) => { wanted[k].line = line })
	const places = file.places(), skin = file.surfaces().filter(({material}) => !/Hair|Cow/.test(material)).map(surface => ({places: file.posed(surface, places), bones: surface.bones, weights: surface.weights, indices: surface.indices}))
	const deep = depth_in(skin), hanging = wanted.flatMap(({line}) => line.slice(1).map(index => places[index].place)).filter(p => deep(p) < -.002)
	const {shapes, report} = fit(file, humanoid, skin.map(surface => ({...surface, used: [...new Set(surface.indices)]})), hanging)
	// The author's own way of standing: the arms as the FBX has them.
	const down = ['leftUpperArm', 'rightUpperArm'].map(bone => [humanoid[bone], bones[humanoid[bone]].rotation]), said = hang(file, shapes, wanted, [[], down])
	return {file, bones: humanoid, shapes, report, said, author: {bones, rest}}
}
const extent = numbers => {
	const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity]
	numbers.forEach((x, k) => { min[k % 3] = Math.min(min[k % 3], x), max[k % 3] = Math.max(max[k % 3], x) })
	return {min, max}
}

if (process.argv[1]?.endsWith('make_maro_vrm.mjs')) {
	const {file, shapes, report, said} = make(process.argv[2])
	for (const [part, {median, p05, p95}] of Object.entries(report)) console.log(`${part}: the skin is ${[p05, median, p95].map(x => (1e3 * x).toFixed(1)).join(' / ')} mm outside its colliders (5% / half / 95% of it)`)
	console.log(`${shapes.length} colliders`)
	for (const line of said) console.log(line)
	file.write(process.argv[3])
}
