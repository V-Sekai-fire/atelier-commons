// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Draws a VRM 1.0 on the processor, with its springs at work: for looking at a pose that check_springs.mjs only measures.
// Textures and one light, none of the client's shaders, so it says nothing about materials. It needs ffmpeg.
//   node tools/view.mjs REPLAY FILE.vrm OUT.png SIZE [tint=MATERIAL] SHOT...
// REPLAY is spring_chains_replay, SIZE a picture's side. A SHOT is WALK@SECONDS@DEGREES@HEIGHT@METRES@AIM: WALK is script
// (check_springs' person at 4 m/s), walk (engine_walk.json) or rest; DEGREES go round her from her front; HEIGHT is the
// eye's, METRES its distance, and AIM is body, hips or head, where HEIGHT counts from the head. A tint makes a material red.
import {execFileSync} from 'node:child_process'
import {VrmFile, cross, dot, long, minus, unit} from './vrm_file.mjs'
import {engine_walk, person, play, seconds_of} from './check_springs.mjs'

const RATE = 72, FINER = 2, TEXELS = 1024, COLUMNS = 4, HALF_ANGLE = 17 * Math.PI / 180, NEAREST = .02, BEHIND = 150, RED = [230, 40, 40]
const [, , replay, path, out, side, ...rest] = process.argv, tint = rest.find(word => word.startsWith('tint='))?.slice(5), shots = rest.filter(word => !word.startsWith('tint='))
const size = +side, wide = size * FINER, file = VrmFile.read(path), {json} = file
const humanoid = Object.fromEntries(Object.entries(json.extensions.VRMC_vrm.humanoid.humanBones).map(([bone, {node}]) => [bone, node]))
const ffmpeg = (input, ...words) => execFileSync('ffmpeg', ['-v', 'error', '-y', ...words], {input, maxBuffer: 1 << 30})
const textures = json.images.map(({bufferView}) => {
	const {byteOffset = 0, byteLength} = json.bufferViews[bufferView]
	return ffmpeg(file.binary.subarray(byteOffset, byteOffset + byteLength), '-i', '-', '-vf', `scale=${TEXELS}:${TEXELS}`, '-pix_fmt', 'rgba', '-f', 'rawvideo', '-')
})
const surfaces = file.surfaces().map(surface => {
	const {alphaMode = 'OPAQUE', pbrMetallicRoughness} = json.materials[surface.primitive.material]
	return {...surface, uv: file.numbers(surface.primitive.attributes.TEXCOORD_0), opaque: alphaMode === 'OPAQUE', texture: textures[json.textures[pbrMetallicRoughness.baseColorTexture.index].source]}
})
const walks = {}, places_at = (walk, seconds) => {
	if (walk === 'rest') return file.places()
	const recorded = walk === 'walk' ? engine_walk() : {at: person(4), seconds: seconds_of(4)}
	return (walks[walk] ??= play(replay, file, humanoid, recorded.at, RATE, recorded.seconds)).at(seconds)
}
const facing = ([x, y, z, w]) => Math.atan2(2 * (x * z + w * y), 1 - 2 * (x * x + y * y))

function draw(shot) {
	const [walk, seconds, degrees, height, metres, aim = 'body'] = shot.split('@'), places = places_at(walk, +seconds), hips = places[humanoid.hips]
	const middle = places[aim === 'head' ? humanoid.head : humanoid.hips].place, round = degrees * Math.PI / 180 + facing(hips.turn) - facing(file.places()[humanoid.hips].turn)
	const eye = [middle[0] + Math.sin(round) * metres, +height + (aim === 'head' ? middle[1] : 0), middle[2] + Math.cos(round) * metres]
	const target = [middle[0], {head: middle[1] + .03, hips: middle[1] - .12, body: .85}[aim], middle[2]]
	const towards = unit(minus(eye, target)), right = unit(cross([0, 1, 0], towards)), up = cross(towards, right), focal = wide / 2 / Math.tan(HALF_ANGLE)
	const light = [towards[0] * .5 + right[0] * .4, .6, towards[2] * .5 + right[2] * .4]
	const depth = new Float32Array(wide * wide).fill(Infinity), colours = new Uint8Array(3 * wide * wide).fill(BEHIND)
	for (const surface of surfaces) {
		const placed = file.posed(surface, places), {indices, uv, texture, opaque} = surface, seen = new Float64Array(placed.length), normals = new Map
		for (let v = 0; v < placed.length; v += 3) {
			const off = [placed[v] - eye[0], placed[v + 1] - eye[1], placed[v + 2] - eye[2]], far = -dot(off, towards)
			seen[v] = wide / 2 + focal * dot(off, right) / far, seen[v + 1] = wide / 2 - focal * dot(off, up) / far, seen[v + 2] = far
		}
		// Smooth over the seams of the texture, where a place is in the file more than once.
		const key = v => [0, 1, 2].map(c => Math.round(placed[v + c] * 2e4)).join(), corners = i => [0, 1, 2].map(k => 3 * indices[i + k])
		for (let i = 0; i < indices.length; i += 3) {
			const [a, b, c] = corners(i), p = v => [placed[v], placed[v + 1], placed[v + 2]], normal = cross(minus(p(b), p(a)), minus(p(c), p(a)))
			for (const v of [a, b, c]) {
				const sum = normals.get(key(v)) ?? normals.set(key(v), [0, 0, 0]).get(key(v))
				for (let k = 0; k < 3; k++) sum[k] += normal[k]
			}
		}
		for (let i = 0; i < indices.length; i += 3) {
			const [a, b, c] = corners(i), three = [a, b, c]
			if (three.some(v => seen[v + 2] < NEAREST)) continue
			const area = (seen[b] - seen[a]) * (seen[c + 1] - seen[a + 1]) - (seen[b + 1] - seen[a + 1]) * (seen[c] - seen[a])
			if (!area) continue
			const lit = three.map(v => dot(normals.get(key(v)), light) / (long(normals.get(key(v))) || 1) * (area < 0 ? 1 : -1))
			const [x0, y0] = [0, 1].map(k => Math.max(0, Math.floor(Math.min(...three.map(v => seen[v + k]))))), [x1, y1] = [0, 1].map(k => Math.min(wide - 1, Math.ceil(Math.max(...three.map(v => seen[v + k])))))
			for (let py = y0; py <= y1; py++) for (let px = x0; px <= x1; px++) {
				const x = px + .5, y = py + .5
				const wa = ((seen[b] - x) * (seen[c + 1] - y) - (seen[b + 1] - y) * (seen[c] - x)) / area, wb = ((seen[c] - x) * (seen[a + 1] - y) - (seen[c + 1] - y) * (seen[a] - x)) / area, wc = 1 - wa - wb
				if (wa < 0 || wb < 0 || wc < 0) continue
				const pa = wa / seen[a + 2], pb = wb / seen[b + 2], pc = wc / seen[c + 2], far = 1 / (pa + pb + pc), at = py * wide + px
				if (far >= depth[at]) continue
				const texel = k => {
					const share = (pa * uv[2 * a / 3 + k] + pb * uv[2 * b / 3 + k] + pc * uv[2 * c / 3 + k]) * far
					return Math.min(TEXELS - 1, Math.floor((share - Math.floor(share)) * TEXELS))
				}
				const from = 4 * (texel(1) * TEXELS + texel(0))
				if (!opaque && texture[from + 3] < 128) continue
				depth[at] = far
				const bright = .72 + .28 * Math.min(1, Math.max(0, (wa * lit[0] + wb * lit[1] + wc * lit[2] - .05) * 3))
				for (let k = 0; k < 3; k++) colours[3 * at + k] = (surface.material === tint ? RED[k] : texture[from + k]) * bright
			}
		}
	}
	return colours
}

const columns = Math.min(shots.length, COLUMNS), rows = Math.ceil(shots.length / columns), sheet = Buffer.alloc(3 * size * columns * size * rows)
shots.forEach((shot, n) => {
	const drawn = draw(shot), left = n % columns * size, top = Math.floor(n / columns) * size
	for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) for (let k = 0; k < 3; k++) {
		let sum = 0
		for (let i = 0; i < FINER; i++) for (let j = 0; j < FINER; j++) sum += drawn[3 * ((y * FINER + i) * wide + x * FINER + j) + k]
		sheet[3 * ((top + y) * size * columns + left + x) + k] = sum / FINER ** 2
	}
})
ffmpeg(sheet, '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', `${size * columns}x${size * rows}`, '-i', '-', out)
