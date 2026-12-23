// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A baked voice for the Momentum Human Rig, as Unified Expressions face shapes
// on the exported body and one weight per shape at each baked frame.
import {BufferAttribute,NumberKeyframeTrack,AnimationClip} from 'three'
import {exportGeometry} from '../studio/bake.js'
import {mhrExpressions,unifiedToMhr} from '../motion/mhr-face.js'
import {unifiedExpressions} from '../motion/unified-expressions.js'
import {voiceFps} from '../motion/voice.js'

export const shapeNames=Object.freeze(Object.keys(unifiedToMhr))
// Shapes that feed one MHR expression share it. The bake writes them with the
// same weight, so equal parts add up to the pose the editor shows.
const sharing=expression=>shapeNames.filter(name=>unifiedToMhr[name].includes(expression)).length

export function faceShapes(ctx){
  const {stage,s}=ctx,read=expressions=>{
    stage.update(ctx.fitIdentity(false,s,{expressions}),s.look,false)
    const g=exportGeometry(stage.figure),out={position:g.attributes.position.array,normal:g.attributes.normal.array}
    g.dispose()
    return out
  }
  try{
    const parts=new Map()
    const rest=read(new Float32Array(mhrExpressions.length))
    for(const [i,expression] of mhrExpressions.entries()){
      const n=sharing(expression)
      if(!n)continue
      const {position,normal}=read(Float32Array.from(mhrExpressions,(_,j)=>+(i===j)))
      for(let k=0;k<position.length;k++){
        position[k]=(position[k]-rest.position[k])/n
        normal[k]=(normal[k]-rest.normal[k])/n
      }
      parts.set(expression,{position,normal})
    }
    return shapeNames.map(name=>unifiedToMhr[name].map(part=>parts.get(part)).reduce((sum,part)=>({
      position:sum.position.map((v,k)=>v+part.position[k]),normal:sum.normal.map((v,k)=>v+part.normal[k])
    })))
  }finally{ctx.draw();ctx.repaint()}
}
export function applyShapes(mesh,shapes){
  const {geometry}=mesh
  for(const key of ['position','normal'])
    geometry.morphAttributes[key]=shapes.map((shape,i)=>{
      if(shape[key].length!==geometry.attributes[key].array.length)throw Error('This body has been cut or refined. Restore it, then export the voice again.')
      return Object.assign(new BufferAttribute(shape[key],3),{name:shapeNames[i]})
    })
  geometry.morphTargetsRelative=true
  mesh.updateMorphTargets()
}
export function voiceTrack(mesh,clip){
  const frames=clip.frames+1,times=Float32Array.from({length:frames},(_,i)=>Math.min(i/voiceFps,clip.length))
  const ids=shapeNames.map(name=>unifiedExpressions.indexOf(name)),sample=clip.sampler()
  const weights=new Float32Array(frames*ids.length)
  for(let i=0;i<frames;i++){
    const {raw}=sample(times[i])
    ids.forEach((id,j)=>{weights[i*ids.length+j]=raw[id]})
  }
  return new AnimationClip(clip.id,times.at(-1),[new NumberKeyframeTrack(mesh.uuid+'.morphTargetInfluences',times,weights)])
}
export async function exportFaceVoice(ctx,name,clip){
  const {glb}=await import('../studio/rig-export.js')
  const {withBakedHair}=await import('../hair-studio/bake.js')
  const shapes=faceShapes(ctx)
  return withBakedHair(ctx,()=>glb(ctx.stage,name,ctx.resolution||2048,null,{state:ctx.s,animate:out=>{
    const body=out.getObjectByName('Fitted body')
    applyShapes(body,shapes)
    return [voiceTrack(body,clip)]
  }}))
}
