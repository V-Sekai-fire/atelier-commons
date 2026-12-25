// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// What a character's file needs to be a VRM 1.0: turned to +Z, standing in the T-pose, with the format's own records.
// The mesh is the author's: only the rest of the bones is turned for the T-pose, and the inverse bind matrices are kept.
import {add, after, arc, back, minus, turn, unit} from './vrm_file.mjs'

// A VRM 0 looks along -Z and a VRM 1 along +Z: half a turn about Y for everything that has a place or a direction.
export function face_ahead(file) {
	const {json} = file, done = new Set
	const about = index => {
		if (index === undefined || done.has(index)) return
		done.add(index)
		const numbers = file.numbers(index)
		for (let i = 0; i < numbers.length; i += 3) numbers[i] = -numbers[i], numbers[i + 2] = -numbers[i + 2]
		file.replace(index, numbers)
	}
	for (const node of json.nodes) {
		if (node.translation) node.translation = [-node.translation[0], node.translation[1], -node.translation[2]]
		if (node.rotation) node.rotation = [-node.rotation[0], node.rotation[1], -node.rotation[2], node.rotation[3]]
	}
	for (const {primitives} of json.meshes) for (const {attributes, targets = []} of primitives)
		for (const {POSITION, NORMAL} of [attributes, ...targets]) about(POSITION), about(NORMAL)
	for (const {inverseBindMatrices: index} of json.skins) {
		if (done.has(index)) continue
		done.add(index)
		const numbers = file.numbers(index)
		for (let i = 0; i < numbers.length; i++) if ((i + (i >> 2)) % 2) numbers[i] = -numbers[i]
		file.replace(index, numbers)
	}
}

// Turns each arm's bones at rest so that upper arm, lower arm and hand lie along X, the hand by its middle finger. The
// turn is the shortest, so a palm that looks at the thigh looks at the floor.
export function stand_in_t_pose(file, bones) {
	const places = file.places()
	for (const [side, along] of [['left', [1, 0, 0]], ['right', [-1, 0, 0]]]) {
		const chain = ['UpperArm', 'LowerArm', 'Hand', 'MiddleProximal'].map(name => bones[side + name])
		let turned = [0, 0, 0, 1]
		for (let k = 0; k < 3; k++) {
			const node = file.json.nodes[chain[k]], direction = unit(minus(places[chain[k + 1]].place, places[chain[k]].place))
			const wanted = arc(direction, along), own = places[chain[k]].turn, holds = after(own, back(node.rotation ?? [0, 0, 0, 1]))
			// In the frame of what holds the bone, which is itself turned by now.
			node.rotation = after(back(after(turned, holds)), after(wanted, own))
			turned = wanted
		}
	}
}

// The humanoid's map; VRM 0 names the thumb's bones one joint further out.
export const HUMANOID = bone => bone.replace('ThumbProximal', 'ThumbMetacarpal').replace('ThumbIntermediate', 'ThumbProximal')

export function expressions(file, node, wanted) {
	const mesh = file.json.meshes[file.json.nodes[node].mesh], names = mesh.extras?.targetNames ?? mesh.primitives[0].extras.targetNames
	return {preset: Object.fromEntries(Object.entries(wanted).map(([preset, shape]) => {
		const index = names.indexOf(shape)
		if (index < 0) throw Error(`The face has no shape ${shape}`)
		// Shapes that shut the eyes or shape the mouth themselves keep the automatic ones out.
		const shuts = ['happy', 'relaxed'].includes(preset) ? {overrideBlink: 'block', overrideMouth: 'blend'} : {}
		return [preset, {isBinary: false, morphTargetBinds: [{node, index, weight: 1}], ...shuts}]
	}))}
}

export function look_at(file, bones, degrees) {
	const places = file.places(), [left, right] = [places[bones.leftEye].place, places[bones.rightEye].place], range = {inputMaxValue: 90, outputScale: degrees}
	return {type: 'bone', offsetFromHeadBone: turn(back(places[bones.head].turn), minus(add(left, right).map(x => x / 2), places[bones.head].place)),
		rangeMapHorizontalInner: range, rangeMapHorizontalOuter: range, rangeMapVerticalDown: range, rangeMapVerticalUp: range}
}

export function record(file, name, contents) {
	(file.json.extensions ??= {})[name] = {specVersion: '1.0', ...contents}
	file.json.extensionsUsed = [...new Set([...file.json.extensionsUsed ?? [], name])]
}
