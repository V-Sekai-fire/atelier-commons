// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The page's side of the solver. The arithmetic is in core/avbd.slang and runs
// as WebAssembly; this lays its memory out, finds the colours, and hands the
// arrays out. They ARE the core's memory, so writing to one is enough.
//
// Each solver has a memory of its own, which goes when the solver does.
//
// A term says what it is, in plain arrays:
//   kind        which struct of core/terms.slang
//   arity       vertices of one element
//   vertices    Int32Array, arity per element
//   rows_each   constraint rows of an element
//   lower,upper bounds on the force of every row, if not both ways
//   reals       its numbers by name, in the order that struct expects
//   integers    likewise, a single array
//   prepare(body)   optional: write reals before each step
// make_solver replaces `vertices`, each of `reals` and `rows` by the core's own
// arrays, as properties of the term: `support.target`, `cover.rows.force`.
import {core} from './avbd_core.js'
const {max}=Math
const module=new WebAssembly.Module(Uint8Array.from(atob(core),c=>c.charCodeAt(0)))
export const kinds={neo_hookean:0,pull:1,stretch:2,contact:3}

// The front of each buffer, as core/memory.slang and core/avbd.slang read it.
const integer_front=16,real_front=32,term_size=11
const flats=['position','start','target','inertial','velocity','previous_velocity','acceleration','frame_velocity','from','older','older_velocity']
const scalars=['mass','pinned','mass_over_dt2','reach','past','steady','travel']
const row_reals=['error','force','penalty','lambda','lower','upper','kept','gain','maximum','hard']
const row_integers=['idle','started']
const settings={dt:0,implicit_dt:1,alpha:2,gamma:3,memory:4,quantum:5,drag:6,top_speed:7}

// Vertices that share an element never share a colour. First fit in index
// order gives the same colours for the same terms.
function colour_vertices(count,pinned,incidence){
  const colour=new Int32Array(count).fill(-1),used=new Int32Array(count+1).fill(-1)
  let colours=0
  for(let i=0;i<count;i++){
    if(pinned[i])continue
    for(const {term,offsets,list} of incidence)for(let k=offsets[i];k<offsets[i+1];k++){
      const first=list[k]-list[k]%term.arity
      for(let j=first;j<first+term.arity;j++){
        const other=colour[term.vertices[j]]
        if(other>=0)used[other]=i
      }
    }
    let c=0
    while(used[c]===i)c++
    colour[i]=c
    colours=max(colours,c+1)
  }
  return {colour,colours}
}
// The vertex-to-element lists, by counting sort in element order.
function csr(count,term){
  const {vertices}=term,offsets=new Int32Array(count+1),list=new Int32Array(vertices.length)
  for(const i of vertices)offsets[i+1]++
  for(let i=0;i<count;i++)offsets[i+1]+=offsets[i]
  const cursor=offsets.slice()
  for(let k=0;k<vertices.length;k++)list[cursor[vertices[k]]++]=k
  return {term,offsets,list}
}

// position  flat xyz, copied. pinned  truthy where the host drives the
// vertex: write its next place to body.target before a step.
// alpha  share of a hard row's step-start error that is kept.
// gamma  decay of penalties and multipliers from one step to the next.
// memory  how much of the step before a step uses. 1/3 makes the step second
//   order (BDF2), which keeps a swing that backward Euler would damp away; it
//   needs sweeps enough to solve the step, or it gains energy. 0 is backward
//   Euler, for a sheet too stiff to be solved in a few sweeps.
// quantum  a sweep that moves no vertex this far, in metres, is the last.
// frame  for a thing that hangs on bones (core/frame.slang): run_frame() then
//   solves a whole frame from where the bones are. {bones, the 3x4 numbers of
//   each; bone_of, a bone a vertex; share, of the push, a vertex; shapes, [bone,
//   ax ay az ra bx by bz rb] each; outputs, [vertex, vertex, share of the second]
//   each; pull and contact, which of the terms follow the bones; rate, steps a
//   second; longest; jump}
export function make_solver({position,mass,pinned=[],terms=[],iterations=10,alpha=.9,gamma=.999,memory=1/3,quantum=1e-7,frame}){
  if(terms.length>16)throw Error('Too many terms')
  const count=mass.length,held=Uint8Array.from({length:count},(_,i)=>pinned[i]?1:0)
  const incidence=terms.map(term=>csr(count,term))
  const {colour,colours}=colour_vertices(count,held,incidence)
  // Sweep order: colour by colour, index order inside a colour.
  const every=[...held.keys()],driven=every.filter(i=>held[i]),order=[],colour_offsets=new Int32Array(colours+1)
  for(let c=0;c<colours;c++){
    for(const i of every)if(colour[i]===c)order.push(i)
    colour_offsets[c+1]=order.length
  }

  // Where everything goes, then the memory, then the contents.
  let reals=real_front,integers=integer_front
  const real_writes=[],integer_writes=[],ignore=()=>{}
  const put_reals=(data,done=ignore)=>{const at=reals;real_writes.push({at,data,done});reals+=data.length;return at}
  const put_integers=(data,done=ignore)=>{const at=integers;integer_writes.push({at,data,done});integers+=data.length;return at}
  const body={count},first={position,start:position,target:position,mass,pinned:held}
  const flats_at=reals
  for(const name of flats)put_reals(first[name]??new Float64Array(3*count),a=>{body[name]=a})
  const scalars_at=reals
  for(const name of scalars)put_reals(first[name]??new Float64Array(count),a=>{body[name]=a})
  let sweep_order
  const order_at=put_integers(order,a=>{sweep_order=a}),driven_at=put_integers(driven)
  const table=terms.flatMap((term,t)=>{
    const {offsets,list}=incidence[t],elements=term.vertices.length/term.arity,rows=elements*term.rows_each
    const vertices=put_integers(term.vertices,a=>{term.vertices=a})
    const offsets_at=put_integers(offsets),list_at=put_integers(list),reals_at=reals
    for(const name in term.reals)put_reals(term.reals[name],a=>{term[name]=a})
    const integers_at=put_integers(term.integers??[])
    const rows_at=reals
    const bounds={lower:term.lower??new Float64Array(rows).fill(-Infinity),upper:term.upper??new Float64Array(rows).fill(Infinity)}
    term.rows={count:rows}
    for(const name of row_reals)put_reals(bounds[name]??new Float64Array(rows),a=>{term.rows[name]=a})
    const row_integers_at=integers
    for(const name of row_integers)put_integers(new Int32Array(rows),a=>{term.rows[name]=a})
    return [kinds[term.kind],elements,term.arity,vertices,offsets_at,list_at,reals_at,integers_at,rows_at,row_integers_at,rows]
  })
  const table_at=put_integers(table)
  let frame_at=0
  if(frame){
    const {bones,bone_of,share,shapes,outputs}=frame,n=bones.length/12,rest=new Float64Array(4*count)
    for(let i=0;i<count;i++){
      const m=bones.slice(12*bone_of[i],12*bone_of[i]+12),[x,y,z]=[3,7,11].map((k,d)=>position[3*i+d]-m[k])
      for(let d=0;d<3;d++)rest[4*i+d]=m[d]*x+m[4+d]*y+m[8+d]*z
      rest[4*i+3]=share[i]
    }
    const bones_at=put_reals(Float64Array.from({length:48*n},(_,k)=>bones[k%(12*n)]),a=>{body.bones=a.subarray(12*n,24*n)})
    put_reals(Array.from({length:3*n},(_,k)=>bones[12*Math.floor(k/3)+4+k%3]))
    const rest_at=put_reals(rest),bone_of_at=put_integers(bone_of)
    const shape_bones_at=put_integers(shapes.map(s=>s[0])),shapes_at=put_reals(shapes.flatMap(s=>s.slice(1)))
    const outputs_at=put_integers(outputs.flatMap(o=>o.slice(0,2)))
    const told_at=put_reals(new Float64Array(count))
    put_reals(outputs.map(o=>o[2]))
    put_reals(new Float64Array(3*outputs.length),a=>{body.moved=a})
    const settings_at=put_reals([0,frame.rate,frame.longest,frame.jump,0,-(frame.gravity??9.81),0,0,0,0,frame.air??0,frame.air_most??0],a=>{body.frame=a})
    frame_at=put_integers([n,bones_at,bone_of_at,rest_at,shapes.length,shape_bones_at,shapes_at,outputs.length,outputs_at,told_at,
      settings_at,frame.pull??-1,frame.contact??-1,1,0])
  }

  const heap=new WebAssembly.Memory({initial:2,maximum:32768})
  const {exports}=new WebAssembly.Instance(module,{env:{memory:heap}})
  const base=(exports.__heap_base.value+15)&~15,integers_from=base+8*reals,bytes=integers_from+4*integers
  heap.grow(max(0,Math.ceil(bytes/65536)-2))
  exports._initialize()
  const D=new Float64Array(heap.buffer,base,reals),N=new Int32Array(heap.buffer,integers_from,integers)
  for(const [buffer,writes] of [[D,real_writes],[N,integer_writes]])for(const {at,data,done} of writes){
    const view=buffer.subarray(at,at+data.length)
    view.set(data);done(view)
  }
  N.set([0,count,order_at,order.length,driven_at,driven.length,iterations,table_at,terms.length,flats_at,scalars_at])
  N[14]=frame_at
  D[9]=Infinity
  const run=operation=>{N[0]=operation;exports.avbd_run(integers_from,integers,base,reals)}

  for(const name in settings)Object.defineProperty(body,name,{enumerable:true,get:()=>D[settings[name]],set(v){D[settings[name]]=v}})
  // drag  per second. top_speed  always applied: a vertex that ends a step
  // faster than this against its frame is slowed to it and forgets its past, as
  // after a blow. Without it a hard enough yank gains speed each step until it
  // overflows. Keep it at or below about two edges a step. `slowed` counts the
  // last step's.
  Object.assign(body,{alpha,gamma,memory,quantum,drag:0,top_speed:10})
  Object.defineProperties(body,{iterations:{get:()=>N[6],set(v){N[6]=v}},slowed:{get:()=>N[11]}})
  const {velocity,previous_velocity,steady,frame_velocity}=body,prepared=terms.filter(t=>t.prepare)

  // A step of dt; gives the number of sweeps.
  function step(dt){
    body.dt=dt
    for(const term of prepared)term.prepare(body)
    run(0)
    return N[12]
  }
  // A frame: body.bones is where they are at its end, body.frame its settings
  // as core/frame.slang lists them, body.moved what came of it.
  function run_frame(time){
    body.frame[0]=time
    run(2)
    return N[frame_at+14]
  }
  // The Hessian's lower triangle, l00 l10 l11 l20 l21 l22, and the gradient of
  // one vertex as things stand, for looking into a solve.
  function block(vertex){
    N[13]=vertex
    run(1)
    return D.slice(10,19)
  }
  // Stop at the present position and forget the past.
  function reset(){
    velocity.fill(0);previous_velocity.fill(0);steady.fill(0)
    for(const {rows} of terms){rows.penalty.fill(0);rows.lambda.fill(0)}
  }
  // Go on from here at the speeds in frame_velocity, as if it had always
  // moved so: what a body does that is first seen while it is moving.
  function carry(){
    velocity.set(frame_velocity);previous_velocity.set(frame_velocity);steady.fill(0)
  }
  // What every row did in the last step, for looking into a solve: its
  // error, multiplier, penalty and force, term by term.
  function readings(){
    return terms.flatMap(({rows,vertices,arity},term)=>Array.from({length:rows.count},(_,row)=>{
      const e=arity*Math.floor(row*vertices.length/(rows.count*arity))
      return {term,row,vertices:[...vertices.subarray(e,e+arity)],idle:!!rows.idle[row],error:rows.error[row],
        multiplier:rows.lambda[row],penalty:rows.penalty[row],force:rows.force[row]}
    }))
  }
  // Everything a later step depends on, besides what the host sets.
  const state=[body.position,velocity,previous_velocity,body.older,body.older_velocity,steady,D.subarray(8,9),
    ...terms.flatMap(({rows})=>[rows.penalty,rows.lambda])]
  return {body,terms,integers:N,reals:D,step,run_frame,block,reset,carry,readings,state,colour,colours,colour_offsets,order:sweep_order}
}
