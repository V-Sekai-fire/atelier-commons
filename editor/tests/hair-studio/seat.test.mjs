// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {seat} from '../../src/hair-studio/seat.js'
import {skinFollow} from '../../src/hair-studio/skin-follow.js'
import {starter,starters} from '../../src/hair-studio/starter.js'
import {scalpRadius} from '../../src/portrait/scalp.js'
import {projector} from '../../src/portrait/attachment.js'
import {smooth} from '../../src/portrait/surface.js'
import {madeHead} from './truth/head.mjs'

const template=madeHead(),wide=madeHead({jaw:.25}),scalp=scalpRadius(template)
const center=[0,1.61,.01],stations=24
const absolute=positions=>positions.map((v,i)=>v+center[i%3])
// The least height of points over the outside of a head, in millimetres, for those above a height.
function least(points,head,above=1.5){
  const skin=new Float32Array(points.length)
  projector(head,true,true,true)(points)(skin)
  let low=Infinity
  for(let i=0;i<points.length;i+=3)if(points[i+1]>above){
    const from=p=>Math.hypot(...center.map((c,d)=>p[i+d]-c))
    low=Math.min(low,1000*(from(points)-from(skin)))
  }
  return low
}
for(const name of Object.keys(starters))test('the '+name+' shape lies over a wider jaw than it was modelled on',()=>{
  const on=head=>absolute(starter(name,scalp,seat(template,head,starters[name].facial)).positions)
  const worn=on(wide),left=on(template)
  // Under the ears hair hangs free, and only strands are kept out of the neck.
  const above=starters[name].facial?1.5:1.6
  assert(least(worn,wide,above)>-6,'inside the skin by '+least(worn,wide,above)+' mm')
  if(starters[name].facial){
    assert(least(worn,wide)>1)
    // The same sheet left where the template has its jaw is inside this one.
    assert(least(left,wide)<-1,'the control must fail: '+least(left,wide))
  }
})

// Does a line from the center of the head through the mouth meet the sheet?
function overMouth({positions:p,indices},angle,up){
  const ray=[Math.cos(up)*Math.sin(angle),Math.sin(up),Math.cos(up)*Math.cos(angle)]
  const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  for(let i=0;i<indices.length;i+=3){
    const [a,b,c]=[0,1,2].map(k=>p.subarray(3*indices[i+k],3*indices[i+k]+3))
    const s=[dot(ray,cross(a,b)),dot(ray,cross(b,c)),dot(ray,cross(c,a))]
    if((s.every(v=>v>=0)||s.every(v=>v<=0))&&dot(ray,a)>0)return true
  }
  return false
}
test('the beard leaves the lips free and joins the sideburns',()=>{
  const beard=starter('beard',scalp,seat(template,template,true))
  for(const [angle,up] of [[0,-.51],[0,-.57],[0,-.62],[.13,-.535],[.13,-.62],[-.24,-.6],[.24,-.6]])
    assert(!overMouth(beard,angle,up),'hair over the lips at '+angle+', '+up)
  for(const [angle,up] of [[0,-.44],[0,-.75],[0,-.9],[.5,-.8],[-.9,-.7],[1.15,-.3],[-1.2,-.05]])
    assert(overMouth(beard,angle,up),'no beard at '+angle+', '+up)
  // A sheet that closes the hole must be found.
  const rim=[0,110/2]
  const closed={...beard,indices:Uint32Array.from([...beard.indices,rim[0],20,rim[1],rim[0],rim[1],90])}
  assert(overMouth(closed,0,-.57))
})

test('settled strands start on the skin and stay out of it on another head',()=>{
  const {settle}=seat(template,wide,true),paths=[]
  // Strands that start 3 mm over the jaw and dive 5 mm under the skin.
  const find=projector(wide,true,true,true),directions=[]
  for(const angle of [-.9,-.4,.1,.6,1])for(const up of [-.75,-.6,-.4])for(let j=0;j<stations;j++){
    const e=up-.004*j,r=.1
    directions.push(r*Math.cos(e)*Math.sin(angle),1.61+r*Math.sin(e),.01+r*Math.cos(e)*Math.cos(angle))
  }
  const skin=new Float32Array(directions.length)
  find(Float32Array.from(directions))(skin)
  for(let i=0;i<skin.length;i+=3){
    const p=center.map((c,d)=>skin[i+d]-c),r=Math.hypot(...p),off=i/3%stations?-.005:.003
    paths.push(...p.map((v,d)=>center[d]+v*(r+off)/r))
  }
  const curves={src:Float32Array.from(paths),fibers:Float32Array.from(paths)}
  assert(least(curves.fibers,wide)<-4)
  settle(curves)
  // What the studio draws: each root moved to the character, and the strand with it.
  const n=curves.fibers.length/3/stations,roots=new Float32Array(3*n),moved=new Float32Array(3*n),drawn=curves.fibers.slice()
  for(let i=0;i<n;i++)roots.set(drawn.subarray(72*i,72*i+3),3*i)
  projector(template,true,true,true)(roots)(moved,wide)
  for(let i=0;i<n;i++)for(let j=0;j<stations;j++)for(let d=0;d<3;d++)
    drawn[72*i+3*j+d]+=(moved[3*i+d]-roots[3*i+d])*(1-smooth(0,.29,j/23))
  assert(least(drawn,wide)>-.05,'inside the skin by '+least(drawn,wide)+' mm')
  assert.deepEqual(curves.src,curves.fibers)
})

test('a strand of a beard goes with the jaw and not with the skull',()=>{
  const open=madeHead({open:.35}),guides=[],roots=[],ids=[]
  for(const angle of [-.8,-.3,0,.3,.8])for(const up of [-.95,-.8,-.65]){
    const p=center.map((c,d)=>c+.1*[Math.cos(up)*Math.sin(angle),Math.sin(up),Math.cos(up)*Math.cos(angle)][d])
    ids.push(ids.length)
    roots.push(...p)
    for(let j=0;j<stations;j++)guides.push(...p)
  }
  const data=skinFollow(template,Float32Array.from(roots),Float32Array.from(guides),Uint16Array.from(ids),template)(open)
  const at=new Float32Array(roots.length),shut=new Float32Array(roots.length),bind=projector(template,true,true,true)(Float32Array.from(roots))
  bind(shut,template);bind(at,open)
  const far=pick=>{
    let most=0
    for(let i=0;i<at.length;i+=3)most=Math.max(most,1000*Math.hypot(...[0,1,2].map(d=>pick(i+d)-at[i+d])))
    return most
  }
  assert(far(i=>data[12*Math.floor(i/3)+4+i%3])<.01)
  // Hair that keeps to the skull is left behind.
  assert(far(i=>shut[i])>10,'the control must fail: '+far(i=>shut[i]))
  // The chin has turned as far as the jaw, about the line through the ears.
  const chin=3*(3*2),q=[...data.subarray(12*6+8,12*6+12)]
  assert(chin>0&&Math.abs(2*Math.acos(Math.min(1,Math.abs(q[3])))-.35)<.06,'turned by '+2*Math.acos(Math.abs(q[3])))
})

test('facial hair is rooted on the cheek and not on the wall of the mouth',()=>{
  const p=Float32Array.from([.04,1.61-.055,.01+.075]),out=new Float32Array(3)
  const distance=()=>Math.hypot(...center.map((c,d)=>out[d]-c))
  projector(template,true,true,true)(p)(out)
  const cheek=distance()
  projector(template,true,true)(p)(out)
  assert(cheek-distance()>.01)
})
