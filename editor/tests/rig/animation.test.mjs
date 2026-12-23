// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {Bone,Quaternion,Vector3} from 'three'
import {maxFrames,trackTable} from '../../src/rig/animation.js'

function rig(count){
  const bones=Array.from({length:count},()=>new Bone())
  return {bones,bind:bones.map(b=>({position:b.position.clone(),quaternion:b.quaternion.clone(),scale:b.scale.clone()}))}
}
test('a ten minute recording fits',()=>assert.equal(maxFrames,30001))
test('only channels that move are kept, with their still frames before that',()=>{
  const r=rig(3),n=40,table=trackTable(r,n),axis=new Vector3(0,0,1),expected=[]
  for(let f=0;f<n;f++){
    // Joint 1 turns through a full circle and more. Joint 2 waits, then moves.
    r.bones[1].quaternion.copy(new Quaternion().setFromAxisAngle(axis,(f*.4)%(2*Math.PI)))
    r.bones[2].position.x=Math.max(0,f-10)
    expected.push(r.bones[1].quaternion.clone())
    table.record(f)
  }
  const clip=table.complete('take',Float32Array.from({length:n},(_,i)=>i/50))
  assert.deepEqual(clip.tracks.map(t=>t.name),[r.bones[1].uuid+'.quaternion',r.bones[2].uuid+'.position'])
  const [turn,move]=clip.tracks
  assert.equal(turn.times.length,n)
  for(let f=0;f<n;f++){
    const q=[...turn.values.slice(4*f,4*f+4)],dot=(a,b)=>a.reduce((s,v,i)=>s+v*b[i],0)
    assert.ok(Math.abs(Math.abs(dot(q,expected[f].toArray()))-1)<1e-6)
    // Neighbours stay on the same side, so nothing spins the long way round.
    if(f)assert.ok(dot(q,[...turn.values.slice(4*f-4,4*f)])>0)
  }
  const at=t=>move.createInterpolant(new Float32Array(3)).evaluate(t)[0]
  for(const f of [0,5,10,11,25,39])assert.ok(Math.abs(at(f/50)-Math.max(0,f-10))<1e-3)
})
test('a rig that never moves is refused',()=>{
  const r=rig(2),table=trackTable(r,2)
  table.record(0);table.record(1)
  assert.throws(()=>table.complete('still',Float32Array.of(0,.02)),/no motion/)
})
