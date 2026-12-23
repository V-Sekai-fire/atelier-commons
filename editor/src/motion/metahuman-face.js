// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Drive the MetaHuman rig from Unified Expressions. The voice bake writes face
// shapes named like unifiedExpressions (readVoiceFacs); the MetaHuman rig is
// driven by rawControls (UHV1). The rig ships 51 ARKit poses (rig/mapping.json,
// licensed Epic data), each a named combination of rawControls, already used by
// the exporter (src/rig/reduce.js). This converts Unified weights back onto the
// rig: each Unified shape drives the matching ARKit pose(s), whose channels
// expand to rawControls (poseRaw). Strongest contribution wins per control, as
// in src/motion/mhr-face.js.
import {poses,poseRaw} from '../rig/morphs.js'
import {unifiedExpressions} from './unified-expressions.js'

// Unified Expression -> ARKit pose name(s) in rig/mapping.json. Left/right and
// upper/lower Unified splits fold onto the single ARKit pose (eg both cheek
// puffs drive cheekPuff; all four funnels drive mouthFunnel). Unified shapes
// with no ARKit pose (BrowPinch, CheekSuck, JawClench, lip corner sucks, upper
// lip deepen, corner slant, tightener, nasal, neck, throat, tongue beyond
// TongueOut) and eye gaze (not produced from audio) are omitted. MouthClosed
// has no ARKit pose (the 51 omit a separate Mouth Close).
export const unifiedToArkit=Object.freeze({
  EyeClosedLeft:['eyeBlinkLeft'],EyeClosedRight:['eyeBlinkRight'],
  EyeSquintLeft:['eyeSquintLeft'],EyeSquintRight:['eyeSquintRight'],
  EyeWideLeft:['eyeWideLeft'],EyeWideRight:['eyeWideRight'],
  BrowLowererLeft:['browDownLeft'],BrowLowererRight:['browDownRight'],
  BrowInnerUpLeft:['browInnerUp'],BrowInnerUpRight:['browInnerUp'],
  BrowOuterUpLeft:['browOuterUpLeft'],BrowOuterUpRight:['browOuterUpRight'],
  CheekPuffLeft:['cheekPuff'],CheekPuffRight:['cheekPuff'],
  CheekSquintLeft:['cheekSquintLeft'],CheekSquintRight:['cheekSquintRight'],
  NoseSneerLeft:['noseSneerLeft'],NoseSneerRight:['noseSneerRight'],
  JawOpen:['jawOpen'],JawLeft:['jawLeft'],JawRight:['jawRight'],JawForward:['jawForward'],
  LipFunnelUpperLeft:['mouthFunnel'],LipFunnelUpperRight:['mouthFunnel'],
  LipFunnelLowerLeft:['mouthFunnel'],LipFunnelLowerRight:['mouthFunnel'],
  LipPuckerUpperLeft:['mouthPucker'],LipPuckerUpperRight:['mouthPucker'],
  LipPuckerLowerLeft:['mouthPucker'],LipPuckerLowerRight:['mouthPucker'],
  LipSuckUpperLeft:['mouthRollUpper'],LipSuckUpperRight:['mouthRollUpper'],
  LipSuckLowerLeft:['mouthRollLower'],LipSuckLowerRight:['mouthRollLower'],
  MouthUpperLeft:['mouthLeft'],MouthUpperRight:['mouthRight'],
  MouthCornerPullLeft:['mouthSmileLeft'],MouthCornerPullRight:['mouthSmileRight'],
  MouthFrownLeft:['mouthFrownLeft'],MouthFrownRight:['mouthFrownRight'],
  MouthDimpleLeft:['mouthDimpleLeft'],MouthDimpleRight:['mouthDimpleRight'],
  MouthStretchLeft:['mouthStretchLeft'],MouthStretchRight:['mouthStretchRight'],
  MouthPressLeft:['mouthPressLeft'],MouthPressRight:['mouthPressRight'],
  MouthLowerDownLeft:['mouthLowerDownLeft'],MouthLowerDownRight:['mouthLowerDownRight'],
  MouthUpperUpLeft:['mouthUpperUpLeft'],MouthUpperUpRight:['mouthUpperUpRight'],
  MouthRaiserUpper:['mouthShrugUpper'],MouthRaiserLower:['mouthShrugLower'],
  TongueOut:['tongueOut']
})

// [unifiedIndex, pose] pairs for the poses that exist in the given set.
export function metaHumanRoutes(poseList=poses){
  const byName=new Map(poseList.map(p=>[p.name,p]))
  return Object.entries(unifiedToArkit).flatMap(([shape,targets])=>{
    const from=unifiedExpressions.indexOf(shape)
    if(from<0)return []
    return targets.map(name=>byName.get(name)).filter(Boolean).map(pose=>[from,pose])
  })
}

// True when the licensed MetaHuman rig data is present, so the conversion has
// poses to drive. Non-Epic characters have none and use the MHR face instead.
export const metaHumanAvailable=()=>poses.length>0

let cached=null
// weights: Float32Array indexed like unifiedExpressions (readVoiceFacs sampler).
// Returns rawControls in [0,1] for the MetaHuman rig (UHV1 playback/export).
export function toMetaHumanRaw(weights,rawControls,out=new Float32Array(rawControls.length),routes=cached??=metaHumanRoutes()){
  out.fill(0)
  for(const [from,pose] of routes){
    const w=weights[from]
    if(!(w>0))continue
    const raw=poseRaw(rawControls,pose.channels,w)
    for(let i=0;i<out.length;i++)if(raw[i]>out[i])out[i]=raw[i]
  }
  return out
}
