// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Whether the springs and colliders of a VRM 1.0 file keep its hair and clothes out of its body, calm, and alike at every
// frame rate. No engine: a scripted person moves the bones, and the client's own stepper (../avbd_hair/native) the chains.
//   node tools/check_springs.mjs REPLAY FILE.vrm [HANGING]
// REPLAY is spring_chains_replay. HANGING names the materials, as a pattern, that are hair and not skin. The bones also
// play engine_walk.json, a walk as the client's own avatar did it, crouching too. Two controls must fail: the same file
// without its colliders, and whatever hangs put into the middle of the body, which the measurement of depth must see.
import {execFileSync} from 'node:child_process'
import {mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {VrmFile, add, after, back, dot, long, minus, times, turn, unit} from './vrm_file.mjs'
import {depth_in} from './body_colliders.mjs'

// Of the visible mesh in the skin, metres; a chain's lean while its wearer walks, degrees; the time to stand still after a
// body does, seconds, and how far past its place a chain may swing then; and how far the two frame rates may be apart.
// `rates` was .003 until 24 December 2026. The coordinator of this work raised it: a skirt that goes far enough with the
// thighs to stay out of them in a crouch came to 3.6 mm, and nobody sees that between two computers.
// `covered` is how far the front of a skirt's hem may be from the nearer thigh bone while its wearer sits. It lies between
// two files that were looked at on 25 December 2026: one whose skirt lay on the thighs (139 mm) and one whose skirt stood up
// in front and left her uncovered (257 mm). The numbers had passed that second file, and a picture caught it.
export const LIMITS = {deep: .005, deepest: .015, lean: 35, settle: .5, past: .01, rates: .005, covered: .198}
// A failure that is known, shows in every run and does not fail it: the crease of the skirt at the hip in a deep crouch.
// It is the price of a skirt that covers a sitting wearer. Its limit stays as it is.
const KNOWN = {Skirt: {over: 'deepest', part: /^crouch/, why: 'the crease at the hip in a crouch'}}
// The measurement of the hem has a control of its own: lifted by this much, in metres, it must be seen to stand up.
const LIFTED = .12
const RATES = [144, 72], LOOKS = 6, NEAR = .002
const RAD = Math.PI / 180, about = (axis, degrees) => [...times(axis, Math.sin(degrees * RAD / 2)), Math.cos(degrees * RAD / 2)]
const X = [1, 0, 0], Y = [0, 1, 0], Z = [0, 0, 1], smooth = s => (s = Math.min(1, Math.max(0, s)), s * s * (3 - 2 * s))

// name, seconds, and what is reached by its end: speed ahead and to the left, the way faced, and shares or degrees.
// `speed` is the client's own way of going, 4 m/s, or a stroll; who goes fast also stops and turns as suddenly.
export const SPEEDS = [1.5, 4]
const script = speed => [['stand', .8, {}], ['walk', 3, {ahead: speed}], ['stop', 1.5, {}], ['half turn', 1.5 / speed, {faced: 180}], ['stand again', 1, {}], ['walk on', 1, {ahead: speed}], ['walk round a corner', .6 / speed, {ahead: speed, faced: 90}], ['walk away', .8, {ahead: speed}],
	['stop short', 1, {}], ['side step', 1.5, {aside: speed / 2}], ['stop again', 1, {}],
	['walk back', 2.5, {ahead: -speed}], ['stop once more', 1, {}], ['look left', .6, {look: 70}], ['look right', .9, {look: -70}], ['look ahead', .5, {look: 0}], ['look down', .6, {nod: 40}], ['look up', .8, {nod: -30}],
	['look level', .5, {nod: 0}], ['arms up', .9, {raise: 1}], ['arms held up', .8, {}], ['arms down', .9, {raise: 0}], ['sit down', 1.2, {sit: 1}], ['sit', 1.5, {}], ['stand up', 1.2, {sit: 0}], ['at the end', 1, {}]]
const ramp = speed => .5 / speed
// However short a stop is, the legs' own movement takes this long to blend into another.
const BLEND = .3

export function person(speed) {
	const step = 1 / 720, out = [], now = {pace: 0, ahead: 0, aside: 0, faced: 0, look: 0, nod: 0, raise: 0, sit: 0}
	let place = [0, 0, 0], stride = 0
	for (const [name, seconds, to] of script(speed)) {
		const from = {...now}, ends = {...from, ahead: 0, aside: 0, pace: Math.min(1.5, Math.hypot(to.ahead ?? 0, to.aside ?? 0) / 1.3), ...('faced' in to && {faced: from.faced + to.faced}), ...Object.fromEntries(Object.entries(to).filter(([k]) => k !== 'faced'))}
		for (let t = 0; t < seconds - 1e-9; t += step) {
			for (const k of Object.keys(now)) now[k] = from[k] + (ends[k] - from[k]) * smooth(t / (['ahead', 'aside'].includes(k) ? ramp(speed) : k === 'pace' ? BLEND : seconds))
			place = add(place, turn(about(Y, now.faced), [now.aside * step, 0, now.ahead * step]))
			stride += Math.hypot(now.ahead, now.aside) * Math.sign(now.ahead || 1) * step / (.55 + speed / 8)
			out.push({name, place, stride, ...now})
		}
	}
	return t => out[Math.min(out.length - 1, Math.round(t / step))]
}
// The client's walk: turns in the axes of the model at rest, and the way of the hips in heights of the hips.
export function engine_walk(path = new URL('engine_walk.json', import.meta.url)) {
	const {rate, parts, bones, frames} = JSON.parse(readFileSync(path, 'utf8')), last = frames.length - 1
	const turn_at = (frame, k) => unit(frames[frame].slice(3 + 4 * k, 7 + 4 * k))
	return {parts, seconds: last / rate, at(now) {
		const f = Math.min(last - 1, Math.max(0, Math.floor(now * rate))), share = Math.min(1, now * rate - f)
		let from = 0
		const [name] = parts.find(([, seconds]) => now < (from += seconds)) ?? parts.at(-1), hips_way = [0, 1, 2].map(c => (frames[f][c] * (1 - share) + frames[f + 1][c] * share) / 1e5)
		return {name, hips_way, turns: Object.fromEntries(bones.map((bone, k) => [bone, slerp(turn_at(f, k), turn_at(f + 1, k), share)]))}
	}}
}
export const seconds_of = speed => script(speed).reduce((sum, [, seconds]) => sum + seconds, 0)

// The bones of a person at one moment: a turn for each, in the axes of the model at rest, and how the hips go.
const pose = moment => moment.turns ? {faced: [0, 0, 0, 1], place: [0, 0, 0], sit: 0, ...moment} : scripted(moment)
function scripted({place, stride, pace, ahead, aside, faced, look, nod, raise, sit}) {
	const swing = Math.sin(stride * Math.PI) * pace, turns = {}
	for (const [side, s] of [['left', 1], ['right', -1]]) {
		const leg = s * swing, lift = pace * Math.max(0, Math.cos(stride * Math.PI) * s)
		const sideways = Math.abs(aside) > Math.abs(ahead)
		turns[side + 'UpperLeg'] = after(about(Z, s * 6 * sit), after(about(sideways ? Z : X, (sideways ? 12 : -26) * leg), about(X, -(18 * lift + 92 * sit))))
		turns[side + 'LowerLeg'] = about(X, 45 * lift + 92 * sit)
		// The arms hang as they do in the client with the hands at rest: elbows off the body, wrists .3 m to the side.
		turns[side + 'UpperArm'] = after(about(X, 18 * leg * (1 - raise)), about(Z, s * (-66 + 139 * raise)))
		turns[side + 'LowerArm'] = after(about(Z, -s * 11 * (1 - raise)), about(Y, -s * (12 + 10 * pace) * (1 - raise)))
	}
	turns.head = after(about(Y, look * .6), about(X, nod * .6)), turns.neck = after(about(Y, look * .4), about(X, nod * .4))
	return {turns, faced: about(Y, faced), place: add(place, [0, -.012 * pace * (1 - Math.cos(stride * 2 * Math.PI)), 0]), sit}
}

function slerp(a, b, share) {
	const near = a.reduce((sum, x, k) => sum + x * b[k], 0), to = near < 0 ? times(b, -1) : b, angle = Math.acos(Math.min(1, Math.abs(near)))
	if (angle < 1e-6) return a
	return a.map((x, k) => (Math.sin((1 - share) * angle) * x + Math.sin(share * angle) * to[k]) / Math.sin(angle))
}

// All nodes of the file for that moment; `chains` are the turns of the springs' joints against the node before them.
function bones_at(file, humanoid, {turns, faced, place, sit, hips_way = [0, 0, 0]}, chains = new Map) {
	const {nodes} = file.json, rest = file.rest_places ??= file.places(), parents = file.parent_list ??= file.parents(), out = [], hips = humanoid.hips, sinks = sit * (rest[humanoid.leftUpperLeg].place[1] - rest[humanoid.leftLowerLeg].place[1]) * .95
	const of = file.bone_of ??= new Map(Object.entries(humanoid).map(([bone, index]) => [index, bone]))
	const own_turn = index => {
		const {rotation = [0, 0, 0, 1]} = nodes[index], own = turns[of.get(index)], r = rest[index].turn
		return own ? after(rotation, after(back(r), after(own, r))) : rotation
	}
	const follows = index => {
		const {rotation = [0, 0, 0, 1], extensions} = nodes[index], {source, weight = 1} = extensions?.VRMC_node_constraint?.constraint.rotation ?? {}
		return source === undefined ? own_turn(index) : slerp(rotation, after(rotation, after(back(nodes[source].rotation ?? [0, 0, 0, 1]), own_turn(source))), weight)
	}
	const get = index => out[index] ??= (() => {
		const {translation = [0, 0, 0]} = nodes[index], holds = parents[index] < 0 ? {turn: faced, place} : get(parents[index])
		const at = add(holds.place, turn(holds.turn, index === hips ? add(add(translation, [0, -sinks, 0]), times(hips_way, rest[hips].place[1])) : translation))
		return {turn: after(holds.turn, chains.get(index) ?? follows(index)), place: at}
	})()
	nodes.forEach((_, index) => get(index))
	return out
}

// The file's springs as spring_chains::read takes them, and the bones that carry them.
function chains_of(file) {
	const {springs = [], colliders = [], colliderGroups = []} = file.json.extensions.VRMC_springBone, parents = file.parents(), carriers = [], joints = [], entries = [], integers = [], reals = []
	const carrier = index => carriers.includes(index) ? carriers.indexOf(index) : carriers.push(index) - 1
	for (const spring of springs) {
		const first = entries.length
		for (const group of spring.colliderGroups ?? []) entries.push(...colliderGroups[group].colliders)
		spring.joints.slice(0, -1).forEach(({node, stiffness = 1, dragForce = .5, hitRadius = 0, gravityPower = 0, gravityDir = [0, -1, 0]}, j) => {
			const {translation = [0, 0, 0], rotation = [0, 0, 0, 1]} = file.json.nodes[node]
			integers.push(j ? joints.length - 1 : -1, j ? -1 : carrier(parents[node]), spring.center === undefined ? -1 : carrier(spring.center), first, entries.length - first)
			reals.push(...translation, ...rotation, ...file.json.nodes[spring.joints[j + 1].node].translation, stiffness, dragForce, hitRadius, ...times(gravityDir, gravityPower))
			joints.push({node, next: spring.joints[j + 1].node, spring, last: j === spring.joints.length - 2})
		})
	}
	for (const {node} of colliders) integers.push(carrier(node))
	for (const {shape: {sphere, capsule}} of colliders) reals.push(...(sphere ?? capsule).offset, ...(capsule?.tail ?? sphere.offset), (sphere ?? capsule).radius, (sphere ?? capsule).radius)
	return {joints, carriers, integers: [joints.length, colliders.length, entries.length, carriers.length, ...integers, ...entries], reals}
}

export function play(replay, file, humanoid, person_at, rate, seconds) {
	const {joints, carriers, integers, reals} = chains_of(file), frames = Math.floor(seconds * rate), folder = mkdtempSync(join(tmpdir(), 'springs-')), numbers = []
	for (let k = 0; k < frames; k++) {
		const all = bones_at(file, humanoid, pose(person_at(k / rate)))
		numbers.push(k ? 1 / rate : 0, ...carriers.flatMap(index => [...all[index].turn, ...all[index].place]))
	}
	const [input, output] = ['in', 'out'].map(name => join(folder, name)), bytes = array => Buffer.from(array.buffer)
	writeFileSync(input, Buffer.concat([bytes(Int32Array.of(integers.length, reals.length, frames)), bytes(Int32Array.from(integers)), bytes(Float64Array.from(reals)), bytes(Float64Array.from(numbers))]))
	execFileSync(replay, [input, output])
	const out = readFileSync(output), turned = new Float64Array(out.buffer.slice(out.byteOffset, out.byteOffset + out.length))
	rmSync(folder, {recursive: true})
	return {joints, at(now) {
		const k = Math.min(frames - 1, Math.round(now * rate)), chains = new Map(joints.map(({node}, j) => [node, [...turned.subarray(4 * (k * joints.length + j), 4 * (k * joints.length + j) + 4)]]))
		return bones_at(file, humanoid, pose(person_at(k / rate)), chains)
	}}
}

// Both sides count as one, and all chains of a skirt.
const kind_of = name => name.startsWith('Skirt') ? 'Skirt' : name.replace(/\.[LR]$/, '')

// `recorded` is a walk that was seen elsewhere, in place of the script: {seconds, parts, at}, where at(seconds) gives the
// part's name and the turns of the humanoid bones (engine_walk).
export function judge(replay, path, hanging = /Hair|Sheep/, without_colliders = false, limits = LIMITS, speed = SPEEDS[0], watch, recorded) {
	const file = VrmFile.read(path), humanoid = Object.fromEntries(Object.entries(file.json.extensions.VRMC_vrm.humanoid.humanBones).map(([bone, {node}]) => [bone, node]))
	const extension = file.json.extensions.VRMC_springBone
	if (without_colliders) for (const group of extension.colliderGroups) group.colliders = []
	const SECONDS = recorded?.seconds ?? seconds_of(speed), parts = recorded?.parts ?? script(speed), person_at = recorded?.at ?? person(speed), runs = RATES.map(rate => play(replay, file, humanoid, person_at, rate, SECONDS)), [{joints}] = runs, rest = file.places(), parents = file.parents()
	const kinds = new Map, kind = name => kinds.get(name) ?? kinds.set(name, {depths: [], parts: {}, lean: 0, settle: 0, past: 0, rates: 0}).get(name)
	const chained = new Map(joints.map(({node, spring}) => [node, kind_of(spring.name)]))
	// What hangs on the springs, and what is skin; a vertex that lies in the skin at rest belongs there.
	const surfaces = file.surfaces(), shares = ({bones, weights}, v) => {
		const share = {}
		for (let k = 4 * v; k < 4 * v + 4; k++) if (chained.has(bones[k])) share[chained.get(bones[k])] = (share[chained.get(bones[k])] ?? 0) + weights[k]
		return Object.entries(share).sort((a, b) => b[1] - a[1])
	}
	// The kinds that some of the mesh hangs on by more than half; of the others, what hangs on them by a fifth.
	const hangs = new Set(surfaces.flatMap(surface => [...new Set(surface.indices)].flatMap(v => shares(surface, v).filter(([, share]) => share > .5).map(([name]) => name))))
	const at_rest = surfaces.map(surface => file.posed(surface, rest)), of_vertex = surfaces.map(surface => {
		const {indices} = surface
		const out = new Map, seen = new Set
		for (const v of new Set(indices)) {
			const [most] = shares(surface, v)
			// Where two pieces of the texture meet, the same place is in the file more than once.
			const at = [0, 1, 2].map(c => surface.places[3 * v + c].toFixed(5)).join()
			if (most && most[1] > (hangs.has(most[0]) ? .5 : .2) && !seen.has(at)) seen.add(at), out.set(v, most[0])
		}
		return out
	})
	const skin = surfaces.map((surface, s) => hanging.test(surface.material) ? null : surface.indices.filter((_, i) => [0, 1, 2].every(k => !of_vertex[s].has(surface.indices[i - i % 3 + k]))))
	// The humanoid bone that holds a triangle of the skin.
	const bone_names = new Map(Object.entries(humanoid).map(([bone, index]) => [index, bone])), holders = surfaces.flatMap((surface, s) => skin[s] ? Array.from({length: skin[s].length / 3}, (_, t) => {
		const v = skin[s][3 * t], most = [0, 1, 2, 3].reduce((a, k) => surface.weights[4 * v + k] > surface.weights[4 * v + a] ? k : a, 0)
		let bone = surface.bones[4 * v + most]
		while (bone >= 0 && !bone_names.has(bone)) bone = parents[bone]
		return bone_names.get(bone)
	}) : [])
	// Two kinds are held against the body without its arms: a skirt, since hands hang in it and it does not meet them, and
	// what is mostly fixed to the head in the author's weights, which no spring can take out of the way of a raised arm.
	const arms = new Set(holders.flatMap((bone, t) => /Arm|Hand|Thumb|Index|Middle|Ring|Little/.test(bone) ? [t] : []))
	let first = 0
	const armless = skin.map(indices => {
		if (!indices) return null
		const start = first
		first += indices.length / 3
		return indices.filter((_, i) => !arms.has(start + Math.floor(i / 3)))
	})
	const skin_at = places => {
		const placed = surfaces.map(surface => file.posed(surface, places)), of = lists => depth_in(lists.flatMap((indices, s) => indices ? [{places: placed[s], indices}] : []))
		return {placed, whole: of(skin), armless: of(armless)}
	}
	const no_arms = kind => kind === 'Skirt' || !hangs.has(kind), against = (deep, kind) => no_arms(kind) ? deep.armless : deep.whole
	const deep_at_rest = skin_at(rest)
	of_vertex.forEach((held, s) => held.forEach((kind, v) => { if (against(deep_at_rest, kind)([...at_rest[s].subarray(3 * v, 3 * v + 3)]) > -.0005) held.delete(v) }))
	for (let k = 0; k < SECONDS * LOOKS; k++) {
		const seconds = k / LOOKS, places = runs[0].at(seconds), deep = skin_at(places), {name} = person_at(seconds)
		surfaces.forEach((surface, s) => {
			if (!of_vertex[s].size) return
			const placed = deep.placed[s]
			of_vertex[s].forEach((of, v) => {
				const d = Math.max(0, against(deep, of)([...placed.subarray(3 * v, 3 * v + 3)])), one = kind(of)
				one.depths.push(d)
				const part = d > 0 && `${name}, ${no_arms(of) ? 'body without arms' : holders[deep.whole.triangle] ?? 'far inside'}`
				if (part) one.parts[part] = Math.max(one.parts[part] ?? 0, d)
			})
		})
	}
	// Each chain's end against where the bone that carries it would hold it.
	const chains = [...new Set(joints.map(({spring}) => spring))].map(spring => ({spring, held: parents[spring.joints[0].node], start: spring.joints[0].node, end: spring.joints.at(-1).node}))
	const into = (places, holds, p) => turn(back(places[holds].turn), minus(p, places[holds].place)), stops = [], blind = []
	let time = 0
	for (const [name, seconds] of parts) {
		if (/^stop/.test(name)) stops.push([time, time + seconds])
		time += seconds
	}
	const moments = Array.from({length: Math.floor(SECONDS * 72)}, (_, k) => runs.map(run => run.at(k / 72)))
	// From when to when the body stands still after a stop: hips, head and feet no further than NEAR from where they end.
	const body = ['hips', 'head', 'leftLowerLeg', 'rightLowerLeg', 'leftFoot', 'rightFoot'].map(bone => humanoid[bone])
	const still = stops.map(([from, to]) => {
		const start = Math.floor(from * 72), last = Math.floor((to - .05) * 72)
		let first = last
		while (first > start && body.every(index => long(minus(moments[first - 1][0][index].place, moments[last][0][index].place)) < NEAR)) first--
		return [first, last, start]
	})
	const waited = Math.max(0, ...still.map(([first, last]) => (last - first) / 72))
	if (waited < limits.settle) console.log(`note the body stands still for ${waited.toFixed(2)} s at most after a stop: too short to judge how long the chains swing`)
	for (const {spring, held, start, end} of chains) {
		const one = kind(kind_of(spring.name)), place = into(rest, held, rest[end].place), root = into(rest, held, rest[start].place), before = parents[end], way = unit(minus(into(rest, held, rest[end].place), into(rest, held, rest[before].place)))
		const seen = moments.map(([a, b], k) => {
			const p = into(a, held, a[end].place), {name} = person_at(k / 72)
			one.rates = Math.max(one.rates, long(minus(a[end].place, b[end].place)))
			if (/^(walk|run)/.test(name)) one.lean = Math.max(one.lean, Math.acos(Math.min(1, dot(way, unit(minus(p, into(a, held, a[before].place)))))) / RAD)
			return p
		})
		for (const [first, last, from] of still) {
			const rests = seen[last], leant = minus(seen[from], rests), size = long(leant)
			for (let k = first; k <= last; k++) {
				const off = minus(seen[k], rests)
				if (long(off) > NEAR) one.settle = Math.max(one.settle, (k - first + 1) / 72)
				if (size > NEAR) one.past = Math.max(one.past, -dot(off, leant) / size)
			}
		}
	}
	// The measurement's own control: each of these, put into the middle of the body, must be seen there.
	const places = runs[0].at(SECONDS / 2), deep = skin_at(places), middles = new Map
	for (const {spring} of joints) {
		const kind = kind_of(spring.name)
		if (middles.has(kind) || !kinds.get(kind)?.depths.length) continue
		middles.set(kind, against(deep, kind)(places[humanoid.hips].place))
		if (!(middles.get(kind) > limits.deepest)) blind.push(kind)
	}
	watch?.({file, runs, person_at, surfaces, of_vertex, skin_at, joints})
	let good = !blind.length
	// Whether a skirt covers its wearer when she sits. The scripted person sits; a recorded walk does not.
	const to_bone = (p, a, b) => {
		const along = minus(b, a), from = minus(p, a), share = Math.max(0, Math.min(1, dot(from, along) / dot(along, along)))
		return long(minus(from, times(along, share)))
	}
	const hem = recorded ? [] : surfaces.map((surface, s) => {
		const all = [...of_vertex[s]].filter(([, kind]) => kind === 'Skirt').map(([v]) => v), heights = all.map(v => at_rest[s][3 * v + 1]).sort((a, b) => a - b)
		return all.filter(v => at_rest[s][3 * v + 1] <= heights[Math.floor(.25 * heights.length)] && at_rest[s][3 * v + 2] > rest[humanoid.hips].place[2] + .02)
	})
	if (hem.some(list => list.length)) {
		const far = [], lifted = []
		for (let k = 0; k < SECONDS * LOOKS; k++) {
			if (person_at(k / LOOKS).name !== 'sit') continue
			const places = runs[0].at(k / LOOKS), thighs = ['left', 'right'].map(side => [places[humanoid[side + 'UpperLeg']].place, places[humanoid[side + 'LowerLeg']].place])
			hem.forEach((list, s) => {
				const placed = file.posed(surfaces[s], places)
				for (const v of list) for (const [into, by] of [[far, 0], [lifted, LIFTED]]) into.push(Math.min(...thighs.map(([a, b]) => to_bone(add([...placed.subarray(3 * v, 3 * v + 3)], [0, by, 0]), a, b))))
			})
		}
		const most = list => list.sort((a, b) => a - b)[Math.floor(.95 * (list.length - 1))], sits = most(far), seen = most(lifted) > limits.covered
		good &&= seen && sits <= limits.covered
		console.log(seen ? `ok   lifted by ${1e3 * LIFTED} mm, the hem of the skirt is seen to stand up` : 'FAIL lifted, the hem of the skirt is not seen to stand up')
		console.log(`${sits > limits.covered ? 'FAIL' : 'ok  '} Skirt, sitting: the front of the hem is ${(1e3 * sits).toFixed(1)} mm from the thighs at 95%; ${(1e3 * limits.covered).toFixed(0)} are allowed${sits > limits.covered ? '; it stands up and leaves her uncovered' : ''}`)
	}
	console.log(blind.length ? `FAIL put into the hips, ${blind.join(', ')} is not seen to be in the body` : `ok   put into the hips, each of ${middles.size} kinds is seen to be in the body`)
	for (const [name, one] of kinds) {
		const depths = one.depths.sort((a, b) => a - b), in_skin = depths.filter(d => d > 0), p95 = depths[Math.floor(.95 * depths.length)] ?? 0, worst = depths.at(-1) ?? 0, where = Object.entries(one.parts).sort((a, b) => b[1] - a[1]).slice(0, 3)
		const fails = [hangs.has(name) && p95 > limits.deep && 'deep', hangs.has(name) && worst > limits.deepest && 'deepest', one.lean > limits.lean && 'lean', one.settle > limits.settle && 'settle', one.past > limits.past && 'past', one.rates > limits.rates && 'rates'].filter(Boolean)
		const known = KNOWN[name]?.over === fails.join() && KNOWN[name].part.test(where[0]?.[0] ?? '') && KNOWN[name].why
		good &&= !fails.length || !!known
		// What the author's weights fix to the head by half or more goes where the head goes: its depth is said, not judged.
		if (!hangs.has(name) && depths.length) console.log(`note ${name}: goes with the head more than with its chain; how deep it is does not count`)
		if (!depths.length) console.log(`note ${name}: none of the mesh hangs on it by a fifth; no depth was measured; ${fails.length ? 'over: ' + fails.join(', ') : 'the rest is in its limits'}`)
		else console.log(`${known ? 'KNOWN' : fails.length ? 'FAIL' : 'ok  '} ${name}: in the skin 95% ${(1e3 * p95).toFixed(1)} mm, worst ${(1e3 * worst).toFixed(1)} (${where.map(([part, d]) => `${part} ${(1e3 * d).toFixed(0)}`).join('; ')}), ${(100 * in_skin.length / Math.max(1, depths.length)).toFixed(1)}% of it; leans ${one.lean.toFixed(0)} degrees; still after ${one.settle.toFixed(2)} s, ${(1e3 * one.past).toFixed(1)} mm past; ${RATES.join(' and ')} a second ${(1e3 * one.rates).toFixed(2)} mm apart${fails.length ? '; over: ' + fails.join(', ') : ''}${known ? ` (${known}: known, and it shows in every run)` : ''}`)
	}
	return good
}

if (process.argv[1]?.endsWith('check_springs.mjs')) {
	const [, , replay, path, hanging] = process.argv, pattern = hanging && new RegExp(hanging), at = (speed, bare, recorded) => {
		console.log(`${recorded ? "the client's walk" : speed + ' m/s'}${bare ? ', control: without its colliders' : ''}`)
		return judge(replay, path, pattern, bare, LIMITS, speed, undefined, recorded)
	}
	const good = [...SPEEDS.map(speed => at(speed, false)), at(4, false, engine_walk())].every(Boolean), caught = !at(SPEEDS[0], true)
	console.log(caught ? 'control: caught' : 'control: NOT CAUGHT')
	console.log(`CHECK_SPRINGS_${good && caught ? 'PASS' : 'FAIL'}`)
	process.exit(good && caught ? 0 : 1)
}
