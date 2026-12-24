// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Augmented Vertex Block Descent (Giles, Diaz and Yuksel, 2025): the one
// solver of the editor. It knows vertices with mass and nothing physical;
// everything physical is a term. Units are metres, seconds, kg and newtons.
//
// Names and arithmetic follow guests/avbd/slang/AvbdSlang/Solve.lean, the
// same method for rigid cubes, so that one Lean source can emit both later.
//
// A term is a plain object:
//   arity       vertices of one element
//   vertices    Int32Array, arity per element
//   begin(body)      at the step start, before any vertex moves
//   primal(vertex, list, from, to, system, body)
//                    add the gradient and Hessian of the listed elements for
//                    this vertex. An entry of `list` is element*arity + slot.
//   dual(body)       optional: update multipliers after each sweep
//   reset()          optional: forget the warm start
//   state            optional: Float64Arrays that carry over to the next step
// `system` is the lower triangle of the 3x3 block, l00 l10 l11 l20 l21 l22,
// then rhs_linear x y z, the gradient. A Hessian added must be positive
// semidefinite. Nothing may allocate in begin, primal or dual.

export const penalty_max=1e6

// One row of a constraint: unit direction n, its stiffness and its force.
export function stamp(system,x,y,z,stiffness,force){
  system[0]+=stiffness*x*x
  system[1]+=stiffness*y*x;system[2]+=stiffness*y*y
  system[3]+=stiffness*z*x;system[4]+=stiffness*z*y;system[5]+=stiffness*z*z
  system[6]+=force*x;system[7]+=force*y;system[8]+=force*z
}

// Mass over dt^2 that a row between two vertices works against. Penalties
// start at this and are capped at penalty_max times it, so a term behaves
// the same for a hair and for a kilogram.
export function inertia_of(body,a,b=a){
  const x=body.pinned[a]?0:1/body.mass[a],y=a===b||body.pinned[b]?0:1/body.mass[b]
  return x+y>0?1/((x+y)*body.dt*body.dt):0
}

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
    colours=Math.max(colours,c+1)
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
// alpha  share of a hard constraint's step-start error that is kept.
// gamma  decay of penalties and multipliers from one step to the next.
// quantum  a sweep that moves no vertex this far, in metres, is the last.
export function make_solver({position,mass,pinned=[],terms=[],iterations=10,alpha=.9,gamma=.999,quantum=1e-7}){
  const count=mass.length,flat=()=>new Float64Array(3*count)
  const body={
    count,alpha,gamma,dt:0,
    position:Float64Array.from(position),start:Float64Array.from(position),target:Float64Array.from(position),
    inertial:flat(),velocity:flat(),previous_velocity:flat(),
    acceleration:flat(),       // gravity and other loads per mass
    frame_velocity:flat(),     // what drag slows a vertex towards
    drag:0,                    // per second
    mass:Float64Array.from(mass),pinned:Uint8Array.from({length:count},(_,i)=>pinned[i]?1:0)
  }
  const incidence=terms.map(term=>csr(count,term)),hard=terms.filter(term=>term.dual)
  const {colour,colours}=colour_vertices(count,body.pinned,incidence)
  // Sweep order: colour by colour, index order inside a colour.
  const order=new Int32Array(body.pinned.reduce((n,p)=>n-p,count)),colour_offsets=new Int32Array(colours+1)
  for(let c=0,n=0;c<colours;c++){
    for(let i=0;i<count;i++)if(colour[i]===c)order[n++]=i
    colour_offsets[c+1]=n
  }
  const system=new Float64Array(9)

  function begin_step(){
    const {dt,position,start,target,inertial,velocity,previous_velocity,acceleration,frame_velocity,pinned}=body
    start.set(position)
    for(const term of terms)term.begin?.(body)
    const keep=Math.exp(-body.drag*dt)
    for(let i=0,o=0;i<count;i++,o+=3){
      if(pinned[i]){
        for(let k=o;k<o+3;k++){
          position[k]=target[k]
          previous_velocity[k]=velocity[k]
          velocity[k]=(target[k]-start[k])/dt
        }
        continue
      }
      // Adaptive warm start: begin with the share of the load that the last
      // step let act, so a supported vertex doesn't start by falling.
      let along=0,load=0
      for(let k=o;k<o+3;k++){
        along+=(velocity[k]-previous_velocity[k])/dt*acceleration[k]
        load+=acceleration[k]*acceleration[k]
      }
      const weight=load>0?Math.max(0,Math.min(1,along/load)):0
      for(let k=o;k<o+3;k++){
        previous_velocity[k]=velocity[k]
        const v=velocity[k]*keep+frame_velocity[k]*(1-keep)
        inertial[k]=start[k]+v*dt+acceleration[k]*dt*dt
        position[k]=start[k]+v*dt+weight*acceleration[k]*dt*dt
      }
    }
  }

  // Newton's step on one vertex with every other held (Eqs. 4-6): LDL^T.
  function primal(i){
    const o=3*i,{position,inertial}=body
    const mass_over_dt2=body.mass[i]/(body.dt*body.dt)
    system[0]=system[2]=system[5]=mass_over_dt2
    system[1]=system[3]=system[4]=0
    for(let k=0;k<3;k++)system[6+k]=(position[o+k]-inertial[o+k])*mass_over_dt2
    for(let t=0;t<incidence.length;t++){
      const {term,offsets,list}=incidence[t]
      if(offsets[i]<offsets[i+1])term.primal(i,list,offsets[i],offsets[i+1],system,body)
    }
    const D1=system[0],L21=system[1]/D1,L31=system[3]/D1
    const D2=system[2]-L21*L21*D1,L32=(system[4]-L21*L31*D1)/D2
    const D3=system[5]-L31*L31*D1-L32*L32*D2
    const y1=-system[6],y2=-system[7]-L21*y1,y3=-system[8]-L31*y1-L32*y2
    const z=y3/D3,y=y2/D2-L32*z,x=y1/D1-L21*y-L31*z
    position[o]+=x;position[o+1]+=y;position[o+2]+=z
    return x*x+y*y+z*z>=quantum*quantum
  }

  function step(dt){
    body.dt=dt
    begin_step()
    let it=0,moved=true
    for(;it<solver.iterations&&moved;it++){
      moved=false
      for(let n=0;n<order.length;n++)if(primal(order[n]))moved=true
      for(let t=0;t<hard.length;t++)hard[t].dual(body)
    }
    const {position,start,velocity,pinned}=body
    for(let i=0;i<count;i++)if(!pinned[i])for(let k=3*i;k<3*i+3;k++)velocity[k]=(position[k]-start[k])/dt
    return it
  }

  // Stop at the present position and forget the warm start.
  function reset(){
    body.velocity.fill(0);body.previous_velocity.fill(0)
    for(const term of terms)term.reset?.()
  }
  // Everything a later step depends on, besides what the host sets.
  const state=[body.position,body.velocity,body.previous_velocity,...terms.flatMap(term=>term.state??[])]
  const solver={body,step,reset,state,iterations,colour,colours,colour_offsets,order}
  return solver
}
