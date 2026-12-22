// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {unifiedToArkit,metaHumanRoutes,toMetaHumanRaw} from '../../src/motion/metahuman-face.js'
import {unifiedExpressions} from '../../src/motion/unified-expressions.js'

// The 51 ARKit blendshape names the MetaHuman rig exposes (rig/mapping.json).
// These are the public ARKit vocabulary, not licensed data.
const arkit=['eyeBlinkLeft','eyeLookDownLeft','eyeLookInLeft','eyeLookOutLeft','eyeLookUpLeft','eyeSquintLeft','eyeWideLeft',
  'eyeBlinkRight','eyeLookDownRight','eyeLookInRight','eyeLookOutRight','eyeLookUpRight','eyeSquintRight','eyeWideRight',
  'jawForward','jawLeft','jawRight','jawOpen','mouthFunnel','mouthPucker','mouthLeft','mouthRight','mouthSmileLeft',
  'mouthSmileRight','mouthFrownLeft','mouthFrownRight','mouthDimpleLeft','mouthDimpleRight','mouthStretchLeft',
  'mouthStretchRight','mouthRollLower','mouthRollUpper','mouthShrugLower','mouthShrugUpper','mouthPressLeft',
  'mouthPressRight','mouthLowerDownLeft','mouthLowerDownRight','mouthUpperUpLeft','mouthUpperUpRight','browDownLeft',
  'browDownRight','browInnerUp','browOuterUpLeft','browOuterUpRight','cheekPuff','cheekSquintLeft','cheekSquintRight',
  'noseSneerLeft','noseSneerRight','tongueOut']

// A synthetic rig: one rawControl per ARKit pose, at full weight.
const rawControls=arkit.map(n=>n+'C')
const poses=arkit.map(n=>({name:n,channels:{[n+'C']:1}}))
const routes=metaHumanRoutes(poses)
const raw=(w)=>{const v=new Float32Array(unifiedExpressions.length);for(const [n,x] of Object.entries(w))v[unifiedExpressions.indexOf(n)]=x;return v}
const at=(name,out)=>out[rawControls.indexOf(name+'C')]

test('every Unified key is real and every ARKit target exists in the rig',()=>{
  for(const [shape,targets] of Object.entries(unifiedToArkit)){
    assert.ok(unifiedExpressions.includes(shape),shape)
    for(const t of targets)assert.ok(arkit.includes(t),t)
  }
  // Every mapped route resolves against the pose set.
  assert.equal(routes.length,Object.values(unifiedToArkit).flat().length)
})

test('Unified weights become MetaHuman rawControls; L/R folds and strongest wins',()=>{
  const out=toMetaHumanRaw(raw({JawOpen:.8,MouthCornerPullLeft:.5,
    BrowInnerUpLeft:.3,BrowInnerUpRight:.7,           // both fold onto browInnerUp, max wins
    CheekPuffLeft:.2,CheekPuffRight:.6,               // both fold onto cheekPuff
    LipFunnelUpperLeft:.4,LipFunnelLowerRight:.9}),   // funnels fold onto mouthFunnel
    rawControls,new Float32Array(rawControls.length),routes)
  assert.ok(Math.abs(at('jawOpen',out)-.8)<1e-6)
  assert.ok(Math.abs(at('mouthSmileLeft',out)-.5)<1e-6)
  assert.ok(Math.abs(at('browInnerUp',out)-.7)<1e-6)
  assert.ok(Math.abs(at('cheekPuff',out)-.6)<1e-6)
  assert.ok(Math.abs(at('mouthFunnel',out)-.9)<1e-6)
  assert.equal(at('mouthSmileRight',out),0)
})

test('silence maps to a neutral rig',()=>{
  const out=toMetaHumanRaw(new Float32Array(unifiedExpressions.length),rawControls,new Float32Array(rawControls.length),routes)
  assert.equal(out.some(Boolean),false)
})

test('no ARKit pose for MouthClosed, so it is not mapped',()=>{
  assert.ok(!('MouthClosed' in unifiedToArkit))
})
