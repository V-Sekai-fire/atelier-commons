// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Gives a VRM 1.0 its spring bones and colliders by the standard (VRMC_springBone 1.0), and a skirt its skin weights.
import {add, after, back, dot, long, minus, times, turn, unit} from './vrm_file.mjs'
import {apart} from './body_colliders.mjs'
import {record} from './vrm_one.mjs'

// A joint's end keeps this far from every collider at rest, so that nothing is pushed while a person stands.
const CLEAR = .001
// The client's own way of going, in metres a second: no chain leans more than it may while a person goes on at it.
const FASTEST = 4

/* How stiff a chain must be to lean by no more than `degrees` in all while its wearer goes on at `speed`. Each joint leans
 * by the drag's share of the way of one step over the pull back in it, against the joint before it, so that the
 * leans of a chain add up. */
export const stiff_enough = (drag, joints, degrees, speed) => drag * speed / Math.tan(degrees / joints * Math.PI / 180)

const node = (file, name, parent, translation) => {
	const index = file.json.nodes.push({name, translation}) - 1
	;(file.json.nodes[parent].children ??= []).push(index)
	return index
}
export const from_root = (file, start) => {
	const out = []
	for (let at = start; at !== undefined; at = file.json.nodes[at].children?.[0]) out.push(at)
	return out
}

// Chains halfway between those that follow each other round the waist, for a skirt with too few of its own.
export function between(file, chains) {
	const places = file.places()
	return chains.flatMap((chain, k) => {
		const next = chains[(k + 1) % chains.length], nodes = from_root(file, chain).map((at, j) => [at, from_root(file, next)[j]])
		let parent = file.parents()[chain], holds = places[parent]
		const made = nodes.map(([a, b], j) => {
			const half = times(add(places[a].place, places[b].place), .5), flat = p => Math.hypot(p[0], p[2])
			// On the round of the waist, not on the straight line between two of its places.
			const out = (flat(places[a].place) + flat(places[b].place)) / 2 / flat(half), place = [half[0] * out, half[1], half[2] * out]
			const index = node(file, `${file.json.nodes[chain].name}+${file.json.nodes[next].name}${j ? '.00' + j : ''}`, parent, turn(back(holds.turn), minus(place, holds.place)))
			parent = index, holds = {turn: holds.turn, place}
			return index
		})
		for (const {joints} of file.json.skins) joints.push(...made)
		return [chain, made[0]]
	})
}

/* Hangs what goes with one chain on several: copies of it, turned round the upright line through `middle` by `angles`
 * (degrees, rising, 0 among them for the chain itself) and as far out as what they carry. Wide hair on one chain cannot
 * lie on two shoulders. Each vertex goes with the two chains it is between, as much as it went with the one. */
export function spread(file, chain, middle, angles) {
	const line = from_root(file, chain), places = file.places(), parents = file.parents(), about = a => [0, Math.sin(a / 2), 0, Math.cos(a / 2)], RAD = Math.PI / 180
	const [x, , z] = minus(places[chain].place, middle), ahead = Math.atan2(x, z), angle = p => ((Math.atan2(p[0] - middle[0], p[2] - middle[2]) - ahead + 3 * Math.PI) % (2 * Math.PI) - Math.PI) / RAD
	const held = file.surfaces().map(surface => ({surface, at: new Map([...new Set(surface.indices)].flatMap(v => {
		const w = [0, 1, 2, 3].reduce((sum, k) => sum + (line.includes(surface.bones[4 * v + k]) ? surface.weights[4 * v + k] : 0), 0)
		return w ? [[v, angle([...surface.places.subarray(3 * v, 3 * v + 3)])]] : []
	}))})).filter(({at}) => at.size)
	const outward = p => Math.hypot(p[0] - middle[0], p[2] - middle[2]), carried = held.flatMap(({surface, at}) => [...at].map(([v, a]) => ({a, y: surface.places[3 * v + 1], out: outward(surface.places.subarray(3 * v, 3 * v + 3))})))
	const out_at = (a, y) => {
		const near = carried.map(one => [((one.a - a) / 10) ** 2 + ((one.y - y) / .03) ** 2, one.out]).sort((p, q) => p[0] - q[0]).slice(0, 12)
		return near.reduce((sum, [, out]) => sum + out, 0) / near.length
	}
	const lines = angles.map(a => {
		if (!a) return line
		let parent = parents[chain], holds = places[parent]
		return line.map((index, j) => {
			const from = places[index], turned = about(a * RAD), own = turn(turned, minus(from.place, middle)), size = Math.hypot(own[0], own[2]), grown = size && out_at(a, from.place[1]) / out_at(0, from.place[1])
			const place = add(middle, [own[0] * grown, own[1], own[2] * grown]), faced = after(turned, from.turn)
			const made = node(file, `${file.json.nodes[index].name}_${a < 0 ? 'R' : 'L'}${Math.abs(a)}`, parent, turn(back(holds.turn), minus(place, holds.place)))
			file.json.nodes[made].rotation = after(back(holds.turn), faced)
			parent = made, holds = {turn: faced, place}
			for (const {joints} of file.json.skins) joints.push(made)
			return made
		})
	})
	for (const {surface, at} of held) {
		const {JOINTS_0, WEIGHTS_0} = surface.primitive.attributes, {joints} = file.json.skins[surface.skin], slots = Uint16Array.from(file.numbers(JOINTS_0)), weights = file.numbers(WEIGHTS_0)
		for (const [v, a] of at) {
			const next = angles.findIndex(other => other > a), k = next < 0 ? angles.length - 1 : Math.max(1, next), share = Math.min(1, Math.max(0, (a - angles[k - 1]) / (angles[k] - angles[k - 1]))), found = new Map
			for (let i = 4 * v; i < 4 * v + 4; i++) {
				const j = line.indexOf(joints[slots[i]])
				for (const [index, w] of j < 0 ? [[joints[slots[i]], 1]] : [[lines[k - 1][j], 1 - share], [lines[k][j], share]]) if (w * weights[i]) found.set(index, (found.get(index) ?? 0) + w * weights[i])
			}
			const four = [...found].sort((p, q) => q[1] - p[1]).slice(0, 4), all = four.reduce((sum, [, w]) => sum + w, 0)
			for (let i = 0; i < 4; i++) slots[4 * v + i] = four[i] ? joints.indexOf(four[i][0]) : 0, weights[4 * v + i] = (four[i]?.[1] ?? 0) / all
		}
		file.replace(JOINTS_0, slots), file.replace(WEIGHTS_0, weights)
	}
	return lines.map(([start]) => start)
}

/* Has the skirt ride on the thighs: what carries each chain turns by a share of either thigh's own turn, by the standard
 * (VRMC_node_constraint 1.0). Colliders alone push the chains off to both sides of a raised thigh, and the cloth between
 * them goes through it. `share(round)` is that of the left thigh by the place round the waist: 0 ahead, a quarter turn at
 * the left side. */
export function ride(file, chains, thighs, share) {
	const places = file.places(), parents = file.parents()
	for (const chain of chains) {
		const holder = file.json.nodes[parents[chain]], own = file.json.nodes[chain], {place} = places[chain], round = Math.atan2(place[0], place[2] - places[parents[chain]].place[2])
		if ([places[chain].turn, ...thighs.map(thigh => places[thigh].turn)].some(q => Math.abs(q[3]) < 1 - 1e-9)) throw Error('A thigh or a chain of the skirt is turned at rest')
		holder.children.splice(holder.children.indexOf(chain), 1)
		let parent = parents[chain]
		for (const [k, source] of thighs.entries()) {
			const weight = +share(k ? -round : round).toFixed(4)
			parent = node(file, `${own.name}_${'LR'[k]}`, parent, k ? [0, 0, 0] : own.translation)
			if (weight > 0) file.json.nodes[parent].extensions = {VRMC_node_constraint: {specVersion: '1.0', constraint: {rotation: {source, weight}}}}
		}
		file.json.nodes[parent].children = [chain], own.translation = [0, 0, 0]
	}
	file.json.extensionsUsed = [...new Set([...file.json.extensionsUsed ?? [], 'VRMC_node_constraint'])]
}

// Splits every bone of the chains in `parts`: colliders meet the ends of bones only, so that a long one lets a thigh through.
export function divide(file, chains, parts) {
	for (const chain of chains) {
		const line = from_root(file, chain)
		for (let j = 0; j + 1 < line.length; j++) {
			const next = file.json.nodes[line[j + 1]], step = times(next.translation, 1 / parts), holds = file.json.nodes[line[j]]
			if (long(minus(next.rotation ?? [0, 0, 0, 1], [0, 0, 0, 1])) > 1e-6) throw Error(`${next.name} is turned at rest`)
			holds.children.splice(holds.children.indexOf(line[j + 1]), 1)
			let parent = line[j]
			for (let k = 1; k < parts; k++) {
				parent = node(file, `${holds.name}_${k}`, parent, step)
				for (const {joints} of file.json.skins) joints.push(parent)
			}
			;(file.json.nodes[parent].children ??= []).push(line[j + 1]), next.translation = step
		}
	}
}

/* Puts the joints of a skirt's chains onto its cloth, where they turn it and where colliders meet them: at their own
 * height and place round the waist, as far out as the cloth is there. For bones that carried no skin before. */
export function onto_cloth(file, chains, surface, is_skirt) {
	const places = file.places(), cloth = [...new Set(surface.indices)].filter(is_skirt).map(v => [...surface.places.subarray(3 * v, 3 * v + 3)])
	const low = Math.min(...cloth.map(p => p[1])), middle = [0, 1, 2].map(c => cloth.reduce((sum, p) => sum + p[c], 0) / cloth.length), out = p => [p[0] - middle[0], p[2] - middle[2]]
	for (const chain of chains) for (const index of from_root(file, chain)) {
		const {place, turn: turned} = places[index], [x, z] = out(place), size = Math.hypot(x, z)
		// The nearest of the cloth by angle and height, a turn of a tenth counting like 25 mm.
		const near = cloth.map(p => {
			const [a, b] = out(p), far = Math.hypot(a, b)
			return [((p[1] - Math.max(place[1], low)) / .025) ** 2 + ((Math.atan2(a, b) - Math.atan2(x, z) + 3 * Math.PI) % (2 * Math.PI) - Math.PI) ** 2 * 100, far]
		}).sort((a, b) => a[0] - b[0]).slice(0, 6), far = near.reduce((sum, [, r]) => sum + r, 0) / near.length
		places[index] = {turn: turned, place: [middle[0] + x / size * far, Math.max(place[1], low), middle[2] + z / size * far]}
	}
	const parents = file.parents()
	for (const chain of chains) for (const index of from_root(file, chain)) {
		const holds = places[parents[index]]
		file.json.nodes[index].translation = turn(back(holds.turn), minus(places[index].place, holds.place))
	}
}

/* Hangs the vertices that `is_skirt` names on the chains round them. A vertex goes with the two chains it is between, by
 * its place round the waist, and along them by its height; over the waistband it goes over from the bones that it had,
 * without those of the legs. At rest nothing moves, whatever the weights are. */
export function hang_skirt(file, chains, surface, is_skirt, {waist, over, keeps}) {
	const places = file.places(), {JOINTS_0, WEIGHTS_0} = surface.primitive.attributes, joints = file.json.skins[surface.skin].joints
	const held = Uint16Array.from(file.numbers(JOINTS_0)), weights = file.numbers(WEIGHTS_0), slot = new Map(joints.map((index, k) => [index, k]))
	const lines = chains.map(chain => from_root(file, chain).map(index => ({index, place: places[index].place})))
	const middle = times(lines.reduce((sum, [{place}]) => add(sum, place), [0, 0, 0]), 1 / lines.length)
	const round = p => Math.atan2(p[0] - middle[0], p[2] - middle[2]), smooth = s => (s = Math.min(1, Math.max(0, s)), s * s * (3 - 2 * s))
	const at_height = (line, y) => {
		const k = Math.max(0, Math.min(line.length - 2, line.findIndex(({place}, j) => j + 1 < line.length && y >= line[j + 1].place[1])))
		const a = line[k].place, b = line[k + 1].place
		return add(a, times(minus(b, a), (y - a[1]) / (b[1] - a[1])))
	}
	let count = 0
	for (let v = 0; v < surface.places.length / 3; v++) {
		const p = [...surface.places.subarray(3 * v, 3 * v + 3)]
		if (!is_skirt(v, p) || p[1] >= waist) continue
		const angle = round(p), found = new Map, give = (index, w) => w > 0 && found.set(index, (found.get(index) ?? 0) + w)
		const rounds = lines.map(line => [((round(at_height(line, p[1])) - angle) / Math.PI / 2 % 1 + 1) % 1, line]).sort((a, b) => a[0] - b[0])
		const [[ahead, one], [behind, other]] = [rounds[0], rounds.at(-1)], share = ahead / (ahead + 1 - behind), hangs = smooth((waist - p[1]) / over)
		for (const [line, part] of [[one, 1 - share], [other, share]]) {
			// Between two joints it is the upper one that turns the cloth; near a joint both do.
			let left = 1
			for (let j = line.length - 2; j > 0; j--) {
				const own = left * smooth((line[j].place[1] - p[1]) / .04 + .5)
				give(line[j].index, hangs * part * own), left -= own
			}
			give(line[0].index, hangs * part * left)
		}
		let kept = 0
		const old = [0, 1, 2, 3].map(k => [joints[held[4 * v + k]], weights[4 * v + k]]).filter(([index, w]) => w > 0 && keeps.includes(index))
		for (const [, w] of old) kept += w
		if (kept) for (const [index, w] of old) give(index, (1 - hangs) * w / kept)
		else give(keeps[0], 1 - hangs)
		const four = [...found].sort((a, b) => b[1] - a[1]).slice(0, 4), all = four.reduce((sum, [, w]) => sum + w, 0)
		for (let k = 0; k < 4; k++) held[4 * v + k] = slot.get(four[k]?.[0]) ?? 0, weights[4 * v + k] = (four[k]?.[1] ?? 0) / all
		count++
	}
	const joints_now = file.accessor(held, 'VEC4', 5123, 34962), weights_now = file.accessor(weights, 'VEC4', 5126, 34962)
	for (const {primitives} of file.json.meshes) for (const {attributes} of primitives) if (attributes.JOINTS_0 === JOINTS_0) attributes.JOINTS_0 = joints_now, attributes.WEIGHTS_0 = weights_now
	return count
}

// The bind matrices of joints that were added, and of `moved`, which carried no skin: the inverse of where they are at rest.
export function bind(file, moved) {
	const places = file.places(), of = index => {
		const inverse = back(places[index].turn)
		return [...[[1, 0, 0], [0, 1, 0], [0, 0, 1]].flatMap(axis => [...turn(inverse, axis), 0]), ...turn(inverse, times(places[index].place, -1)), 1]
	}
	for (const skin of file.json.skins) {
		const old = file.numbers(skin.inverseBindMatrices)
		const all = skin.joints.flatMap((index, k) => 16 * k < old.length && !moved.includes(index) ? [...old.subarray(16 * k, 16 * k + 16)] : of(index))
		skin.inverseBindMatrices = file.accessor(Float32Array.from(all), 'MAT4', 5126)
		file.inverses = undefined
	}
}

// Gives every chain an end where the skin of its last bone ends, unless that bone carries none and is the end. The lines of joints.
export function end_chains(file, starts, straight = []) {
	const rest = file.places(), hung = skin_of(file, rest)
	return starts.map(start => {
		const line = from_root(file, start), last = line.at(-1), points = hung.get(last) ?? []
		if (!points.length) return line
		const at = rest[last].place, way = unit(minus(times(points.reduce(add, [0, 0, 0]), 1 / points.length), at)), reach = Math.max(...points.map(p => dot(minus(p, at), way)))
		// Straight on where the skin lies round something, and its middle is inside that.
		const on = straight.includes(start) ? unit(minus(at, rest[line.at(-2)].place)) : way
		return [...line, node(file, `${file.json.nodes[last].name}_end`, last, turn(back(rest[last].turn), times(on, Math.max(reach, .01))))]
	})
}
// The places at rest of what goes with each node.
function skin_of(file, rest) {
	const out = new Map
	for (const surface of file.surfaces()) {
		const placed = file.posed(surface, rest)
		for (const v of new Set(surface.indices)) for (let k = 4 * v; k < 4 * v + 4; k++) if (surface.weights[k] > .2)
			(out.get(surface.bones[k]) ?? out.set(surface.bones[k], []).get(surface.bones[k])).push([...placed.subarray(3 * v, 3 * v + 3)])
	}
	return out
}

/* `chains` as [{name, line, parts, drag, stiffness | lean, gravity?, thick?}]: its joints from end_chains,
 * the parts of the body it meets, and how it moves.
 * `poses` are the ways of standing in which no joint may be inside a collider: [node, turn] lists. */
export function hang(file, shapes, chains, poses) {
	const said = [], places = file.places(), vertices = skin_of(file, places)
	const groups = [...new Set(shapes.map(({part}) => part))]
	const standing = poses.map(turns => {
		const kept = turns.map(([index]) => file.json.nodes[index].rotation)
		for (const [index, rotation] of turns) file.json.nodes[index].rotation = rotation
		const places = file.places()
		turns.forEach(([index], k) => kept[k] ? file.json.nodes[index].rotation = kept[k] : delete file.json.nodes[index].rotation)
		return {places, shapes: shapes.map(({node: index, offset, tail}) => [offset, tail].map(p => add(places[index].place, turn(places[index].turn, p))))}
	})
	const springs = chains.map(chain => {
		let {line} = chain
		const clear = index => Math.min(...standing.flatMap(({places, shapes: put}) => put.map(([a, b], k) => chain.parts.includes(shapes[k].part) ? apart(places[index].place, a, b, shapes[k].radius) : Infinity)))
		// What begins inside the body cannot swing out of it: the chain begins at the first joint whose end is clear.
		const first = line.findIndex((_, j) => j > 0 && clear(line[j]) > CLEAR)
		if (first < 0) return said.push(`${chain.name}: inside the body all the way, left still`), null
		if (first > 1) said.push(`${chain.name}: its first ${first - 1} joints end inside the body and are left still`)
		line = line.slice(first - 1)
		const stiffness = chain.stiffness ?? stiff_enough(chain.drag, line.length - 1, chain.lean, FASTEST)
		return {name: chain.name, colliderGroups: chain.parts.map(part => groups.indexOf(part)), ...(chain.center !== undefined && {center: chain.center}), joints: line.map((index, j) => {
			const next = line[j + 1]
			if (next === undefined) return {node: index}
			const from = places[index].place, to = places[next].place, off = (vertices.get(index) ?? []).map(p => apart(p, from, to, 0)).sort((a, b) => a - b)
			const room = clear(next) - CLEAR
			if (room < 0) said.push(`${chain.name}: joint ${j} ends ${(-1e3 * room).toFixed(1)} mm too deep at rest`)
			return {node: index, hitRadius: +Math.max(0, Math.min(chain.thick ?? off[Math.floor(off.length * .8)] ?? .01, room)).toFixed(5), stiffness: +stiffness.toFixed(3), dragForce: chain.drag,
				gravityPower: chain.gravity ?? 0, gravityDir: [0, -1, 0]}
		})}
	}).filter(Boolean)
	const round = p => p.map(x => +x.toFixed(6))
	record(file, 'VRMC_springBone', {
		colliders: shapes.map(({node: index, offset, tail, radius, sphere}) => ({node: index, shape: sphere ? {sphere: {offset: round(offset), radius: +radius.toFixed(6)}}
			: {capsule: {offset: round(offset), radius: +radius.toFixed(6), tail: round(tail)}}})),
		colliderGroups: groups.map(name => ({name, colliders: shapes.flatMap(({part}, k) => part === name ? [k] : [])})),
		springs,
	})
	return said
}
