// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// A binary FBX 7.4 as numbers: its bones at rest and its skinned meshes with their shapes, as Blender's exporter writes
// them. What it does not read, it refuses: scaled bones, or a mesh whose bones do not agree on where it was bound.
import {readFileSync} from 'node:fs'
import {inflateSync} from 'node:zlib'
import {add, after, times, turn, unit} from './vrm_file.mjs'

const NUMBERS = {Y: [2, 'readInt16LE'], C: [1, 'readUInt8'], I: [4, 'readInt32LE'], F: [4, 'readFloatLE'], D: [8, 'readDoubleLE'], L: [8, 'readBigInt64LE']}
const LISTS = {f: [4, 'readFloatLE'], d: [8, 'readDoubleLE'], i: [4, 'readInt32LE'], l: [8, 'readBigInt64LE'], b: [1, 'readUInt8']}

function records(bytes) {
	const property = at => {
		const kind = String.fromCharCode(bytes[at++])
		if (NUMBERS[kind]) return [bytes[NUMBERS[kind][1]](at), at + NUMBERS[kind][0]]
		const count = bytes.readUInt32LE(at)
		if (kind === 'S' || kind === 'R') return [kind === 'S' ? bytes.toString('utf8', at + 4, at + 4 + count) : bytes.subarray(at + 4, at + 4 + count), at + 4 + count]
		const packed = bytes.readUInt32LE(at + 4), size = bytes.readUInt32LE(at + 8), [each, read] = LISTS[kind], raw = bytes.subarray(at + 12, at + 12 + size), data = packed ? inflateSync(raw) : raw
		return [Array.from({length: count}, (_, k) => data[read](each * k)), at + 12 + size]
	}
	const record = at => {
		const end = bytes.readUInt32LE(at), count = bytes.readUInt32LE(at + 4), size = bytes[at + 12], values = [], inner = []
		if (!end) return null
		let next = at + 13 + size
		for (let k = 0; k < count; k++) {
			const [value, after] = property(next)
			values.push(value), next = after
		}
		while (next < end) {
			const child = record(next)
			if (!child) break
			inner.push(child), next = child.end
		}
		return {name: bytes.toString('latin1', at + 13, at + 13 + size), values, inner, end}
	}
	const out = []
	for (let at = 27, next; (next = record(at)); at = next.end) out.push(next)
	return out
}
// Rounding in the exporter leaves scales this far from one.
const SCALED = 1e-3
const child = (record, name) => record.inner.find(one => one.name === name)
const list = (record, name) => child(record, name)?.values[0] ?? []
const name_of = record => record.values[1].split('\0')[0]
const settings = record => Object.fromEntries((child(record, 'Properties70')?.inner ?? []).map(({values}) => [values[0], values.slice(4)]))
const apply = (m, p, w) => [0, 1, 2].map(r => m[r] * p[0] + m[4 + r] * p[1] + m[8 + r] * p[2] + w * m[12 + r])
const product = (a, b) => [0, 4, 8, 12].flatMap(c => [0, 1, 2, 3].map(r => a[r] * b[c] + a[4 + r] * b[c + 1] + a[8 + r] * b[c + 2] + a[12 + r] * b[c + 3]))
const euler = degrees => degrees.map((angle, axis) => [0, 1, 2].map(k => k === axis ? Math.sin(angle * Math.PI / 360) : 0).concat(Math.cos(angle * Math.PI / 360))).reduce((turned, next) => after(next, turned))
const by_corner = (record, layer, values, index) => {
	const at = record && child(record, layer)
	if (!at) return null
	const kind = child(at, 'MappingInformationType').values[0], numbers = list(at, values), through = child(at, index)?.values[0]
	if (kind !== 'ByPolygonVertex') throw Error(`${layer} goes ${kind}`)
	return {numbers, of: k => through ? through[k] : k}
}

/* {bones: [{name, parent, translation, rotation}], meshes: [{name, places, weights, polygons, shapes}]} in metres, Y up.
 * weights: for each vertex its [bone, weight] pairs. polygons: {material, corners: [{vertex, normal, uv}]}, uv as in
 * glTF, from the texture's top. shapes: a Map of name to [[vertex, way], ...]. */
export function read_fbx(path) {
	const bytes = readFileSync(path), version = bytes.readUInt32LE(23)
	if (bytes.toString('latin1', 0, 18) !== 'Kaydara FBX Binary' || version !== 7400) throw Error(`${path} is no binary FBX 7.4`)
	const file = records(bytes), objects = file.find(({name}) => name === 'Objects').inner, by_id = new Map(objects.map(one => [one.values[0], one])), held = new Map, holder = new Map
	for (const {values: [, one, other]} of file.find(({name}) => name === 'Connections').inner) {
		if (!by_id.has(one)) continue
		;(held.get(other) ?? held.set(other, []).get(other)).push(by_id.get(one))
		if (by_id.get(one).name === 'Model' && by_id.get(other)?.name === 'Model') holder.set(one, other)
	}
	const inside = (record, kind) => (held.get(record.values[0]) ?? []).filter(one => one.values[2] === kind || one.name === kind)
	const limbs = objects.filter(one => one.name === 'Model' && one.values[2] === 'LimbNode'), index = new Map(limbs.map((one, k) => [one.values[0], k]))
	const armature = by_id.get(limbs.map(one => holder.get(one.values[0])).find(id => !index.has(id))), whole = settings(armature), upright = euler(whole['Lcl Rotation'])
	const bones = limbs.map(one => {
		const own = settings(one), parent = index.get(holder.get(one.values[0])) ?? -1, scale = own['Lcl Scaling'] ?? [1, 1, 1]
		if (scale.some(s => Math.abs(s - 1) > SCALED) || own.PreRotation?.some(x => x) || own.PostRotation?.some(x => x)) throw Error(`${name_of(one)} is scaled or turned beside its rest`)
		const translation = own['Lcl Translation'] ?? [0, 0, 0], rotation = euler(own['Lcl Rotation'] ?? [0, 0, 0])
		return {name: name_of(one), parent, ...(parent < 0 ? {translation: turn(upright, translation), rotation: after(upright, rotation)} : {translation, rotation})}
	})
	const meshes = objects.filter(one => one.name === 'Model' && one.values[2] === 'Mesh').map(model => {
		const [geometry] = inside(model, 'Geometry'), clusters = inside(inside(geometry, 'Skin')[0], 'Cluster'), materials = inside(model, 'Material').map(name_of)
		const binds = clusters.map(one => product(list(one, 'TransformLink'), list(one, 'Transform'))), [bind] = binds
		if (binds.some(other => other.some((x, k) => Math.abs(x - bind[k]) > 1e-3))) throw Error(`The bones of ${name_of(model)} do not agree on where it was bound`)
		const raw = list(geometry, 'Vertices'), places = Array.from({length: raw.length / 3}, (_, v) => times(apply(bind, raw.slice(3 * v, 3 * v + 3), 1), .01)), weights = places.map(() => [])
		for (const one of clusters) {
			const bone = index.get(held.get(one.values[0])[0].values[0]), share = list(one, 'Weights')
			list(one, 'Indexes').forEach((v, k) => { if (share[k] > 0) weights[v].push([bone, share[k]]) })
		}
		const normal = by_corner(geometry, 'LayerElementNormal', 'Normals', 'NormalsIndex'), uv = by_corner(geometry, 'LayerElementUV', 'UV', 'UVIndex'), on = child(geometry, 'LayerElementMaterial'), which = list(on, 'Materials')
		const polygons = []
		let corners = []
		list(geometry, 'PolygonVertexIndex').forEach((v, k) => {
			const n = normal.of(k), t = uv.of(k)
			corners.push({vertex: v < 0 ? ~v : v, normal: unit(apply(bind, normal.numbers.slice(3 * n, 3 * n + 3), 0)), uv: [uv.numbers[2 * t], 1 - uv.numbers[2 * t + 1]]})
			if (v < 0) polygons.push({material: materials[which.length > 1 ? which[polygons.length] : which[0]], corners}), corners = []
		})
		const shapes = new Map(inside(geometry, 'BlendShape').flatMap(one => inside(one, 'BlendShapeChannel')).map(channel => {
			const [shape] = inside(channel, 'Shape'), ways = list(shape, 'Vertices')
			return [name_of(channel), list(shape, 'Indexes').map((v, k) => [v, times(apply(bind, ways.slice(3 * k, 3 * k + 3), 0), .01)])]
		}))
		return {name: name_of(model), places, weights, polygons, shapes}
	})
	return {bones, meshes}
}

// Where the bones are at rest.
export function rest_of(bones) {
	const all = [], place = index => all[index] ??= (() => {
		const {parent, translation, rotation} = bones[index]
		if (parent < 0) return {turn: rotation, place: translation}
		const holds = place(parent)
		return {turn: after(holds.turn, rotation), place: add(holds.place, turn(holds.turn, translation))}
	})()
	bones.forEach((_, index) => place(index))
	return all
}
