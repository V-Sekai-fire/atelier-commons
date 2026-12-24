// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../../src/physics/avbd.js'
import {stretch} from '../../../src/physics/stretch.js'
import {bend} from '../../../src/hair-studio/bend.js'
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
