// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {cardStrands,clearNeck,neckRadius,rings} from '../../src/hair-studio/card-strands.js'
import {scalpRadius} from '../../src/portrait/scalp.js'
import {madeHead} from './truth/head.mjs'

const {sin,cos,hypot,PI}=Math,stations=24,stride=3*stations
const radius=scalpRadius(madeHead())
// A flat lock from the crown down the side in one direction, 24 mm wide.
function lock(angle,lift=.012){
  const card=new Float32Array(rings*12)
  for(let j=0;j<rings;j++){
    const polar=.25+1.75*j/(rings-1),up=PI/2-polar,r=.001*radius(angle,up)+lift
    const p=[r*cos(up)*sin(angle),1.61+r*sin(up),.01+r*cos(up)*cos(angle)],side=[cos(angle),0,-sin(angle)],out=[sin(angle)*cos(up),sin(up),cos(angle)*cos(up)]
    ;[[side,.012],[out,.002],[side,-.012],[out,-.002]].forEach(([v,s],k)=>card.set(p.map((x,d)=>x+v[d]*s),12*j+3*k))
  }
  return card
}
const locks=Array.from({length:40},(_,i)=>lock(2*PI*i/40))
// Mean distance in millimetres from strand points past the root to the nearest middle of a card.
function stray(fibers,cards){
  const middles=cards.flatMap(c=>Array.from({length:rings},(_,j)=>[0,1,2].map(d=>(c[12*j+d]+c[12*j+6+d])/2)))
  let sum=0,count=0
  for(let i=0;i<fibers.length;i+=stride*50)for(let j=8;j<stations;j+=3){
    const p=fibers.subarray(i+3*j,i+3*j+3)
    sum+=Math.min(...middles.map(m=>hypot(m[0]-p[0],m[1]-p[1],m[2]-p[2])));count++
  }
  return 1000*sum/count
}
test('strands follow their cards',()=>{
  const {fibers,src}=cardStrands(locks,radius)
  assert.equal(fibers.length,20000*stride)
  assert.ok(src.length>0&&fibers.every(Number.isFinite))
  assert.ok(stray(fibers,locks)<8,'strands stray '+stray(fibers,locks)+' mm')
  // The same measure sees strands that belong to other cards.
  assert.ok(stray(fibers,locks.map(c=>c.map((v,i)=>i%3===1?v-.05:v)))>12)
})
test('every strand starts on the scalp',()=>{
  const {fibers}=cardStrands(locks,radius)
  for(let i=0;i<fibers.length;i+=stride){
    const x=fibers[i],y=fibers[i+1]-1.61,z=fibers[i+2]-.01,r=1000*hypot(x,y,z)
    assert.ok(Math.abs(r-radius(Math.atan2(x,z),Math.asin(1000*y/r)))<.5)
  }
})
test('a card inside the neck comes out and keeps its shape',()=>{
  // A round neck of 60 mm, open at both ends.
  const anchor=[],triangles=[],sides=48
  for(const y of [1.4,1.6])for(let i=0;i<sides;i++)anchor.push(.06*sin(2*PI*i/sides),y,.06*cos(2*PI*i/sides))
  for(let i=0;i<sides;i++){const a=i,b=(i+1)%sides;triangles.push(a,b,sides+a,b,sides+b,sides+a)}
  const skin=neckRadius({anchor,triangles}),card=new Float32Array(rings*12)
  for(let j=0;j<rings;j++)for(const [k,[x,z]] of [[.01,0],[0,.002],[-.01,0],[0,-.002]].entries())card.set([x,1.62-.2*j/(rings-1),-.03+z],12*j+3*k)
  const least=c=>{let r=1;for(let i=0;i<c.length;i+=3)if(c[i+1]>1.455&&c[i+1]<1.58)r=Math.min(r,hypot(c[i],c[i+2]));return r}
  assert.ok(least(card)<.04)
  const [out]=clearNeck([card],skin)
  assert.ok(least(out)>=.059)
  for(let j=0;j<rings;j++)assert.ok(Math.abs(hypot(out[12*j]-out[12*j+6],out[12*j+2]-out[12*j+8])-.02)<1e-6)
  const clear=card.map((v,i)=>i%3===2?v-.1:v)
  assert.deepEqual(clearNeck([clear],skin)[0],clear)
})
test('cards too short for a strand are refused',()=>assert.throws(()=>cardStrands([lock(0).fill(0)],()=>1e6),/too short/))
