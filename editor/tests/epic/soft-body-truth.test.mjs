// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Soft tissue against the recorded exact motion of its model (truth/README.md).
import test from 'node:test'
import assert from 'node:assert/strict'
import * as live from '../../src/epic/soft-body.js'
import {makeCage} from '../../src/epic/soft-body.js'
import {Quaternion,Vector3} from 'three'
import {tissue,cage_vertices} from '../../src/epic/tissue.js'
import {scenes,later,threshold,fades,play,fps,motions,chest,hips,settings} from './torso-scenes.mjs'
import {world} from './truth/solve.mjs'
import {recorded} from './truth/read.mjs'

const length=(f,i,g)=>Math.hypot(f[i]-g[i],f[i+1]-g[i+1],f[i+2]-g[i+2])
function difference(a,b){
  let worst=0
  a.frames.forEach((f,n)=>{for(let i=0;i<f.length;i+=3)worst=Math.max(worst,length(f,i,b.frames[n]))})
  return worst*1000
}
const truth=recorded('truth.txt'),cached=new Map()
const answer=s=>{
  if(!cached.has(s.name))cached.set(s.name,play(truth.get(s.name),s.make,s.config,s.motion))
  return cached.get(s.name)
}
const run=(s,make=s.make)=>play(live,make,s.config,s.motion)
const extreme=s=>s.name.includes('softest')||s.name.includes('violent')

test('soft tissue moves within a pixel of the converged motion in the torso view',t=>{
  const misses=[]
  for(const s of [...scenes,...later]){
    const r=run(s),mm=difference(answer(s),r),stats=r.stats.flat()
    const volume=Math.max(...stats.map(v=>Math.abs(v.volumeRatio-1))),J=Math.min(...stats.map(v=>v.minJ))
    t.diagnostic(`${s.name}: ${mm.toFixed(3)} mm, ${(mm/threshold.torso_mm).toFixed(2)} pixels in the torso view, ${(mm/threshold.closest_mm).toFixed(0)} at the closest; volume ${volume.toExponential(1)}, smallest J ${J.toFixed(2)}`)
    // The softest setting and the violent motion are beyond any clip.
    if(!(mm<threshold.torso_mm*(extreme(s)?3:1)))misses.push(s.name+' '+mm+' mm')
    if(!(volume<threshold.volume&&J>.4))misses.push(s.name+' volume '+volume+' J '+J)
  }
  assert.deepEqual(misses,[])
})

test('standing upright shows the sculpt itself, and every other pose rests where the model says',t=>{
  const x=new Vector3(1,0,0),z=new Vector3(0,0,1)
  for(const [make,config] of [[chest,'usual'],[hips,'usual']])
    for(const [pose,axis,angle] of [['upright',x,0],['on the back',x,-Math.PI/2],['on the front',x,Math.PI/2],['on the side',z,Math.PI/2]]){
      const {cages}=make(settings[config]),q=new Quaternion().setFromAxisAngle(axis,angle),t0=new Vector3()
      const system=tissue(cages)
      system.reset(q,t0)
      const x0=system.solver.body.position,exact=world(cages)
      const speed=exact.settle(q,t0,1/12000)
      let off=0,shift=0
      exact.x.forEach((v,i)=>{off=Math.max(off,Math.abs(v-x0[i]))})
      cages.forEach((_,c)=>system.offsets(c,Array.from({length:cage_vertices},()=>new Vector3())).forEach(d=>{shift=Math.max(shift,d.length())}))
      t.diagnostic(make.name+' '+config+' '+pose+': moved '+(1000*shift).toFixed(3)+' mm, from rest '+(1000*off).toFixed(4)+' mm')
      assert.ok(speed<1e-4,make.name+' '+pose+' still moves at '+speed)
      if(!angle)assert.ok(shift<1e-12,'the sculpt moved '+shift)
      assert.ok(1000*off<threshold.torso_mm/4,make.name+' '+pose+' '+off)
    }
})

test('a large chest has one resting shape in a pose, whichever side it came from',()=>{
  const {cages}=chest(settings.usual),x=new Vector3(1,0,0),z=new Vector3(0,0,1),still=new Vector3()
  const large=cages.map(c=>makeCage({...c,apex:c.root.clone().addScaledVector(c.normal,.109),
    tangent:new Vector3(c.normal.z*c.sign,0,-.39).normalize(),width:.09,height:.095,depth:.109,points:[]}))
  // The softest setting too: only the skin keeps it from folding.
  for(const mu of [550,92]){
  const ends=new Map()
  large.forEach(c=>{c.mu=mu})
  for(const side of [1,-1])for(const [pose,angle] of [['front',1],['lean',.5],['back',-1],['upright',0]]){
    const upright=new Quaternion(),lying=new Quaternion().setFromAxisAngle(z,side*Math.PI/2)
    const end=new Quaternion().setFromAxisAngle(x,angle*Math.PI/2),q=new Quaternion(),system=tissue(large)
    system.reset(upright,still)
    // Over a second onto the side, a second there, a second to the pose, and
    // there until a swing as large as the chest has faded.
    const seconds=3+fades(large[0].depth,1e-4,large[0].damping)
    for(let i=1;i<=system.rate*seconds;i++){
      const s=i/system.rate,ease=k=>k*k*(3-2*k)
      if(s<1)q.slerpQuaternions(upright,lying,ease(s))
      else if(s<2)q.copy(lying)
      else if(s<3)q.slerpQuaternions(lying,end,ease(s-2))
      else q.copy(end)
      system.step(1/system.rate,q,still)
    }
    const at=system.solver.body.position,other=ends.get(pose)
    if(other)assert.ok(at.every((v,i)=>Math.abs(v-other[i])<1e-4),mu+' '+pose)
    ends.set(pose,at)
  }
  }
})

test('planted: tissue ten times easier to compress is seen',()=>{
  for(const s of scenes.filter(extreme)){
    const {stats}=run(s,(...args)=>{
      const made=s.make(...args)
      for(const c of made.cages)c.bulk_ratio/=10
      return made
    })
    const volume=Math.max(...stats.flat().map(v=>Math.abs(v.volumeRatio-1)))
    assert.ok(volume>threshold.volume,s.name+' only '+volume)
  }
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

// The four pieces of a torso, each on its own scene positions. Two seconds of
// the violent motion, which touches every wall.
const torso=order=>{
  const positions=[],regions=[chest,hips].map(make=>make(settings.usual,positions)),still=positions.slice()
  const pieces=regions.flatMap(({cages,joint},n)=>cages.map(c=>
    live.cageMotion({jointNames:['joint']},{rotations:[0,0,0,1],joints:joint.toArray()},[c],'joint')).map(p=>({p,joint})))
  const seen=pieces.map(()=>[])
  return {pieces,seen,at(f){
    const [offset,q]=motions.violent.at(f/fps)
    for(const n of order(f)){
      const {p,joint}=pieces[n],frame={positions:still.slice(),joints:joint.clone().add(offset).toArray(),rotations:q.toArray()}
      p.apply(frame,f/fps)
      seen[n].push(frame.positions)
    }
  }}
}
test('the pieces are independent: together, apart and in any order give the same bits',()=>{
  const played=(order,exchange)=>{
    const t=torso(order)
    for(let f=0;f<=120;f++){t.at(f);exchange?.(t,f)}
    return t.seen
  }
  const equal=(a,b)=>a.every((frames,n)=>frames.length===b[n].length&&frames.every((p,f)=>p.every((v,i)=>v===b[n][f][i])))
  const together=played(()=>[0,1,2,3])
  for(let n=0;n<4;n++)assert.ok(equal([played(()=>[n])[n]],[together[n]]),'piece '+n+' alone')
  for(const order of [()=>[3,1,0,2],f=>[f%4,(f+3)%4,(f+2)%4,(f+1)%4]])assert.ok(equal(played(order),together),'order')
  // Handed on at every tenth frame: the state is all that the next owner needs.
  const handed=torso(()=>[0,1,2,3])
  for(let f=0;f<=120;f++){
    if(f&&f%10===0){
      const fresh=torso(()=>[0,1,2,3])
      fresh.pieces.forEach(({p},n)=>{p.restore(handed.pieces[n].p.snapshot());handed.pieces[n].p=p})
    }
    handed.at(f)
  }
  assert.ok(equal(handed.seen,together),'handed on')
  // Planted: a piece that reads a neighbour's state, once, by a nanometre.
  const reads=order=>played(order,(t,f)=>{
    if(f!==60)return
    const own=t.pieces[1].p.snapshot(),other=t.pieces[0].p.snapshot()
    own[0][9+81-1]+=1e-9*(other?other[0][9+81-1]:0)
    t.pieces[1].p.restore(own)
  })
  assert.ok(!equal(reads(()=>[0,1,2,3]),together),'not seen')
})

test('a one-second stall, a leap across the room and reversed time leave it whole',()=>{
  const {cages,positions,joint}=scenes[0].make({firmness:50,damping:35,support:10})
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
  for(let i=0;i<fps*fades(.4,1e-5,cages[0].damping);i++)at(time+=1/60)
  // And then it is still.
  const settled=at(time+=1/60)
  for(let i=0;i<60;i++)at(time+=1/60)
  assert.ok(Math.abs(at(time+=1/60)-settled)<1e-5)
  assert.ok(player.stats().every(v=>v.minJ>.7&&Math.abs(v.volumeRatio-1)<threshold.volume))
})

test('a body first seen while it moves does not jolt',()=>{
  const {cages,positions,joint}=chest(settings.usual)
  const player=live.cageMotion({jointNames:['joint']},{rotations:[0,0,0,1],joints:joint.toArray()},cages,'joint')
  const cut=[0,2]
  let far=0
  for(const start of cut)for(let i=0;i<30;i++){
    const z=3.2*i/fps,rigid=positions.map((v,k)=>k%3===2?v+z:v),frame={positions:rigid.slice(),joints:[joint.x,joint.y,joint.z+z],rotations:[0,0,0,1]}
    player.apply(frame,start+i/fps)
    frame.positions.forEach((v,k)=>{far=Math.max(far,Math.abs(v-rigid[k]))})
  }
  assert.ok(far<1e-6,'moved '+1000*far+' mm')
})

test('a seek equals a fresh start, and 30 and 60 frames a second agree',()=>{
  const start=()=>{
    const {cages,positions,joint}=scenes[0].make({firmness:50,damping:35,support:10})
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
