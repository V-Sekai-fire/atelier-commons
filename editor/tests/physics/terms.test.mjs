// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../src/physics/avbd.js'
import {pull} from '../../src/physics/pull.js'
import {stretch} from '../../src/physics/stretch.js'
import {contact,plane,ellipsoid} from '../../src/physics/contact.js'

const gravity=9.81,dt=1/120
function drop(position,terms,options){
  const solver=make_solver({position,mass:new Array(position.length/3).fill(.01),terms,...options})
  for(let i=1;i<position.length;i+=3)solver.body.acceleration[i]=-gravity
  return solver
}
const run=(solver,steps)=>{for(let i=0;i<steps;i++)solver.step(dt)}

test('a free vertex falls and a pulled one hangs at its spring length or its weld',()=>{
  const spring=pull({vertices:[1],target:[1,0,0],stiffness:5}),weld=pull({vertices:[2],target:[2,0,0]})
  const solver=drop([0,0,0, 1,0,0, 2,.03,0],[spring,weld]),p=solver.body.position
  run(solver,120)
  // One second. The first two steps have no past and add g dt^2/2 each.
  assert.ok(Math.abs(p[1]+.5*gravity)<1.5*gravity*dt*dt,'free fall')
  solver.body.drag=8
  run(solver,1200)
  assert.ok(Math.abs(p[4]+.01*gravity/5)<1e-5)
  assert.ok(Math.hypot(p[6]-2,p[7],p[8])<1e-5)
  assert.ok(Math.abs(weld.rows.lambda[1]+.01*gravity)<1e-3*.01*gravity,'the weld carries the weight')
  // The reading of every row, for looking into a solve.
  const row=solver.readings().find(r=>r.term===1&&r.row===1)
  assert.deepEqual(Object.keys(row),['term','row','vertices','idle','error','multiplier','penalty','force'])
  assert.ok(Math.abs(row.error)<1e-5&&row.multiplier===row.force&&row.vertices[0]===2)
})

test('a swing is followed to second order, and to first with nothing carried over',t=>{
  // One period of a spring of 2 Hz, against the cosine.
  const mass=.01,w=4*Math.PI
  const off=(steps,memory)=>{
    const spring=stretch({ends:[0,1],rest:[1],stiffness:[mass*w*w]})
    const solver=make_solver({position:[0,0,0,1.1,0,0],mass:[1,mass],pinned:[1,0],terms:[spring],iterations:20,...memory})
    let worst=0
    for(let i=1;i<=steps;i++){solver.step(.5/steps);worst=Math.max(worst,Math.abs(solver.body.position[3]-1-.1*Math.cos(w*.5*i/steps)))}
    return worst
  }
  const second=off(200,{})/off(400,{}),first=off(200,{memory:0})/off(400,{memory:0})
  t.diagnostic(`half the step: error ${second.toFixed(2)} times smaller, ${first.toFixed(2)} with nothing carried over; ${(1e3*off(400,{})).toFixed(2)} and ${(1e3*off(400,{memory:0})).toFixed(2)} mm`)
  assert.ok(second>3.4&&first>1.7&&first<2.3)
})

test('a spring that stiffens hangs where its own curve carries the weight, and goes slack',()=>{
  // The same spring under 1, 4 and 16 times the weight: ever less gives.
  const reach=[1,4,16].map(kilograms=>{
    const solver=make_solver({position:[0,0,0,0,-1.1,0],mass:[1,kilograms],pinned:[1,0],terms:[
      stretch({ends:[0,1],rest:1,stiffness:20,stiffening:20,lower:0})]})
    solver.body.acceleration[4]=-9.81;solver.body.drag=4
    for(let i=0;i<3000;i++)solver.step(1/300)
    const strain=-solver.body.position[4]-1
    assert.ok(Math.abs(20*strain*(1+20*strain**4)-9.81*kilograms)<1e-6*kilograms,kilograms+' kg at '+strain)
    return strain
  })
  assert.ok(reach[2]/reach[0]<3)
  // Shorter than its rest length it does nothing: the weight falls freely.
  const solver=make_solver({position:[0,0,0,0,-.5,0],mass:[1,1],pinned:[1,0],terms:[
    stretch({ends:[0,1],rest:1,stiffness:20,stiffening:20,lower:0})]})
  solver.body.acceleration[4]=-9.81
  for(let i=0;i<60;i++)solver.step(1/300)
  assert.ok(Math.abs(solver.body.position[4]+.5+9.81*.02)<2e-3)
})

test('on a slope friction holds below its angle, and slides at the exact rate above it',t=>{
  const slide=(degrees,friction)=>{
    const a=degrees*Math.PI/180,surface=plane([Math.sin(a),Math.cos(a),0])
    const solver=drop([0,0,0],[contact({vertices:[0],surface,friction})]),p=solver.body.position
    run(solver,120)
    return {travel:p[0]*Math.cos(a)-p[1]*Math.sin(a),depth:p[0]*Math.sin(a)+p[1]*Math.cos(a),
      exact:.5*gravity*(Math.sin(a)-friction*Math.cos(a))}
  }
  const held=slide(20,.5),sliding=slide(40,.5),smooth=slide(40,0)
  t.diagnostic(JSON.stringify({held,sliding,smooth}))
  assert.ok(Math.abs(held.travel)<2e-4)
  for(const s of [sliding,smooth])assert.ok(Math.abs(s.travel/s.exact-1)<.02)
  for(const s of [held,sliding,smooth])assert.ok(Math.abs(s.depth)<2e-4)
})

test('a vertex on a smooth ball leaves it where cos = 2/3',t=>{
  const radius=.1,start=.05,term=contact({vertices:[0],surface:ellipsoid([0,0,0],[radius,radius,radius])})
  const solver=drop([radius*Math.sin(start),radius*Math.cos(start),0],
    [term]),p=solver.body.position
  let left=0
  for(let i=0;i<4000&&!left;i++){
    solver.step(1/2000)
    if(!term.rows.lambda[0])left=p[1]/Math.hypot(p[0],p[1])
  }
  const exact=2/3*Math.cos(start)
  t.diagnostic(JSON.stringify({left,exact}))
  assert.ok(Math.abs(left-exact)<.03)
})

test('a fast vertex does not pass through, and a moving floor carries what rests on it',()=>{
  const surface=plane(),solver=drop([0,.5,0],[contact({vertices:[0],surface,friction:.8})]),p=solver.body.position
  solver.body.velocity[1]=-200
  solver.step(dt)
  assert.ok(p[1]>-1e-3,'depth '+p[1])
  run(solver,120)
  assert.ok(Math.abs(p[1])<1e-6,'at rest after the blow '+p[1])
  const before=p[0]
  surface.velocity[0]=.3
  run(solver,120)
  assert.ok(Math.abs(p[0]-before-.3)<.01)
  // Planted: the same drop with no contact goes straight through.
  const open=drop([0,.5,0],[])
  open.body.velocity[1]=-200
  open.step(dt)
  assert.ok(open.body.position[1]<-1)
})
