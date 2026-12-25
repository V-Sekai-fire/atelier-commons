// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair on the one solver moves with a head as the page's strands do
// (src/hair-studio/dynamics.js, driven as preview.js drives it), judged at the
// tips of the same straight hair, 25 cm long, against the head.
//
// Limits, written down before the first run with the air's drag: for every
// movement the mean swing is between 3/4 and 4/3 of the page's, and the tips
// are apart in the mean by no more than a third of the page's mean swing, or
// 10 mm where that is more: a finger's breadth. Two solvers cannot give the
// same bits: the page's lets lengths give a little and takes 120 steps a second.
// Control: without the air's drag at least the walk must fail.
import assert from 'node:assert/strict'
import test from 'node:test'
import {Euler,Quaternion,Vector3} from 'three'
import {simulate,dt} from '../../src/hair-studio/dynamics.js'
import {scalpOrigin} from '../../src/hair-studio/scalp-field.js'
import {hang,knots,numbers} from '../../src/physics/strands/hang.js'

const count=60,fps=60,frames=240,out=.11,long=.25,pivot=new Vector3(...scalpOrigin),groom={stiffness:70,damping:16,wind:0}
const guides=new Float32Array(3*knots*count),holds=new Float32Array(count).fill(.05)
for(let g=0;g<count;g++)for(let j=0;j<knots;j++){
  const around=2*Math.PI*g/count
  guides.set([pivot.x+out*Math.cos(around),pivot.y+.02-long*j/(knots-1),pivot.z+out*Math.sin(around)],3*(g*knots+j))
}
const {sin,cos,min,max,PI}=Math,part=(t,from,time)=>{const w=min(1,max(0,(t-from)/time));return w*w*(3-2*w)}
// Seconds to [turns about x y z, a place].
export const movements={
  turn:t=>[[0,.6*sin(5*t),0],[0,0,0]],
  nod:t=>[[.25*sin(4*t),0,0],[0,0,0]],
  sway:t=>[[0,0,0],[.06*sin(5*t),0,0]],
  walk:t=>[[0,0,0],[0,-.012*(1-cos(2*PI*1.86*t)),-1.3*(t<.45?t*t/.9:t-.225)]],
  turn_and_stop:t=>[[0,1.2*part(t,.3,.5),0],[0,0,0]],
  tilt:t=>[[.5*part(t,0,.5),0,0],[0,0,0]]
}
// Where the tips are against the head, in millimetres, from the page and from here.
export function both(movement,more){
  const page=simulate({out:guides,holds},groom),here=hang({guides,holds,bones:[1,0,0,0,0,1,0,0,0,0,1,0],numbers:numbers(groom),every:2,rate:240,...more})
  const v=()=>new Vector3(),velocity=v(),omega=v(),last_velocity=v(),last_omega=v(),center=v(),last=v(),force=v(),angular=v(),gravity=v()
  const previous=new Quaternion(),delta=new Quaternion(),back=new Quaternion(),tips=[[],[]]
  function pose(t){
    const [turn,to]=movement(t),q=new Quaternion().setFromEuler(new Euler(...turn,'YXZ'))
    return [q,new Vector3(...to).add(pivot).sub(pivot.clone().applyQuaternion(q))]
  }
  const rows=([q,to])=>{const [x,y,z]=[[1,0,0],[0,1,0],[0,0,1]].map(a=>new Vector3(...a).applyQuaternion(q));return [x.x,y.x,z.x,to.x, x.y,y.y,z.y,to.y, x.z,y.z,z.z,to.z]}
  for(let f=0;f<60;f++){here.run(rows(pose(0)),1/fps);for(let k=0;k<2;k++)page.step(0,0,[0,-5,0],angular)}
  for(let f=0;f<frames;f++){
    const [q,to]=pose(f/fps)
    back.copy(q).invert();center.copy(pivot).applyQuaternion(q).add(to)
    if(!f){previous.copy(q);last.copy(center)}
    // preview.js advance()
    velocity.subVectors(center,last).multiplyScalar(fps)
    delta.copy(q).multiply(previous.invert())
    omega.set(delta.x,delta.y,delta.z).multiplyScalar((delta.w<0?-2:2)*fps)
    force.subVectors(last_velocity,velocity).multiplyScalar(fps).addScaledVector(velocity,-12)
    angular.subVectors(last_omega,omega).multiplyScalar(fps).addScaledVector(omega,-12)
    gravity.set(0,-5,0).applyQuaternion(back)
    force.applyQuaternion(back).add(gravity).clampLength(0,15);angular.applyQuaternion(back).clampLength(0,60)
    previous.copy(q);last.copy(center);last_velocity.copy(velocity);last_omega.copy(omega)
    for(let i=0;i<2;i++)page.step(f/fps+i*dt,0,force.toArray(),angular)
    const moved=here.run(rows([q,to]),1/fps)
    for(let g=0;g<count;g++){
      const k=(g+1)*knots-1
      tips[0].push([0,1,2].map(d=>1000*page.delta[4*k+d]));tips[1].push([0,1,2].map(d=>1000*moved[3*k+d]))
    }
  }
  return tips
}
const mean=list=>list.reduce((a,x)=>a+x,0)/list.length
function judged(movement,more){
  const [page,here]=both(movement,more),swing=mean(page.map(p=>Math.hypot(...p)))
  const share=mean(here.map(p=>Math.hypot(...p)))/swing,apart=mean(here.map((p,i)=>Math.hypot(...p.map((x,d)=>x-page[i][d]))))
  return {swing,share,apart,good:share>=3/4&&share<=4/3&&apart<=max(10,swing/3)}
}
for(const [name,movement] of Object.entries(movements))test(`Hair moves as the page's does: ${name}`,()=>{
  const {swing,share,apart,good}=judged(movement),said=`the page's tips swing ${swing.toFixed(1)} mm, ours ${share.toFixed(2)} of it, ${apart.toFixed(1)} mm apart`
  console.log(`${name}: ${said}`)
  assert.ok(good,said)
})
test('Control: without the drag of the air the walk is seen to differ',()=>assert.ok(!judged(movements.walk,{air:0}).good))
