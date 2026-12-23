// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {facialTransfer} from './transfer.js'
import {AnimationClip,Quaternion,Vector3,QuaternionKeyframeTrack,VectorKeyframeTrack,NumberKeyframeTrack} from 'three'
import {animateIdentity} from '../motion/frame.js'
import {poses} from './morphs.js'
import {maxVoiceSeconds,voiceFps} from '../motion/voice.js'

// The longest recording at the rate of its bake.
export const maxFrames=maxVoiceSeconds*voiceFps+1

// Convert the preview's global body matrices back to the local bone channels
// expected by glTF. Helpers and animated scales are part of the pose.
export function setBodyPose(assembly,b,m){
  const q=new Quaternion(),p=new Vector3()
  for(let i=0;i<assembly.count;i++){
    const bone=assembly.bones[i],parent=b.parents[i]
    if(m.localTRS){
      bone.position.fromArray(m.localTRS,i*10)
      bone.quaternion.fromArray(m.localTRS,i*10+3).normalize()
      bone.scale.fromArray(m.localTRS,i*10+7)
      continue
    }
    const sp=parent<0?1:m.scales?.[parent]||1
    bone.position.fromArray(m.joints,i*3)
    bone.quaternion.fromArray(m.rotations,i*4).normalize()
    if(parent>=0){
      q.fromArray(m.rotations,parent*4).normalize().invert()
      bone.position.sub(p.fromArray(m.joints,3*parent)).applyQuaternion(q).divideScalar(sp)
      bone.quaternion.premultiply(q)
    }
    bone.scale.setScalar((m.scales?.[i]||1)/sp)
  }
}
// Most of the rig's channels hold still, so a channel gets memory for its frames
// when it first moves.
export function trackTable(rig,n){
  const rows=[]
  for(const [id,bone] of rig.bones.entries()){
    for(const key of ['position','quaternion','scale']){
      const prop=bone[key],d=key==='quaternion'?4:3
      rows.push({prop,key,d,name:bone.uuid+'.'+key,first:rig.bind[id][key].toArray(),last:null,data:null})
    }
  }
  function record(frame){
    for(const row of rows){
      const {prop,d,first}=row,value=prop.toArray(),last=row.last||first
      if(d===4&&value[0]*last[0]+value[1]*last[1]+value[2]*last[2]+value[3]*last[3]<0)
        for(let i=0;i<4;i++)value[i]*=-1
      row.last=value
      if(!row.data){
        if(!value.some((v,i)=>Math.abs(v-first[i])>1e-7))continue
        row.data=new Float32Array(n*d)
        for(let i=0;i<frame*d;i++)row.data[i]=first[i%d]
      }
      row.data.set(value,frame*d)
    }
  }
  function complete(name,times){
    const tracks=[]
    for(const {d,name:key,data} of rows){
      if(!data)continue
      const Track=d===4?QuaternionKeyframeTrack:VectorKeyframeTrack
      tracks.push(new Track(key,times,data))
    }
    if(!tracks.length)throw Error('The selected range has no motion. Choose a different clip or time.')
    return new AnimationClip(name,times.at(-1),tracks).optimize()
  }
  return {record,complete}
}
export function resetAssembly(rig){
  for(const [i,b] of rig.bones.entries()){
    const a=rig.bind[i]
    b.position.copy(a.position);b.quaternion.copy(a.quaternion);b.scale.copy(a.scale)
  }
  rig.root.updateMatrixWorld(true)
}
export async function animation(rig,b,m,state,source,progress){
  const {clip,start=0,end=clip.length,fps=clip.fps}=source
  if(!Number.isFinite(start)||!Number.isFinite(end)||start<0||end>clip.length+1e-6||start>end||fps<1||fps>120)throw Error('Invalid animation range.')
  const frames=Math.max(2,Math.ceil((end-start)*fps-1e-6)+1)
  if(frames>maxFrames)throw Error('Choose a shorter animation segment.')
  const times=Float32Array.from({length:frames},(_,i)=>Math.min(i/fps,Math.max(1/fps,end-start)))
  const table=trackTable(rig,frames)
  const sample=clip.sampler({rig:b})
  const transfer=facialTransfer(rig,b,m,state.head)
  const body=clip.body&&animateIdentity(b,m,state,clip,{faceTrack:false,captureLocal:true})
  try{
    for(let f=0;f<frames;f++){
      const t=start+times[f]
      if(body)setBodyPose(rig,b,body.pose(t,!f))
      rig.expression(sample(t).raw,transfer)
      table.record(f)
      if(progress&&f%15===0)await progress(f,frames)
    }
    return table.complete(clip.id,times)
  }finally{resetAssembly(rig)}
}
// A separate, deterministic test reel. These weights use the fitted shapes
// on the neutral face. They are never layered onto the same joint motion.
export function shapeReel(group){
  const times=Float32Array.from({length:poses.length*2+1},(_,i)=>i*.35)
  const data=new Float32Array(times.length*poses.length)
  for(let i=0;i<poses.length;i++)data[(2*i+1)*poses.length+i]=1
  const tracks=[]
  group.traverse(o=>{
    if(o.morphTargetInfluences?.length===poses.length)tracks.push(new NumberKeyframeTrack(o.uuid+'.morphTargetInfluences',times,data))
  })
  return new AnimationClip('Expression review',times.at(-1),tracks)
}
