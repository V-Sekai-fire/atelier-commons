// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../src/physics/avbd.js'
import {stretch} from '../../src/physics/stretch.js'

const gravity=9.81,dt=1/120

function chain(points,rest,pins,options={}){
  const count=points.length,ends=[]
  for(let i=1;i<count;i++)ends.push(i-1,i)
  const term=stretch({ends,rest})
  const solver=make_solver({position:points.flat(),mass:new Array(count).fill(.002),
    pinned:points.map((_,i)=>pins.includes(i)),terms:[term],...options})
  for(let i=0;i<count;i++)solver.body.acceleration[3*i+1]=-gravity
  return {solver,term}
}
const at=(solver,i)=>[...solver.body.position.subarray(3*i,3*i+3)]

// Equal weights on a massless inextensible chain. The horizontal pull H is
// the same in every link and the vertical one falls by one weight a vertex.
function discrete_catenary(links,length,span,weight){
  const width=H=>{
    let x=0
    for(let j=0;j<links;j++)x+=length*H/Math.hypot(H,((links-1)/2-j)*weight)
    return x
  }
  let low=1e-9,high=1e6*weight
  for(let i=0;i<200;i++){const H=Math.sqrt(low*high);if(width(H)<span)low=H;else high=H}
  const H=low,out=[[0,0,0]]
  for(let j=0;j<links;j++){
    const V=((links-1)/2-j)*weight,T=Math.hypot(H,V),[x,y]=out[j]
    out.push([x+length*H/T,y-length*V/T,0])
  }
  return out
}

// Largest distance to the exact places, and largest speed left.
function settle(solver,exact){
  solver.body.drag=6
  for(let i=0;i<120*8;i++)solver.step(dt)
  return {error:exact.reduce((m,p,i)=>Math.max(m,Math.hypot(...at(solver,i).map((v,k)=>v-p[k]))),0),
    speed:solver.body.velocity.reduce((m,v)=>Math.max(m,Math.abs(v)),0)}
}

test('a chain let go sideways hangs straight, each link carrying the weight below it',t=>{
  const count=16,length=.02
  const run=iterations=>{
    const {solver,term}=chain(Array.from({length:count},(_,i)=>[i*length,0,0]),length,[0],{iterations})
    const result=settle(solver,Array.from({length:count},(_,i)=>[0,-i*length,0]))
    return {...result,force:term.rows.lambda.reduce((m,v,i)=>Math.max(m,Math.abs(v/((count-1-i)*.002*gravity)-1)),0)}
  }
  const few=run(10),many=run(40)
  t.diagnostic(JSON.stringify({few,many}))
  assert.ok(many.error<1e-4&&many.force<.02,'40 sweeps')
  assert.ok(few.error<1e-3&&few.speed<1e-3,'10 sweeps')
})

test('a chain held at both ends settles on the exact discrete catenary',t=>{
  const links=20,length=.02,span=.28,exact=discrete_catenary(links,length,span,.002*gravity)
  assert.ok(Math.hypot(exact[links][0]-span,exact[links][1])<1e-9)
  const start=Array.from({length:links+1},(_,i)=>[span*i/links,-.1*Math.sin(Math.PI*i/links),.01*Math.sin(i)*(i%links?1:0)])
  const run=iterations=>settle(chain(start,length,[0,links],{iterations}).solver,exact)
  const few=run(10),many=run(40)
  // Planted: without the dual update no multiplier holds the length.
  const {solver,term}=chain(start,length,[0,links],{iterations:40})
  const broken=make_solver({position:start.flat(),mass:new Array(links+1).fill(.002),pinned:start.map((_,i)=>i%links===0),
    terms:[{...term,dual(){}}],iterations:40})
  broken.body.acceleration.set(solver.body.acceleration)
  const planted=settle(broken,exact)
  t.diagnostic(JSON.stringify({few,many,planted}))
  assert.ok(many.error<1e-4,'40 sweeps')
  assert.ok(few.error<1e-3&&few.speed<1e-3,'10 sweeps')
  assert.ok(planted.error>5e-3)
})

test('neighbours never share a colour, and the order inside a colour cannot matter',()=>{
  const build=()=>chain(Array.from({length:12},(_,i)=>[i*.02,0,0]),.02,[0]).solver
  const a=build(),b=build()
  assert.equal(a.colours,2)
  const swap=(solver,offsets=solver.colour_offsets)=>{
    for(let c=0;c+1<offsets.length;c++)solver.order.subarray(offsets[c],offsets[c+1]).reverse()
  }
  swap(b)
  const run=s=>{for(let i=0;i<60;i++)s.step(dt);return s.body.position}
  assert.deepEqual(run(a),run(b))
  assert.deepEqual(run(build()),run(build()))
  // Planted: put every vertex in one colour, so neighbours solve together.
  const c=build(),d=build()
  swap(d,[0,d.order.length])
  assert.notDeepEqual(run(c),run(d))
})
