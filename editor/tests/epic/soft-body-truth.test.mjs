// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Soft tissue against its recorded converged motion (truth/README.md).
import test from 'node:test'
import assert from 'node:assert/strict'
import * as live from '../../src/epic/soft-body.js'
import {scenes,later,threshold,play,fps} from './torso-scenes.mjs'
import {recorded} from './truth/read.mjs'

const truth=new Map([...recorded('truth.txt'),...recorded('later.txt')]),before=recorded('before.txt')
const length=(f,i,g)=>Math.hypot(f[i]-g[i],f[i+1]-g[i+1],f[i+2]-g[i+2])
function difference(a,b){
  let worst=0
  a.frames.forEach((f,n)=>{for(let i=0;i<f.length;i+=3)worst=Math.max(worst,length(f,i,b.frames[n]))})
  return worst*1000
}
const cached=new Map()
const answer=(s,from=truth)=>{
  const key=s.name+(from===truth)
  if(!cached.has(key))cached.set(key,play(from.get(s.name),s.make,s.config,s.motion))
  return cached.get(key)
}
const run=(s,make=s.make)=>play(live,make,s.config,s.motion)
const extreme=s=>s.name.includes('softest')||s.name.includes('violent')

test('soft tissue moves within a pixel of the converged motion in the torso view',t=>{
  for(const s of [...scenes,...later]){
    const r=run(s),mm=difference(answer(s),r),stats=r.stats.flat()
    const volume=Math.max(...stats.map(v=>Math.abs(v.volumeRatio-1))),J=Math.min(...stats.map(v=>v.minJ))
    t.diagnostic(`${s.name}: ${mm.toFixed(3)} mm, ${(mm/threshold.torso_mm).toFixed(2)} pixels in the torso view, ${(mm/threshold.closest_mm).toFixed(0)} at the closest; volume ${volume.toExponential(1)}, smallest J ${J.toFixed(2)}`)
    // The softest setting and the violent motion are beyond any clip.
    assert.ok(mm<threshold.torso_mm*(extreme(s)?3:1),s.name+' '+mm)
    assert.ok(volume<2e-3&&J>.4,s.name+' volume '+volume+' J '+J)
  }
})

test('it is nearer to the converged motion than the solver before it',()=>{
  for(const s of scenes.filter(s=>before.has(s.name)))
    assert.ok(difference(answer(s),run(s))<.5*difference(answer(s),answer(s,before)),s.name)
})

test('planted: a stiffness 20% off is seen',()=>{
  const s=scenes[3],stiffer=(...args)=>{
    const made=s.make(...args)
    for(const c of made.cages)c.mu*=1.2
    return made
  }
  const mm=difference(answer(s),run(s,stiffer))
  assert.ok(mm>threshold.torso_mm,'only '+mm)
})

test('a recording that changed is refused',()=>{
  assert.throws(()=>recorded('record.mjs'),/not the recorded file/)
})

test('runs repeat bit for bit, and a restored state leaves no trace of a detour',()=>{
  const s=scenes[3],once=run(s).frames
  assert.deepEqual(run(s).frames,once)
  const detour=play(live,s.make,s.config,s.motion,{before(player,f){
    if(f!==40)return
    const saved=player.snapshot()
    const frame={positions:new Array(3*200).fill(0),joints:[0,1.3,0],rotations:[0,0,0,1]}
    for(let i=0;i<3;i++)player.apply(frame,(f+i)/fps)
    player.restore(saved)
  }})
  assert.deepEqual(detour.frames,once)
})

test('a one-second stall, a leap across the room and reversed time leave it whole',()=>{
  const {cages,positions,joint}=scenes[0].make({firmness:50,damping:35,support:10})
  live.settleCages(positions.slice(),cages)
  const player=live.cageMotion({jointNames:['joint']},{rotations:[0,0,0,1],joints:joint.toArray()},cages,'joint')
  const at=(time,x=0,y=0)=>{
    const frame={positions:positions.slice(),joints:[joint.x+x,joint.y+y,joint.z],rotations:[0,0,0,1]}
    player.apply(frame,time)
    let far=0
    for(let i=0;i<positions.length;i+=3)far=Math.max(far,Math.hypot(frame.positions[i]-positions[i],frame.positions[i+1]-positions[i+1],frame.positions[i+2]-positions[i+2]))
    return far
  }
  at(0);at(1/60);at(1.02,.1);at(1.04,5)
  assert.ok(at(1.05)<.1);at(.9);at(.88)
  // Shaken by 40 cm every frame, just under the leap that starts it anew.
  let time=1
  for(let i=0;i<120;i++)assert.ok(at(time+=1/60,(i%2)*.4)<1)
  for(let i=0;i<120;i++)at(time+=1/60)
  // And then it is still.
  const settled=at(time+=1/60)
  for(let i=0;i<60;i++)at(time+=1/60)
  assert.ok(Math.abs(at(time+=1/60)-settled)<1e-5)
  assert.ok(player.stats().every(v=>v.minJ>.7&&Math.abs(v.volumeRatio-1)<1e-3))
})

test('a seek equals a fresh start, and 30 and 60 frames a second agree',()=>{
  const start=()=>{
    const {cages,positions,joint}=scenes[0].make({firmness:50,damping:35,support:10})
    live.settleCages(positions.slice(),cages)
    const player=live.cageMotion({jointNames:['joint']},{rotations:[0,0,0,1],joints:joint.toArray()},cages,'joint')
    return (time,y,seek)=>{
      const frame={positions:positions.slice(),joints:[joint.x,joint.y+y,joint.z],rotations:[0,0,0,1]}
      player.apply(frame,time,seek)
      return frame.positions
    }
  }
  const moved=start()
  for(let i=0;i<30;i++)moved(i/60,.05*Math.sin(i/4))
  assert.deepEqual(moved(3,.01,true),start()(3,.01))
  const step=hz=>{
    const at=start(),out=[]
    for(let i=0;i<=hz;i++){
      const p=at(i/hz,Math.min(i/hz*30,1)*.012)
      if(i%(hz/30)===0)out.push(p)
    }
    return out
  }
  const [a,b]=[30,60].map(step)
  a.forEach((p,n)=>p.forEach((v,i)=>assert.ok(Math.abs(v-b[n][i])<.0002,n+' '+Math.abs(v-b[n][i]))))
})
