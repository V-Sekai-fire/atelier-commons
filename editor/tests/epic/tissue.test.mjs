// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {rig} from '../../scripts/qa/shape.mjs'
import {calculate,project} from '../../src/app/models.js'
import {normalizeProject} from '../../src/app/storage.js'
import {breastMotion} from '../../src/epic/breast-physics.js'
import {physicsSettings} from '../../src/epic/breasts.js'
import {Quaternion,Vector3} from 'three'
import {fades,threshold} from './torso-scenes.mjs'
import {loadClip} from '../../src/motion/clip.js'
import {animateIdentity} from '../../src/motion/frame.js'
import {exportBodyDNA,importBodyDNA} from '../../src/dna/index.js'

const b=await rig(),center=b.contours[2].vertex[0]*3,spine=b.jointNames.indexOf('spine_04')
function setup(config={},size=35,key='asian'){
  const s=project(key)
  s.pose='a'
  s.detail.breasts={left:{size},right:{size},physics:config===false?false:physicsSettings(config)}
  return s
}

const tilted=(m,angle)=>{
  const sim=breastMotion(b,m.rest),positions=m.restPositions.slice(),rotations=m.rest.rotations.slice(),k=4*spine
  const q=new Quaternion().setFromAxisAngle(new Vector3(1,0,0),angle).multiply(new Quaternion().fromArray(rotations,k))
  q.toArray(rotations,k)
  sim.apply({positions,joints:m.rest.joints,rotations})
  return Math.hypot(...[0,1,2].map(i=>positions[center+i]-m.restPositions[center+i]))
}
test('Soft tissue keeps the upright sculpt, and sags when tipped by its mass, firmness and support',()=>{
  const original=calculate(b,setup(false)),m=calculate(b,setup())
  assert.deepEqual(m.restPositions,original.restPositions)
  assert.ok(tilted(m,0)<1e-7)
  const sag=tilted(m,-Math.PI/2)
  assert.ok(sag>.006,'sag '+sag)
  assert.ok(tilted(calculate(b,setup({firmness:90})),-Math.PI/2)<sag)
  assert.ok(tilted(calculate(b,setup({support:90})),-Math.PI/2)<sag)
  const big=breastMotion(b,m.rest).stats()[0],small=breastMotion(b,calculate(b,setup({},5)).rest).stats()[0]
  assert.ok(big.mass>small.mass)
  assert.deepEqual(m.restJoints,original.restJoints)
  assert.deepEqual(m.raw,original.raw)
})

function impulse(damping,hz=60,seconds=1){
  const m=calculate(b,setup({damping})),sim=breastMotion(b,m.rest)
  const positions=m.positions.slice(),joints=m.joints.slice(),result=[]
  // Seen standing still first, so that the step is a knock.
  sim.apply({positions:m.positions.slice(),joints,rotations:m.rotations},-1/hz)
  for(let i=0;i<=hz*seconds;i++){
    positions.set(m.positions)
    joints[3*spine+1]=m.joints[3*spine+1]+Math.min(i/hz*30,1)*.012
    sim.apply({positions,joints,rotations:m.rotations},i/hz)
    if(i%(hz/30)===0)result.push(positions[center+1]-m.positions[center+1])
  }
  return result
}
test('A 12 mm step produces lag, rebound and decay, consistent at 30 and 60 Hz',()=>{
  const [{damping}]=calculate(b,setup({damping:35})).rest.breastCages
  const seconds=Math.ceil(fades(.012,.0005,damping)),a=impulse(35,60,seconds),c=impulse(35,30,seconds)
  assert.ok(a[1]<-.003)
  assert.ok(Math.max(...a.slice(2,10))>.002)
  assert.ok(Math.abs(a.at(-1))<.0005)
  for(let i=0;i<a.length;i++)assert.ok(Math.abs(a[i]-c[i])<.0002)
  const energy=d=>impulse(d).slice(3).reduce((sum,x)=>sum+x*x,0)
  assert.ok(energy(90)<energy(5)*.4)
})

test('Full Idle stays finite and volume preserving, seeking resets history',async t=>{
  const s=setup(),m=calculate(b,s),original=m.positions.slice()
  const idle=await loadClip('Idle')
  // Exercise the tissue solver on a repeated vertical bounce over the idle track.
  const clip={...idle,sampler(){
    const sample=idle.sampler({rig:b})
    return time=>{
      const frame=sample(time)
      frame.translations[3*b.jointNames.indexOf('pelvis')+2]+=.068*Math.sin(4*Math.PI*time)
      return frame
    }
  }}
  const player=animateIdentity(b,m,s,clip)
  const rigid=animateIdentity(b,{...m,rest:{...m.rest,breastCages:null}},s,clip)
  let worst=0,minJ=1,peak=0
  for(let i=0;i<clip.frames;i++){
    const time=i/clip.fps,frame=player.pose(time)
    for(const {volumeRatio,minJ:j} of player.physics.stats()){
      worst=Math.max(worst,Math.abs(volumeRatio-1));minJ=Math.min(minJ,j)
    }
    if(i%10===0){
      const p=frame.positions,r=rigid.pose(time).positions
      peak=Math.max(peak,Math.hypot(...p.slice(center,center+3).map((v,k)=>v-r[center+k])))
    }
  }
  t.diagnostic(JSON.stringify({frames:clip.frames,minJ,worst,peak}))
  assert.ok(worst<threshold.volume&&minJ>.5&&peak>.005&&peak<.034)
  const cut=player.pose(14.5,true).positions.slice()
  assert.deepEqual(cut,animateIdentity(b,m,s,clip).pose(14.5).positions)
  assert.deepEqual(original,m.positions)
})

test('Softest settings on a large shape preserve cage volume',()=>{
  const m=calculate(b,setup({firmness:0,damping:0,support:0},45,'soft'))
  const sim=breastMotion(b,m.rest)
  sim.apply({...m,positions:m.positions.slice()})
  for(const {minJ,volumeRatio} of sim.stats()){
    assert.ok(minJ>.45)
    assert.ok(Math.abs(volumeRatio-1)<threshold.volume)
  }
})
test('Physics settings survive project and body DNA reload without applying gravity twice',async()=>{
  const s=setup({firmness:43,support:27,damping:70})
  const m=calculate(b,s)
  const dna=await exportBodyDNA(b,m,{state:s,variant:'body'})
  const file=await importBodyDNA(b,dna)
  const saved=normalizeProject(file.state)
  assert.deepEqual(saved.detail,s.detail)
  const reopened=calculate({...b,evaluate:file.evaluate},saved)
  assert.ok(reopened.rest.breastCages)
  for(let i=0;i<3;i++)assert.ok(Math.abs(reopened.restPositions[center+i]-m.restPositions[center+i])<.000002)
})
