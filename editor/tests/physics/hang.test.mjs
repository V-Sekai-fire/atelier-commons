// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {hang,knots,numbers,packed} from '../../src/physics/strands/hang.js'

// A ball of a head with straight hair down its sides, about a bone a metre and a half up.
const radius=.09,count=24,rest=[1,0,0,0, 0,1,0,1.5, 0,0,1,0]
const guides=new Float32Array(3*knots*count),holds=new Float32Array(count).fill(.05)
for(let g=0;g<count;g++)for(let j=0;j<knots;j++){
  const around=2*Math.PI*g/count,out=radius+.012
  guides.set([out*Math.cos(around),.02-.25*j/(knots-1),out*Math.sin(around)],3*(g*knots+j))
}
const make=(more={})=>hang({guides,holds,bones:rest,shapes:[[0,0,1.5,0,radius,0,1.44,0,radius]],
  numbers:numbers({stiffness:53,damping:16}),every:2,rate:240,...more})
const turned=a=>[Math.cos(a),0,Math.sin(a),0, 0,1,0,1.5, -Math.sin(a),0,Math.cos(a),0]
function play(hair,frames=60,push){
  const seen=[]
  for(let f=1;f<=frames;f++)seen.push(Float64Array.from(hair.run(turned(.7*Math.sin(f/10)),1/60,push)))
  return seen
}
const largest=list=>list.reduce((a,v)=>Math.max(a,Math.abs(v)),0)

test('Hair at rest stays as it is styled',()=>{
  const hair=make()
  for(let f=0;f<30;f++)hair.run(rest,1/60)
  assert.ok(largest(hair.moved)<1e-6)
})
test('Hair swings with the head, keeps its length and stays outside the head',()=>{
  const hair=make(),far=[0,0,0]
  for(let f=1;f<=60;f++){
    hair.run(turned(.7*Math.sin(f/10)),1/60)
    far[0]=Math.max(far[0],largest(hair.moved))
    for(let g=0;g<count;g++)for(let j=2;j<knots-1;j++){
      const at=k=>[0,1,2].map(d=>guides[3*(g*knots+k)+d]+hair.moved[3*(g*knots+k)+d])
      const p=at(j),deep=radius-Math.hypot(p[0],p[1]-Math.min(0,Math.max(-.06,p[1])),p[2])
      far[1]=Math.max(far[1],deep)
      if(j%2===0&&j+2<knots)far[2]=Math.max(far[2],Math.abs(Math.hypot(...at(j+2).map((v,d)=>v-p[d]))/(2*.25/(knots-1))-1))
    }
  }
  assert.ok(far[0]>.01,'it moves')
  assert.ok(far[1]<.003,'no knot is 3 mm inside, was '+far[1])
  assert.ok(far[2]<.05,'no length is 5% off, was '+far[2])
})
test('The bits do not depend on how the guides are shared out, and do on a parameter',()=>{
  const one=play(make({group:24})),many=play(make({group:5}))
  assert.deepEqual(many,one)
  assert.notDeepEqual(play(make({group:24,sweeps:3})),one)
})
test('The memory for another program holds every solver',()=>{
  const hair=make({group:10}),{solver_sizes,solver_integers,solver_reals}=packed(hair)
  assert.equal(solver_sizes.length,6)
  assert.equal(solver_integers.length+solver_reals.length,solver_sizes.reduce((a,v)=>a+v,0))
})
