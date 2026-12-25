// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Made-up torso patches with the sizes and settings that breast-physics.js
// and glutes.js give the soft-tissue solver, and motions to shake them with.
// No character file is needed.
import {Quaternion,Vector3} from 'three'
import {makeCage} from '../../src/epic/soft-body.js'

export const fps=60
export const settings={
  usual:{firmness:50,damping:35,support:10},
  softest:{firmness:0,damping:0,support:0},
  firmest:{firmness:100,damping:100,support:100}
}
const clamp=(x,a,b)=>Math.min(b,Math.max(a,x))

// A dome of visible vertices over each cage, fading to the attached border.
function patch(positions,rings,apex,normal,tangent,width,height,depth){
  const points=[],around=2*rings
  for(let r=0;r<=rings;r++)for(let j=0;j<(r?around:1);j++){
    const a=2*Math.PI*j/around,u=r/rings*Math.cos(a),h=r/rings*Math.sin(a)
    const p=apex.clone().addScaledVector(tangent,width*u).addScaledVector(normal,-depth*.8*(u*u+h*h))
    p.y+=height*h
    points.push({i:positions.length,edge:(1-(r/rings)**2)**2,u,h})
    positions.push(p.x,p.y,p.z)
  }
  return points
}

export function chest({firmness,damping,support},positions=[],rings=5){
  const cages=[1,-1].map(sign=>{
    const normal=new Vector3(.39*sign,0,.921).normalize(),tangent=new Vector3(normal.z*sign,0,-.39).normalize()
    const apex=new Vector3(.082*sign,1.22,.13),width=.066,height=.075,depth=.082
    return makeCage({apex,normal,tangent,width,height,depth,sign,points:patch(positions,rings,apex,normal,tangent,width,height,depth),positions,
      mu:550*6**((firmness-50)/50),damping:2.5*2.8**(damping/100),support:support*.01})
  })
  return {cages,positions,joint:new Vector3(0,1.18,0)}
}
export function hips({firmness,damping,support},positions=[],rings=5){
  const cages=[1,-1].map(sign=>{
    const normal=new Vector3(.22*sign,0,-.975).normalize(),tangent=new Vector3(-normal.z*sign,0,.22).normalize()
    const apex=new Vector3(.08*sign,.92,-.11),width=.078,height=.095,depth=.066
    return makeCage({apex,normal,tangent,width,height,depth,sign,points:patch(positions,rings,apex,normal,tangent,width,height,depth),positions,
      lowerSupport:1550,
      mu:1550*5**((firmness-50)/50),damping:8+.38*damping,support:support*.01})
  })
  return {cages,positions,joint:new Vector3(0,.98,0)}
}

// How long a swing of this size takes to fade below a limit: under a drag of c
// a second it shrinks as exp(-c t / 2).
export const fades=(size,limit,drag)=>2*Math.log(size/limit)/drag

// Each motion gives the joint's offset in metres and its turn at a time in
// seconds. All of them stop, so that the settling is seen too.
const ease=(t,end)=>Math.min(1,t*3)*clamp((end-t)*3,0,1)
const turn=(x,y,z)=>{
  const angle=Math.hypot(x,y,z)
  return angle?new Quaternion().setFromAxisAngle(new Vector3(x,y,z).divideScalar(angle),angle):new Quaternion()
}
export const motions={
  // A knock of 12 mm in two frames, after standing still.
  step:{seconds:1.1,at:t=>[new Vector3(0,clamp(30*(t-.1),0,1)*.012,0),new Quaternion()]},
  // One stride a second, with the usual rise, sway and twist of the trunk.
  walk:{seconds:2.6,at(t){
    const a=ease(t,2),w=2*Math.PI*t
    return [new Vector3(.02*Math.sin(w)*a,.022*Math.sin(2*w)*a,0),turn(.03*Math.sin(2*w)*a,.12*Math.sin(w)*a,0)]
  }},
  // The largest bounce of the test on the Idle clip.
  bounce:{seconds:2.2,at:t=>[new Vector3(0,.068*Math.sin(4*Math.PI*t)*ease(t,1.5),0),new Quaternion()]},
  // Harder than any clip: 24 cm jumps with a half-radian twist.
  violent:{seconds:2.2,at(t){
    const a=ease(t,1.5),w=2*Math.PI*t
    return [new Vector3(.05*Math.sin(3*w)*a,.12*Math.sin(2.5*w)*a,.04*Math.sin(2*w)*a),turn(0,.5*Math.sin(2*w)*a,.2*Math.sin(3*w)*a)]
  }}
}

// The scenes with a recorded answer. The number of steps and sweeps was chosen
// with these eight in view.
export const scenes=[
  {name:'chest-step',make:chest,config:'usual',motion:'step'},
  {name:'hips-walk',make:hips,config:'usual',motion:'walk'},
  {name:'chest-walk',make:chest,config:'usual',motion:'walk'},
  {name:'chest-bounce',make:chest,config:'usual',motion:'bounce'},
  {name:'hips-bounce',make:hips,config:'usual',motion:'bounce'},
  {name:'chest-softest-bounce',make:chest,config:'softest',motion:'bounce'},
  {name:'chest-firmest-walk',make:chest,config:'firmest',motion:'walk'},
  {name:'chest-violent',make:chest,config:'usual',motion:'violent'}
]
// Named after that choice and before anything was measured on them, to judge it.
export const later=[
  {name:'hips-softest-walk',make:hips,config:'softest',motion:'walk'},
  {name:'hips-violent',make:hips,config:'usual',motion:'violent'}
]

// What a person can see, written down before any solver was measured.
// The editor's camera opens 20 degrees and comes as near as 0.11 m
// (studio/stage.js); its view is about 1000 pixels high.
const pixel=distance=>2000*distance*Math.tan(10*Math.PI/180)/1000
export const threshold={
  closest_mm:pixel(.11),              // 0.039 mm: a pixel at the closest zoom
  torso_mm:pixel(1.13/(2*Math.tan(10*Math.PI/180))),  // 1.13 mm: torso view
  speed:.05,                          // of the scene's largest speed
  frames:2,                           // phase and settling, at 60 Hz
  // 1% of a volume is 0.3% of a length, a quarter of a millimetre on a chest.
  volume:.01
}

// Play one motion through a build of soft-body.js; gives every visible
// vertex of every frame relative to the rigid torso.
export function play(build,make,config,motion,{rate=fps,before}={}){
  const {cages,positions,joint}=make(settings[config])
  const body={jointNames:['joint']},rest={rotations:[0,0,0,1],joints:joint.toArray()}
  const player=build.cageMotion(body,rest,cages,'joint')
  const frames=[],stats=[],{seconds,at}=motions[motion]
  const p=new Vector3(),count=Math.round(seconds*rate)
  let time=0
  for(let f=0;f<=count;f++){
    const [offset,q]=at(f/rate),rigid=[]
    for(let i=0;i<positions.length;i+=3){
      p.fromArray(positions,i).sub(joint).applyQuaternion(q).add(joint).add(offset)
      rigid.push(p.x,p.y,p.z)
    }
    before?.(player,f)
    const frame={positions:rigid.slice(),joints:joint.clone().add(offset).toArray(),rotations:q.toArray()}
    const start=performance.now()
    player.apply(frame,f/rate)
    time+=performance.now()-start
    frames.push(Float64Array.from(frame.positions,(v,i)=>v-rigid[i]))
    stats.push(player.stats())
  }
  return {frames,stats,milliseconds:time/count}
}
