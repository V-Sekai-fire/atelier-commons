// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// A body in VRM 1.0's spheres and capsules, on its humanoid bones. Which shapes there are, and between which joints they
// lie, follows a human skeleton (LAYOUT); where exactly and how thick is fitted to the avatar's own surface at rest.
import {add, back, cross, dot, long, minus, times, turn, unit} from './vrm_file.mjs'

/* The layout is that of the segments of MS-Human-700 (LNS Group, MuJoCo Menagerie, Apache-2.0), by what its muscles bend
 * around; no number of it is used here. The pelvis is wider than high, with the seat behind it on either side; the trunk
 * is waist, ribs and, over them and moving with the arms, the shoulder girdle; a thigh is thick above and thin below, a
 * shin has its calf in the upper half, an upper arm the ball of the shoulder; a hand is broad and flat.
 * Each shape is [its kind, the bone it hangs on, where it begins]. Kinds: across, from side to side through the middle;
 * upright, in the middle; and side, one on the left and its mirror image on the right.
 * Places: a share of the way between two joints, then an offset in metres, x to the left, y up, z ahead. */
const LAYOUT = {
	trunk: [
		['across', 'hips', ['hips', 'leftUpperLeg', .3, [.05, 0, 0]], .09],
		['across', 'hips', ['hips', 'spine', .5, [.04, 0, .02]], .09],
		['side', 'hips', ['leftUpperLeg', 'leftUpperLeg', 0, [-.02, 0, -.05]], ['leftUpperLeg', 'leftUpperLeg', 0, [-.02, -.05, -.05]], .07],
		['across', 'spine', ['spine', 'chest', .5, [.04, 0, 0]], .08],
		['across', 'chest', ['chest', 'neck', .2, [.05, 0, 0]], .08],
		['across', 'chest', ['chest', 'neck', .65, [.05, 0, 0]], .08],
		['side', 'chest', ['chest', 'neck', .35, [.06, 0, .06]], ['chest', 'neck', .4, [.05, 0, .08]], .05],
		['side', 'leftShoulder', ['leftShoulder', 'leftUpperArm', .1, [0, 0, -.02]], ['leftShoulder', 'leftUpperArm', .9, [0, 0, 0]], .045],
		['upright', 'neck', ['neck', 'head', 0, [0, 0, 0]], ['neck', 'head', 1, [0, 0, 0]], .045],
	],
	head: [
		['across', 'head', ['head', 'leftEye', 1, [-.02, .05, -.02]], .09],
		['across', 'head', ['head', 'leftEye', .8, [-.02, 0, -.08]], .08],
		['side', 'head', ['head', 'leftEye', .4, [0, 0, 0]], ['head', 'leftEye', .2, [-.02, -.01, .02]], .04],
		['across', 'head', ['head', 'leftEye', .5, [-.03, 0, .02]], .06],
		['side', 'head', ['head', 'leftEye', 1, [.02, .04, -.03]], ['head', 'leftEye', 1, [.02, -.01, -.06]], .05],
		['side', 'head', ['head', 'leftEye', .9, [.01, 0, -.02]], ['head', 'leftEye', .6, [0, 0, 0]], .035],
	],
	thigh: [
		['side', 'leftUpperLeg', ['leftUpperLeg', 'leftLowerLeg', .05, [0, 0, 0]], ['leftUpperLeg', 'leftLowerLeg', .4, [0, 0, 0]], .08],
		['side', 'leftUpperLeg', ['leftUpperLeg', 'leftLowerLeg', .45, [0, 0, 0]], ['leftUpperLeg', 'leftLowerLeg', .97, [0, 0, 0]], .055],
	],
	shin: [
		['side', 'leftLowerLeg', ['leftLowerLeg', 'leftFoot', .05, [0, 0, 0]], ['leftLowerLeg', 'leftFoot', .4, [0, 0, -.01]], .05],
		['side', 'leftLowerLeg', ['leftLowerLeg', 'leftFoot', .5, [0, 0, 0]], ['leftLowerLeg', 'leftFoot', .95, [0, 0, 0]], .035],
	],
	upper_arm: [
		['side', 'leftUpperArm', ['leftUpperArm', 'leftLowerArm', 0, [0, 0, 0]], ['leftUpperArm', 'leftLowerArm', .2, [0, 0, 0]], .05],
		['side', 'leftUpperArm', ['leftUpperArm', 'leftLowerArm', .3, [0, 0, 0]], ['leftUpperArm', 'leftLowerArm', .95, [0, 0, 0]], .035],
	],
	forearm: [['side', 'leftLowerArm', ['leftLowerArm', 'leftHand', .05, [0, 0, 0]], ['leftLowerArm', 'leftHand', .95, [0, 0, 0]], .03]],
	hand: [
		['side', 'leftHand', ['leftHand', 'leftMiddleProximal', .2, [0, 0, .02]], ['leftHand', 'leftMiddleProximal', 1.2, [0, 0, .02]], .02],
		['side', 'leftHand', ['leftHand', 'leftMiddleProximal', .2, [0, 0, -.02]], ['leftHand', 'leftMiddleProximal', 1.2, [0, 0, -.02]], .02],
	],
}
// Which bones' skin each part is fitted to; what hangs under none of them, a breast or a finger, is its parent's.
const SKIN = {
	trunk: ['hips', 'spine', 'chest', 'upperChest', 'neck', 'leftShoulder', 'rightShoulder'], head: ['head'], thigh: ['leftUpperLeg', 'rightUpperLeg'],
	shin: ['leftLowerLeg', 'rightLowerLeg'], upper_arm: ['leftUpperArm', 'rightUpperArm'], forearm: ['leftLowerArm', 'rightLowerArm'], hand: ['leftHand', 'rightHand'],
}
const LEAST = .008

// How far p is outside the capsule from a to b.
export function apart(p, a, b, radius) {
	const x = b[0] - a[0], y = b[1] - a[1], z = b[2] - a[2], u = p[0] - a[0], v = p[1] - a[1], w = p[2] - a[2], size = x * x + y * y + z * z
	const share = size > 0 ? Math.min(1, Math.max(0, (u * x + v * y + w * z) / size)) : 0
	return Math.sqrt((u - share * x) ** 2 + (v - share * y) ** 2 + (w - share * z) ** 2) - radius
}

// The outermost of the points, by direction from the line between the two joints that a part lies along.
function outermost(points, from, to, along, around) {
	const axis = unit(minus(to, from)), size = long(minus(to, from)), one = unit(cross(axis, Math.abs(axis[0]) < .9 ? [1, 0, 0] : [0, 0, 1])), other = cross(axis, one), best = new Map
	for (const p of points) {
		const r = minus(p, from), out = [dot(r, one), dot(r, other)]
		const key = `${Math.floor(dot(r, axis) / size * along)} ${Math.floor((Math.atan2(out[1], out[0]) / Math.PI + 1) / 2 * around)}`
		if (!(long(out) <= best.get(key)?.[0])) best.set(key, [long(out), p])
	}
	return [...best.values()].map(([, p]) => p)
}

/* A surface to ask how deep a place is in it, positive inside. Farther than `cell` from all of it that is `cell` inside
 * and -Infinity outside. `ask.triangle` is the nearest one, or -1 when it is that far. A place is inside when more than half of all round it is the back of the surface (its winding number):
 * the side of the nearest triangle would call the place behind a collar or a bow the inside of the body. */
export function depth_in(pieces, cell = .03) {
	const cells = new Map, size = pieces.reduce((sum, {indices}) => sum + indices.length, 0), corner = new Float64Array(3 * size), blocks = new Map
	const key = (x, y, z) => ((x + 512) * 1024 + y + 512) * 1024 + z + 512
	let triangle = 0
	for (const {places, indices} of pieces) for (let t = 0; t < indices.length; t += 3, triangle++) {
		const at = 9 * triangle
		for (let k = 0; k < 9; k++) corner[at + k] = places[3 * indices[t + (k / 3 | 0)] + k % 3]
		const ux = corner[at + 3] - corner[at], uy = corner[at + 4] - corner[at + 1], uz = corner[at + 5] - corner[at + 2]
		const vx = corner[at + 6] - corner[at], vy = corner[at + 7] - corner[at + 1], vz = corner[at + 8] - corner[at + 2]
		const nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx, long_n = Math.sqrt(nx * nx + ny * ny + nz * nz)
		if (!long_n) continue
		// Far triangles count together, block by block: their areas' sum at their middle.
		const cx = (corner[at] + corner[at + 3] + corner[at + 6]) / 3, cy = (corner[at + 1] + corner[at + 4] + corner[at + 7]) / 3, cz = (corner[at + 2] + corner[at + 5] + corner[at + 8]) / 3
		const home = key(Math.floor(cx / BLOCK), Math.floor(cy / BLOCK), Math.floor(cz / BLOCK)), block = blocks.get(home) ?? blocks.set(home, {area: 0, x: 0, y: 0, z: 0, nx: 0, ny: 0, nz: 0, triangles: []}).get(home)
		block.area += long_n, block.x += cx * long_n, block.y += cy * long_n, block.z += cz * long_n, block.nx += nx / 2, block.ny += ny / 2, block.nz += nz / 2, block.triangles.push(triangle)
		const low = [0, 0, 0], high = [0, 0, 0]
		for (let c = 0; c < 3; c++) {
			low[c] = Math.floor(Math.min(corner[at + c], corner[at + 3 + c], corner[at + 6 + c]) / cell)
			high[c] = Math.floor(Math.max(corner[at + c], corner[at + 3 + c], corner[at + 6 + c]) / cell)
		}
		for (let x = low[0]; x <= high[0]; x++) for (let y = low[1]; y <= high[1]; y++) for (let z = low[2]; z <= high[2]; z++) {
			const list = cells.get(key(x, y, z))
			list ? list.push(triangle) : cells.set(key(x, y, z), [triangle])
		}
	}
	const settle = list => { for (const block of list) block.x /= block.area, block.y /= block.area, block.z /= block.area }
	const wide = new Map
	for (const block of blocks.values()) {
		const at = key(...[block.x, block.y, block.z].map(v => Math.floor(v / block.area / BLOCK / 4))), holds = wide.get(at) ?? wide.set(at, {area: 0, x: 0, y: 0, z: 0, nx: 0, ny: 0, nz: 0, blocks: []}).get(at)
		for (const k of ['area', 'x', 'y', 'z', 'nx', 'ny', 'nz']) holds[k] += block[k]
		holds.blocks.push(block)
	}
	const all = [...wide.values()]
	settle(all), settle(blocks.values())
	const inside = (px, py, pz) => {
		let angle = 0
		const from_afar = (block, reach) => {
			const dx = block.x - px, dy = block.y - py, dz = block.z - pz, far = dx * dx + dy * dy + dz * dz
			if (far > reach * reach) angle += (dx * block.nx + dy * block.ny + dz * block.nz) / (far * Math.sqrt(far))
			return far > reach * reach
		}
		for (let a = 0; a < all.length; a++) if (!from_afar(all[a], 10 * BLOCK)) {
			const {blocks: near} = all[a]
			for (let b = 0; b < near.length; b++) if (!from_afar(near[b], 2 * BLOCK)) {
				const {triangles} = near[b]
				for (let t = 0; t < triangles.length; t++) angle += solid(corner, 9 * triangles[t], px, py, pz)
			}
		}
		return angle > 2 * Math.PI
	}
	const ask = p => {
		const px = p[0], py = p[1], pz = p[2], i = Math.floor(px / cell), j = Math.floor(py / cell), k = Math.floor(pz / cell)
		let best = cell * cell
		ask.triangle = -1
		const fx = px - i * cell, fy = py - j * cell, fz = pz - k * cell
		// Its own cell first, then those round it that are not farther than what was found.
		for (let round = 0; round < 27; round++) {
			const x = STEP[round % 3], y = STEP[(round / 3 | 0) % 3], z = STEP[round / 9 | 0]
			const gx = x ? x > 0 ? cell - fx : fx : 0, gy = y ? y > 0 ? cell - fy : fy : 0, gz = z ? z > 0 ? cell - fz : fz : 0
			if (gx * gx + gy * gy + gz * gz > best + 1e-12) continue
			const list = cells.get(key(i + x, j + y, k + z))
			if (list) for (const index of list) {
				const off = nearest(corner, 9 * index, px, py, pz), far = off[0] * off[0] + off[1] * off[1] + off[2] * off[2]
				if (far < best) best = far, ask.triangle = index
			}
		}
		if (ask.triangle < 0) return inside(px, py, pz) ? cell : -Infinity
		return (inside(px, py, pz) ? 1 : -1) * Math.sqrt(best)
	}
	return ask
}
const STEP = [0, -1, 1], BLOCK = .04
// The solid angle of a triangle, positive where its back is seen.
function solid(q, at, px, py, pz) {
	const ax = q[at] - px, ay = q[at + 1] - py, az = q[at + 2] - pz, bx = q[at + 3] - px, by = q[at + 4] - py, bz = q[at + 5] - pz, cx = q[at + 6] - px, cy = q[at + 7] - py, cz = q[at + 8] - pz
	const a = Math.sqrt(ax * ax + ay * ay + az * az), b = Math.sqrt(bx * bx + by * by + bz * bz), c = Math.sqrt(cx * cx + cy * cy + cz * cz)
	return 2 * Math.atan2(ax * (by * cz - bz * cy) + ay * (bz * cx - bx * cz) + az * (bx * cy - by * cx),
		a * b * c + (ax * bx + ay * by + az * bz) * c + (bx * cx + by * cy + bz * cz) * a + (cx * ax + cy * ay + cz * az) * b)
}
// From the nearest place of a triangle to a point; the same array each time.
const OFF = new Float64Array(3)
function nearest(q, at, px, py, pz) {
	const ax = px - q[at], ay = py - q[at + 1], az = pz - q[at + 2]
	const ux = q[at + 3] - q[at], uy = q[at + 4] - q[at + 1], uz = q[at + 5] - q[at + 2], vx = q[at + 6] - q[at], vy = q[at + 7] - q[at + 1], vz = q[at + 8] - q[at + 2]
	const uu = ux * ux + uy * uy + uz * uz, uv = ux * vx + uy * vy + uz * vz, vv = vx * vx + vy * vy + vz * vz
	const d1 = ux * ax + uy * ay + uz * az, d2 = vx * ax + vy * ay + vz * az, d3 = d1 - uu, d4 = d2 - uv, d5 = d1 - uv, d6 = d2 - vv
	const va = d3 * d6 - d5 * d4, vb = d5 * d2 - d1 * d6, vc = d1 * d4 - d3 * d2
	let s = 0, t = 0
	if (d1 <= 0 && d2 <= 0) s = t = 0
	else if (d3 >= 0 && d4 <= d3) s = 1
	else if (vc <= 0 && d1 >= 0 && d3 <= 0) s = d1 / (d1 - d3)
	else if (d6 >= 0 && d5 <= d6) t = 1
	else if (vb <= 0 && d2 >= 0 && d6 <= 0) t = d2 / (d2 - d6)
	else if (va <= 0 && d4 >= d3 && d5 >= d6) t = (d4 - d3) / (d4 - d3 + d5 - d6), s = 1 - t
	else s = vb / (va + vb + vc), t = vc / (va + vb + vc)
	OFF[0] = ax - s * ux - t * vx, OFF[1] = ay - s * uy - t * vy, OFF[2] = az - s * uz - t * vz
	return OFF
}

// How much of a collider's fit is given up so that what hangs at rest hangs outside it.
const ROOM = .004

// Fits every part to `skin`, the surfaces that hair and cloth must stay out of, as [{places, bones, weights}] at rest.
// `hanging` are places that no shape may cover. Gives the shapes, with their places in the model, and for each part how far the skin and they differ, in metres.
export function fit(file, bones, skin, hanging = []) {
	const places = file.places(), parents = file.parents(), humanoid = new Map(Object.entries(bones).map(([bone, node]) => [node, bone])), of = new Map
	const holder = node => {
		if (!of.has(node)) of.set(node, humanoid.has(node) && !/Thumb|Index|Middle|Ring|Little|Toes|Eye/.test(humanoid.get(node)) ? humanoid.get(node) : parents[node] < 0 ? '' : holder(parents[node]))
		return of.get(node)
	}
	const points = {}
	for (const {places: at, bones: held, weights, used} of skin) for (const v of used) {
		let best = 4 * v
		for (let k = best; k < 4 * v + 4; k++) if (weights[k] > weights[best]) best = k
		// Both halves of a body are taken for one: the fit is the same on the left and on the right.
		;(points[holder(held[best])] ??= []).push([Math.abs(at[3 * v]), at[3 * v + 1], at[3 * v + 2]])
	}
	const joint = name => places[bones[name]].place
	const begin = ([from, to, share, offset]) => add(add(joint(from), times(minus(joint(to), joint(from)), share)), offset)
	const shapes = [], report = {}, near = hanging.map(([x, y, z]) => [Math.abs(x), y, z])
	for (const [part, layout] of Object.entries(LAYOUT)) {
		const all = SKIN[part].flatMap(bone => points[bone] ?? [])
		const ends = {trunk: ['hips', 'neck'], head: ['head', 'head'], thigh: ['leftUpperLeg', 'leftLowerLeg'], shin: ['leftLowerLeg', 'leftFoot'],
			upper_arm: ['leftUpperArm', 'leftLowerArm'], forearm: ['leftLowerArm', 'leftHand'], hand: ['leftHand', 'leftMiddleProximal']}[part]
		const to = part === 'head' ? add(joint('head'), [0, .1, 0]) : joint(ends[1])
		const outer = outermost(all, joint(ends[0]), to, part === 'trunk' ? 24 : 12, 32)
			.filter(p => shapes.every(({from, to, radius}) => apart(p, from, to, radius) > 0))
		const limb = !['trunk', 'head'].includes(part), size = long(minus(to, joint(ends[0]))), axis = unit(minus(to, joint(ends[0])))
		const numbers = layout.flatMap(([kind, , a, b, r]) => {
			if (kind === 'across') return [...begin(a), b]
			return kind === 'upright' ? [begin(a)[1], begin(a)[2], begin(b)[1], begin(b)[2], r] : [...begin(a), ...begin(b), r]
		})
		const build = n => {
			let at = 0
			return layout.map(([kind]) => {
				const q = n.slice(at, at += {across: 4, upright: 5, side: 7}[kind])
				if (kind === 'across') return [[-q[0], q[1], q[2]], [q[0], q[1], q[2]], Math.max(q[3], LEAST)]
				if (kind === 'upright') return [[0, q[0], q[1]], [0, q[2], q[3]], Math.max(q[4], LEAST)]
				return [q.slice(0, 3), q.slice(3, 6), Math.max(q[6], LEAST)]
			})
		}
		// The farthest differences count most, but not a loose frill's: past 25 mm a point pulls no harder.
		const cost = n => {
			const made = build(n)
			let sum = 0
			for (const p of outer) {
				let least = Infinity
				for (const [a, b, r] of made) least = Math.min(least, apart(p, a, b, r))
				sum += Math.min(Math.abs(least) / .025, 1) ** 3
			}
			sum /= outer.length
			for (const p of near) for (const [a, b, r] of made) sum += (Math.max(0, ROOM - apart(p, a, b, r)) / .01) ** 2 / near.length
			// A limb's shapes end at its joints: one that ran on would stand out when the joint bends.
			if (limb) for (const [a, b] of made) for (const end of [a, b]) {
				const along = dot(minus(end, joint(ends[0])), axis)
				sum += (Math.max(0, -along, along - size * (part === 'hand' ? 1.3 : 1)) / .01) ** 2
			}
			return sum
		}
		// Each number in turn, by steps that shrink: slow, and the same on every machine.
		let step = .016, best = cost(numbers)
		while (step > .0002) {
			let better = false
			for (let k = 0; k < numbers.length; k++) for (const way of [step, -step]) {
				numbers[k] += way
				const now = cost(numbers)
				if (now < best - 1e-9) best = now, better = true
				else numbers[k] -= way
			}
			if (!better) step /= 2
		}
		const made = build(numbers), off = outer.map(p => Math.min(...made.map(([a, b, r]) => apart(p, a, b, r)))).sort((a, b) => a - b), share = s => off[Math.min(off.length - 1, Math.floor(s * off.length))]
		report[part] = {points: outer.length, deepest: off[0], p05: share(.05), median: share(.5), p95: share(.95), farthest: off.at(-1)}
		made.forEach(([a, b, radius], k) => {
			const [kind, bone] = layout[k]
			const put = (named, from, to) => {
				const pose = places[bones[named]], into = p => turn(back(pose.turn), minus(p, pose.place))
				shapes.push({part, bone: named, node: bones[named], from, to, radius, offset: into(from), tail: into(to), sphere: long(minus(to, from)) < .002})
			}
			put(bone, a, b)
			if (kind === 'side') put(bone.replace('left', 'right'), [-a[0], a[1], a[2]], [-b[0], b[1], b[2]])
		})
	}
	return {shapes, report}
}
