// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// A .vrm as numbers: its glTF, its accessors, its bones at rest and its surfaces as they stand, and back into a file.
import {readFileSync, writeFileSync} from 'node:fs'

export const add = (a, b) => a.map((x, k) => x + b[k])
export const minus = (a, b) => a.map((x, k) => x - b[k])
export const times = (a, s) => a.map(x => x * s)
export const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
export const cross = ([a, b, c], [d, e, f]) => [b * f - c * e, c * d - a * f, a * e - b * d]
export const long = a => Math.hypot(...a)
export const unit = a => times(a, 1 / long(a))
// Turns are x y z w, as glTF has them.
export const after = ([a, b, c, d], [e, f, g, h]) =>
	[d * e + a * h + b * g - c * f, d * f - a * g + b * h + c * e, d * g + a * f - b * e + c * h, d * h - a * e - b * f - c * g]
export const back = ([x, y, z, w]) => [-x, -y, -z, w]
export const turn = (q, v) => {
	const t = times(cross(q, v), 2)
	return add(add(v, times(t, q[3])), cross(q, t))
}
export const arc = (from, to) => {
	const q = [...cross(from, to), 1 + dot(from, to)], size = Math.hypot(...q)
	return q.map(x => x / size)
}

const SIZES = {5120: [1, Int8Array], 5121: [1, Uint8Array], 5122: [2, Int16Array], 5123: [2, Uint16Array], 5125: [4, Uint32Array], 5126: [4, Float32Array]}
const EACH = {SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16}

export class VrmFile {
	constructor(json, binary) {
		this.json = json
		this.binary = binary
		this.added = []
	}
	static read(path) {
		const bytes = readFileSync(path), size = bytes.readUInt32LE(12)
		return new VrmFile(JSON.parse(bytes.toString('utf8', 20, 20 + size)), bytes.subarray(28 + size))
	}
	// The numbers of an accessor, in an array of their own.
	numbers(index) {
		const {bufferView, byteOffset = 0, componentType, count, type, normalized, sparse} = this.json.accessors[index]
		if (normalized) throw Error('An accessor of a kind this does not read')
		const [size, Kind] = SIZES[componentType], each = EACH[type], out = new Kind(count * each)
		const take = (view, offset, to, kind, width) => {
			const {buffer, byteOffset: from = 0, byteStride} = this.json.bufferViews[view], source = buffer < 0 ? this.added[-buffer - 1] : this.binary, bytes = SIZES[kind][0], stride = byteStride ?? bytes * width
			const data = new DataView(source.buffer, source.byteOffset + from + offset)
			const read = {5121: 'getUint8', 5123: 'getUint16', 5125: 'getUint32', 5126: 'getFloat32'}[kind]
			for (let i = 0; i < to.length; i++) to[i] = data[read](Math.floor(i / width) * stride + i % width * bytes, true)
		}
		if (bufferView !== undefined) take(bufferView, byteOffset, out, componentType, each)
		if (sparse) {
			const at = new Uint32Array(sparse.count), values = new Kind(sparse.count * each)
			take(sparse.indices.bufferView, sparse.indices.byteOffset ?? 0, at, sparse.indices.componentType, 1)
			take(sparse.values.bufferView, sparse.values.byteOffset ?? 0, values, componentType, each)
			at.forEach((v, k) => out.set(values.subarray(k * each, (k + 1) * each), v * each))
		}
		return out
	}
	// Puts other numbers in the place of an accessor's; the old ones are left out of the file that is written.
	replace(index, numbers) {
		const accessor = this.json.accessors[index], each = EACH[accessor.type]
		this.json.accessors[index] = {bufferView: this.view(numbers, this.json.bufferViews[accessor.bufferView]?.target), componentType: accessor.componentType,
			count: numbers.length / each, type: accessor.type, ...(accessor.min && {min: bound(numbers, each, Math.min), max: bound(numbers, each, Math.max)})}
	}
	view(numbers, target) {
		this.added.push(Buffer.from(numbers.buffer, numbers.byteOffset, numbers.byteLength))
		return this.json.bufferViews.push({buffer: -this.added.length, byteOffset: 0, byteLength: numbers.byteLength, ...(target && {target})}) - 1
	}
	accessor(numbers, type, componentType, target) {
		const each = EACH[type]
		return this.json.accessors.push({bufferView: this.view(numbers, target), componentType, count: numbers.length / each, type}) - 1
	}
	write(path) {
		const {json} = this, used = new Set
		for (const {bufferView, sparse} of json.accessors) for (const view of [bufferView, sparse?.indices.bufferView, sparse?.values.bufferView]) used.add(view)
		for (const {bufferView} of json.images ?? []) used.add(bufferView)
		const at = new Map, views = [], parts = []
		let size = 0
		json.bufferViews.forEach((view, index) => {
			if (!used.has(index)) return
			const bytes = view.buffer < 0 ? this.added[-view.buffer - 1] : this.binary.subarray(view.byteOffset ?? 0, (view.byteOffset ?? 0) + view.byteLength)
			at.set(index, views.push({...view, buffer: 0, byteOffset: size}) - 1)
			const pad = -bytes.length & 3
			parts.push(bytes, Buffer.alloc(pad))
			size += bytes.length + pad
		})
		const moved = object => object?.bufferView === undefined ? object : {...object, bufferView: at.get(object.bufferView)}
		const out = {...json, bufferViews: views, buffers: [{byteLength: size}], images: json.images?.map(moved),
			accessors: json.accessors.map(a => ({...moved(a), ...(a.sparse && {sparse: {...a.sparse, indices: moved(a.sparse.indices), values: moved(a.sparse.values)}})}))}
		let text = Buffer.from(JSON.stringify(out))
		text = Buffer.concat([text, Buffer.alloc(-text.length & 3, 32)])
		const head = Buffer.alloc(20), next = Buffer.alloc(8)
		head.write('glTF'), head.writeUInt32LE(2, 4), head.writeUInt32LE(28 + text.length + size, 8), head.writeUInt32LE(text.length, 12), head.write('JSON', 16)
		next.writeUInt32LE(size, 0), next.write('BIN\0', 4)
		writeFileSync(path, Buffer.concat([head, text, next, ...parts]))
	}
	parents() {
		const parents = this.json.nodes.map(() => -1)
		this.json.nodes.forEach(({children = []}, index) => children.forEach(child => { parents[child] = index }))
		return parents
	}
	// Every node's turn and place in the model. Scales are not read: throws where there is one.
	places() {
		const parents = this.parents(), places = []
		const place = index => places[index] ??= (() => {
			const {translation = [0, 0, 0], rotation = [0, 0, 0, 1], scale = [1, 1, 1], matrix} = this.json.nodes[index]
			if (matrix || scale.some(s => Math.abs(s - 1) > 1e-4)) throw Error(`${this.json.nodes[index].name} has a scale or a matrix`)
			if (parents[index] < 0) return {turn: rotation, place: translation}
			const holds = place(parents[index])
			return {turn: after(holds.turn, rotation), place: add(holds.place, turn(holds.turn, translation))}
		})()
		this.json.nodes.forEach((_, index) => place(index))
		return places
	}
	node(name) {
		const index = this.json.nodes.findIndex(node => node.name === name)
		if (index < 0) throw Error(`The file has no node ${name}`)
		return index
	}
	// The skinned surfaces: whose material, the mesh as bound, and each vertex's four nodes and weights.
	surfaces() {
		return this.json.nodes.flatMap((node, index) => node.mesh === undefined || node.skin === undefined ? [] : this.json.meshes[node.mesh].primitives.map(primitive => {
			const {attributes: a, indices} = primitive, {joints} = this.json.skins[node.skin]
			return {node: index, skin: node.skin, primitive, material: this.json.materials[primitive.material].name, places: this.numbers(a.POSITION),
				bones: Int32Array.from(this.numbers(a.JOINTS_0), k => joints[k]), weights: this.numbers(a.WEIGHTS_0), indices: this.numbers(indices)}
		}))
	}
	// A surface with the bones where `places` has them. Vertices that no triangle of it uses stay zero.
	posed(surface, places) {
		const {joints, inverseBindMatrices} = this.json.skins[surface.skin], inverse = (this.inverses ??= new Map).get(surface.skin) ?? this.numbers(inverseBindMatrices)
		this.inverses.set(surface.skin, inverse)
		const {bones, weights, places: from} = surface, out = new Float64Array(from.length), moves = new Float64Array(12 * this.json.nodes.length)
		joints.forEach((joint, k) => {
			const {turn: q, place} = places[joint], m = inverse.subarray(16 * k, 16 * k + 16)
			for (let c = 0; c < 4; c++) {
				const column = turn(q, [m[4 * c], m[4 * c + 1], m[4 * c + 2]])
				for (let r = 0; r < 3; r++) moves[12 * joint + 3 * c + r] = column[r] + (c === 3 ? place[r] : 0)
			}
		})
		for (const v of surface.used ??= Int32Array.from(new Set(surface.indices))) for (let k = 4 * v; k < 4 * v + 4; k++) {
			const w = weights[k], m = 12 * bones[k]
			if (w) for (let r = 0; r < 3; r++) out[3 * v + r] += w * (moves[m + r] * from[3 * v] + moves[m + 3 + r] * from[3 * v + 1] + moves[m + 6 + r] * from[3 * v + 2] + moves[m + 9 + r])
		}
		return out
	}
}
const bound = (numbers, each, pick) => Array.from({length: each}, (_, c) => {
	let best = numbers[c]
	for (let i = c; i < numbers.length; i += each) best = pick(best, numbers[i])
	return best
})
