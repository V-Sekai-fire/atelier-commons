// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../../src/physics/avbd.js'
import {stretch} from '../../../src/physics/stretch.js'
import {bend} from '../../../src/hair-studio/bend.js'
import {pull} from '../../../src/physics/pull.js'
import {contact,plane} from '../../../src/physics/contact.js'
import {shakeForce} from '../../../src/hair-studio/dynamics.js'
import {make_solver as make_runs,coupled_stretch} from './runs.mjs'
import {reference} from './truth.mjs'

const count=24,spacing=.1/(count-1)
const straight=Float64Array.from({length:3*count},(_,k)=>k%3?0:spacing*k/3)
const triples=Int32Array.from({length:3*(count-2)},(_,k)=>Math.floor(k/3)+k%3)
const none=new Float64Array(count)
const tip=p=>p[3*count-2]

// A beam of hinges, clamped at its first two vertices, with a point load on
// every other one. Each hinge turns by its moment over its stiffness.
const load=.02,bending=.23
let sum=0
for(let m=1;m<=count-2;m++)sum+=m*m*(m+1)/2
const droop=-load*spacing**3/bending*sum

function settle_strand(stiffness){
  const solver=make_solver({position:straight,mass:new Float64Array(count).fill(1),pinned:[1,1],iterations:160,quantum:0,
    terms:[stretch({ends:Array.from({length:2*(count-2)},(_,k)=>1+Math.floor(k/2)+k%2),rest:spacing}),
      bend({triples,shape:straight,stiffness})]})
  solver.body.drag=40
  for(let i=0;i<count;i++)solver.body.acceleration[3*i+1]=-load
  for(let i=0;i<480;i++)solver.step(1/120)
  return solver.body.position
}

test('the reference droops as a clamped beam does',()=>{
  const strand=reference({shape:straight,pull:none,bending,drag:40,load:()=>[0,-load,0],dt:1/240})
  for(let i=0;i<960;i++)strand.step(i/240)
  assert(Math.abs(tip(strand.position)/droop-1)<1e-4)
})
test('the reference swings as a pendulum does',()=>{
  const l=.1,angle=.05,dt=1/960
  const strand=reference({shape:[0,l+.1,0,0,l,0,l*Math.sin(angle),l-l*Math.cos(angle),0],pull:none,bending:0,drag:0,
    load:()=>[0,-9.81,0],dt})
  const crossings=[]
  for(let i=0,before=1;crossings.length<3;i++){
    const x=strand.step(i*dt)[6]
    if(before>0&&x<=0)crossings.push((i+before/(before-x))*dt)
    before=x
  }
  const period=2*Math.PI*Math.sqrt(l/9.81)*(1+angle**2/16)
  assert(Math.abs((crossings[2]-crossings[0])/2/period-1)<1e-4)
})
test('the bending term droops as a clamped beam does, and 20% too stiff is noticed',()=>{
  const error=stiffness=>Math.abs(tip(settle_strand(stiffness))/droop-1)
  assert(error(bending)<.01,'error '+error(bending))
  assert(error(1.2*bending)>.1)
})
test('a styled bend turns with the strand and is at rest in any direction',()=>{
  const shape=Float64Array.from({length:9},(_,k)=>[0,0,0,.01,.002,0,.018,.009,.003][k])
  const term=bend({triples:[0,1,2],shape,stiffness:1})
  // Turn about an axis across the chord, which is the turn that has no twist.
  const chord=[.018,.009,.003],l=Math.hypot(...chord),t=chord.map(v=>v/l)
  const n=Math.hypot(t[0],t[1]),axis=[t[1]/n,-t[0]/n,0],c=Math.cos(1.1),s=Math.sin(1.1)
  const turned=new Float64Array(9)
  for(let i=0;i<9;i+=3){
    const v=shape.subarray(i,i+3),d=axis[0]*v[0]+axis[1]*v[1]
    turned[i]=c*v[0]+s*axis[1]*v[2]+(1-c)*d*axis[0]
    turned[i+1]=c*v[1]-s*axis[0]*v[2]+(1-c)*d*axis[1]
    turned[i+2]=c*v[2]+s*(axis[0]*v[1]-axis[1]*v[0])
  }
  term.begin({position:turned,gamma:1,alpha:1})
  for(const error of term.rows.error)assert(Math.abs(error)<1e-12)
  // Put a real bend in, and the rows must see it.
  turned[8]+=.002
  term.begin({position:turned,gamma:1,alpha:1})
  assert(Math.max(...term.rows.error.map(Math.abs))>.05)
})
test('equal input gives equal bits',()=>assert.deepEqual(settle_strand(bending),settle_strand(bending)))

test('the force of a turned bend is the derivative of its energy',()=>{
  const shape=[0,0,0,.01,.002,0,.018,.009,.003],place=[0,0,0,.009,.004,.002,.015,.014,-.001]
  const at=position=>{
    const term=bend({triples:[0,1,2],shape,stiffness:1}),body={position:Float64Array.from(position),gamma:1,alpha:1}
    term.begin(body)
    return {term,body,energy:term.rows.error.reduce((sum,e)=>sum+term.stiffness[0]*e*e/2,0)}
  }
  const {term,body}=at(place),h=1e-7
  for(let i=0;i<9;i++){
    const system=new Float64Array(9),more=place.slice(),less=place.slice()
    more[i]+=h;less[i]-=h
    term.primal(Math.floor(i/3),[Math.floor(i/3)],0,1,system,body)
    assert(Math.abs((at(more).energy-at(less).energy)/(2*h)-system[6+i%3])<.01)
  }
})

// A curled strand of 200 mm in the shake test.
function curl(){
  const shape=new Float64Array(3*count),step=.2/(count-1)
  for(let j=1;j<count;j++){
    const a=1.2*Math.sin(9*(j-1)/(count-1))
    shape[3*j]=shape[3*j-3]+step*Math.sin(a);shape[3*j+1]=shape[3*j-2]-step*Math.cos(a)
  }
  return {shape,step,pull:Array.from({length:count},(_,j)=>(.02216+.002*(1-j/(count-1)))*14400)}
}
const load_at=(time,i)=>[shakeForce(time)*(.6+2*i/(count-1)),-5,0]
const free=Array.from({length:count-2},(_,i)=>i+2)
function shaken(make,options,{pulling=1,rate=1,frames=60,stiffness=1e9,floor=false}={}){
  const {shape,step,pull:springs}=curl()
  const solver=make({position:shape,mass:new Float64Array(count).fill(1),pinned:[1,1],quantum:0,...options,terms:[
    pull({vertices:free,target:shape.subarray(6),stiffness:free.map(i=>pulling*springs[i])}),
    coupled_stretch(stretch({ends:free.flatMap(i=>[i-1,i]),rest:step,stiffness})),
    bend({triples,shape,stiffness:9.4e-4/step}),
    ...(floor?[contact({vertices:free,surface:plane([0,1,0],-.15),friction:.4})]:[])]})
  solver.body.drag=28.8
  const path=[]
  for(let n=1;n<=frames*2*rate;n++){
    for(let i=0;i<count;i++)solver.body.acceleration.set(load_at(n/120/rate,i),3*i)
    solver.step(1/120/rate)
    if(n%(2*rate)===0)path.push(solver.body.position.slice())
  }
  return path
}
test('a run of one vertex gives the bits of the shared solver',()=>{
  for(const stiffness of [Infinity,1e9]){
    const options={iterations:5},how={stiffness,floor:true}
    assert.deepEqual(shaken(make_runs,options,how),shaken(make_solver,options,how))
  }
})
test('a strand moved as one run is within 0.5 mm of the reference, and a 20% wrong pull is not',()=>{
  const {shape,step,pull:springs}=curl(),rate=8,truth=[]
  const strand=reference({shape,pull:springs,bending:9.4e-4/step,drag:28.8,load:load_at,dt:1/120/rate})
  for(let n=1;n<=120*rate;n++){
    strand.step((n-1)/120/rate)
    if(n%(2*rate)===0)truth.push(strand.position)
  }
  const worst=path=>{
    let far=0
    path.forEach((p,f)=>{for(let k=0;k<3*count;k+=3)far=Math.max(far,Math.hypot(p[k]-truth[f][k],p[k+1]-truth[f][k+1],p[k+2]-truth[f][k+2]))})
    return far
  }
  const options={iterations:2,runs:[free]},right=worst(shaken(make_runs,options,{rate:4}))
  assert(right<5e-4,'worst '+right)
  assert(worst(shaken(make_runs,options,{rate:4,pulling:1.2}))>5e-4)
})

// HAIR_STRAND_KERNEL is the folder that `nix build .#strand_kernel` made.
const folder=process.env.HAIR_STRAND_KERNEL
if(folder)test('the kernel keeps strands on the reference and out of the head, and notices faults',async()=>{
  const kernel=await import('./kernel.mjs')
  const id=1,strands=4,shape=kernel.styled('long',2*Math.PI*id/strands)
  for(const movement of Object.keys(kernel.movements)){
    const strand=reference({shape,pull:kernel.pulls,bending:kernel.bending('long'),drag:kernel.drag,ball:kernel.ball,
      load:kernel.load(movement,shape,id),dt:kernel.dt/8}),truth=[]
    for(let n=0;n<8*120;n++){
      strand.step(n*kernel.dt/8)
      if(n%8===7)truth.push(strand.position)
    }
    const run=how=>{
      const made=kernel.instantiate(folder+'/strands-float.wasm',strands,'long')
      let far=0,depth=0
      for(const p of truth){
        made.step(movement,2,2,how)
        const q=made.place(id)
        for(let k=6;k<72;k+=3){
          far=Math.max(far,Math.hypot(p[k]-q[k],p[k+1]-q[k+1],p[k+2]-q[k+2]))
          depth=Math.max(depth,kernel.ball.radius-Math.hypot(...[0,1,2].map(d=>q[k+d]-kernel.ball.center[d])))
        }
      }
      return {far,depth}
    }
    const right=run()
    assert(right.far<5e-4&&right.depth<1e-4,movement+JSON.stringify(right))
    assert(run({pulling:1.2}).far>5e-4,movement)
    assert(run({contact:0}).depth>1e-3,movement)
  }
})
