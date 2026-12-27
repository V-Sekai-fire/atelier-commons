// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {v3,axisAngleToQuaternion,quaternionToMatrix,matrixToAxisAngle,eulerXYZToQuaternion,rotateVector,describeRotation} from '../../src/tui/so3.mjs'

test('90 degrees about Z sends X to Y',()=>{
  const q=axisAngleToQuaternion([0,0,1],90)
  const rotated=rotateVector(q,[1,0,0])
  assert.ok(Math.abs(rotated[0])<1e-9&&Math.abs(rotated[1]-1)<1e-9&&Math.abs(rotated[2])<1e-9)
})
test('identity leaves every vector alone',()=>{
  const q=axisAngleToQuaternion([1,2,3],0)
  assert.deepEqual(rotateVector(q,[4,-5,6]),[4,-5,6])
})
test('matrix rows are orthonormal for a mixed rotation',()=>{
  const m=quaternionToMatrix(eulerXYZToQuaternion(20,35,70))
  for(const row of m)assert.ok(Math.abs(Math.hypot(...row)-1)<1e-9)
  assert.ok(Math.abs(v3.dot(m[0],m[1]))<1e-9)
})
test('axis-angle round-trips through the matrix',()=>{
  const {axis,angle}=matrixToAxisAngle(quaternionToMatrix(axisAngleToQuaternion([1,1,0],63)))
  assert.ok(Math.abs(angle-63)<1e-6)
  assert.ok(Math.abs(v3.dot(axis,[Math.SQRT1_2,Math.SQRT1_2,0]))>0.999999)
})
test('vectors add, cross and normalize',()=>{
  assert.deepEqual(v3.add([1,2,3],[4,5,6]),[5,7,9])
  assert.deepEqual(v3.cross([1,0,0],[0,1,0]),[0,0,1])
  const n=v3.normalize([0,3,4])
  assert.ok(Math.abs(n[0])<1e-12&&Math.abs(n[1]-.6)<1e-12&&Math.abs(n[2]-.8)<1e-12)
})
test('describeRotation names the axis, the angle and the matrix',()=>{
  const text=describeRotation(axisAngleToQuaternion([0,0,1],90))
  assert.match(text,/axis \(0\.0000, 0\.0000, 1\.0000\) 90\.00°/)
  assert.match(text,/quat \(0\.0000, 0\.0000, 0\.7071, 0\.7071\)/)
  assert.match(text,/matrix/)
})
