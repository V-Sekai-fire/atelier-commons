// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Put a library entry on the character being edited. Everything lands in the
// project's own fields, so a saved project never needs the library again.
import {Euler,Quaternion} from 'three'
import {wearOutfit} from '../clothing/outfits.js'
import {packWardrobe} from '../clothing/wardrobe.js'
import {buildOutfit} from './library-check.js'

const ready=entry=>{if(entry.state!=='ready')throw Error('This entry is not ready yet.')}
// Packs hold rotations. The project file stores a joint edit as three slider
// values, so convert here, at the last step, and nowhere before it.
export function sliderAngles(turns){
  const q=new Quaternion(),e=new Euler()
  return Object.fromEntries(Object.entries(turns).map(([name,turn])=>{
    e.setFromQuaternion(q.fromArray(turn).normalize(),'ZYX')
    return [name,[e.x,e.y,e.z].map(v=>v*180/Math.PI)]
  }))
}
export function applyPose(s,entry){
  ready(entry)
  if(s.engine!=='epic')throw Error('Library poses need the MetaHuman body.')
  s.pose=entry.base
  s.amount=100
  s.angles=sliderAngles(entry.turns)
  s.translations={}
  s.poseOffsets=null
  delete s.poseGround
  delete s.keepRootHeight
}
export function applyOutfit(s,entry){
  ready(entry)
  wearOutfit(s,packWardrobe(buildOutfit(entry)))
}
export function applyCharacter(s,entry,{outfit,pose}={}){
  ready(entry)
  if(s.engine!=='epic')throw Error('Library characters need the MetaHuman body.')
  s.name=entry.name.en
  // Contour 0 is height in centimetres.
  s.targets={...entry.targets,0:entry.height}
  s.head.values={...entry.face}
  Object.assign(s.look,entry.look)
  if(outfit)applyOutfit(s,outfit)
  if(pose)applyPose(s,pose)
}
