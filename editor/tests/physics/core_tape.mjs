// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Whether the compiled core gives the bits here that it gives as C++:
//   node core_tape.mjs same <program>... different <program>...
// Each program is core/replay.cpp, built its own way. It gets a tape, the
// core's memory at the start and what the host writes into it before each
// step, and answers with that memory after every step. The programs after
// `different` are planted: each must part from the page.
import {spawnSync} from 'node:child_process'
import {pathToFileURL} from 'node:url'
import {make_solver} from '../../src/physics/avbd.js'
import {neo_hookean} from '../../src/physics/neo_hookean.js'
import {contact,plane,ellipsoid} from '../../src/physics/contact.js'
import {pull} from '../../src/physics/pull.js'
import {stretch} from '../../src/physics/stretch.js'
import {ball,play} from './hang_tape.mjs'

// A soft block with every kind of term, thrown about: springs, ropes and hard
// rods, a stiffening skin, welds, a sliding floor and a ball that comes at it.
export function thrown_block(){
  const n=4,at=(x,y,z)=>x+n*(y+n*z),position=[],tetrahedra=[],ends=[]
  for(let z=0;z<n;z++)for(let y=0;y<n;y++)for(let x=0;x<n;x++)position.push(.02*x,.02*y+.0013*((x*7+z*3)%5),.02*z)
  for(let z=0;z<n-1;z++)for(let y=0;y<n-1;y++)for(let x=0;x<n-1;x++){
    const c=k=>at(x+(k&1),y+(k>>1&1),z+(k>>2&1))
    for(const [a,b] of [[1,3],[3,2],[2,6],[6,4],[4,5],[5,1]])tetrahedra.push([c(0),c(a),c(b),c(7)])
    ends.push(c(0),c(3),c(0),c(5))
  }
  const count=position.length/3,mass=new Array(count).fill(.008),far=(a,b)=>Math.sqrt([0,1,2].reduce((s,k)=>s+(position[3*a+k]-position[3*b+k])**2,0))
  const pairs=ends.length/2,rest=Array.from({length:pairs},(_,e)=>far(ends[2*e],ends[2*e+1])*(e%3?.9:1))
  const ids=[...mass.keys()],floor=plane([0,1,0],-.03),ball=ellipsoid([.03,.12,.03],[.03,.02,.04])
  const springs=pull({vertices:ids.filter(i=>i%3===0),target:ids.filter(i=>i%3===0).flatMap(i=>position.slice(3*i,3*i+3)),stiffness:ids.filter(i=>i%3===0).map(i=>i%2?Infinity:4)})
  const terms=[neo_hookean({position,tetrahedra,mu:900,bulk:9e5}),springs,
    stretch({ends,rest,stiffness:Array.from({length:pairs},(_,e)=>e%5?30:Infinity),stiffening:20,lower:0}),
    contact({vertices:ids,surface:floor,friction:.6}),contact({vertices:ids,surface:ball,friction:.2})]
  const solver=make_solver({position,mass,pinned:ids.map(i=>i<2),terms,iterations:4,gamma:.95}),{body}=solver
  body.drag=3
  for(let i=1;i<3*count;i+=3)body.acceleration[i]=-9.81
  const wave=k=>{const s=k%80/40-1;return 4*s*(1-Math.abs(s))}   // no sine: engines round it differently
  let step=0
  return {solver,steps:400,move(){
    step++
    for(let k=0;k<3;k++)body.target[3+k]=position[3+k]+.03*wave(step+20*k)
    for(let i=0;i<springs.target.length;i++)springs.target[i]+=.004*wave(step+27*(i%3))
    floor.velocity[0]=.5*wave(step);ball.center[1]=.12+.05*wave(step+9)
    ball.velocity[1]=(.05*(wave(step+10)-wave(step+9)))*480
    solver.step(1/480)
  }}
}

// The core's memory. Its integers follow its reals (../../src/physics/avbd.js).
function memory({solver}){
  const {position}=solver.body,from=position.byteOffset-8*32,integers_from=solver.order.byteOffset-4*16
  const reals=(integers_from-from)/8,table=new Int32Array(position.buffer,integers_from,16)
  return {D:new Float64Array(position.buffer,from,reals),N:new Int32Array(position.buffer,integers_from,table[7]+11*table[8])}
}
const bytes=a=>Buffer.from(a.buffer,a.byteOffset,a.byteLength)
const equal=(a,b)=>bytes(a).equals(bytes(b))

export function tape(scene){
  const {D,N}=memory(scene),written=[Float64Array.of(D.length,N.length+N.length%2,scene.steps),D.slice(),Int32Array.from({length:N.length+N.length%2},(_,i)=>N[i]??0)],states=[]
  const before=D.slice(),before_N=N.slice()
  // What the host wrote is complete once the last term has prepared itself.
  const last=scene.solver.terms.findLast(t=>t.prepare),own=last.prepare
  last.prepare=body=>{
    own(body)
    if(!equal(N,before_N))throw Error('The host changed an integer')
    const at=[],value=[]
    for(let i=0;i<D.length;i++)if(!Object.is(D[i],before[i])){at.push(i);value.push(D[i])}
    written.push(Float64Array.of(at.length),Float64Array.from(at),Float64Array.from(value))
  }
  for(let s=0;s<scene.steps;s++){
    scene.move()
    before.set(D);before_N.set(N)
    states.push(D.slice())
  }
  return {input:Buffer.concat(written.map(bytes)),output:Buffer.concat(states.map(bytes)),width:D.length}
}

// The same of hair on moving bones, whose frames the core divides into steps
// itself: the first solver of the straight hair of hang_tape.mjs.
function hair_tape(){
  const written=[],states=[]
  let before,before_N,frames=0,width=0
  play(ball(),(solver,N,D)=>{
    if(solver)return
    if(!before){
      before=D.slice();before_N=N.slice();width=D.length
      const integers=new Int32Array(N.length+N.length%2);integers.set(N)
      written.push(D.slice(),integers)
    }
    if(!equal(N,before_N))throw Error('The host changed an integer')
    const at=[],value=[]
    for(let i=0;i<D.length;i++)if(!Object.is(D[i],before[i])){at.push(i);value.push(D[i])}
    written.push(Float64Array.of(at.length),Float64Array.from(at),Float64Array.from(value))
    frames++
  },(solver,N,D)=>{if(!solver){before.set(D);before_N.set(N);states.push(D.slice())}})
  return {input:Buffer.concat([Float64Array.of(width,written[1].length,frames),...written].map(bytes)),output:Buffer.concat(states.map(bytes)),width}
}

// Where two runs first part, or -1.
export function parting(a,b,width){
  const u=new Float64Array(a.buffer.slice(a.byteOffset,a.byteOffset+a.length)),v=new Float64Array(b.buffer.slice(b.byteOffset,b.byteOffset+b.length))
  if(u.length!==v.length)return 0
  for(let i=0;i<u.length;i++)if(!Object.is(u[i],v[i]))return Math.floor(i/width)
  return -1
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const tapes={block:tape(thrown_block()),hair:hair_tape()}
  let planted=false,programs=0,failed=false
  for(const program of process.argv.slice(2)){
    if(program==='same'||program==='different'){planted=program==='different';continue}
    for(const [name,{input,output,width}] of Object.entries(tapes)){
      const run=spawnSync(program,{input,maxBuffer:2**30})
      if(run.status!==0)throw Error(program+': '+(run.error??run.stderr))
      const step=parting(output,run.stdout,width),good=(step>=0)===planted
      console.log(`${good?'PASS':'FAIL'} ${name}: ${program.split('/').at(-1)} ${step<0?'gives the bits of the page':'parts from the page in step '+step}${planted?' (planted)':''}`)
      failed||=!good
    }
    programs++
  }
  if(failed||programs<2)process.exit(1)
}
