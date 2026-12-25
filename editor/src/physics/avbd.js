// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Augmented Vertex Block Descent (Giles, Diaz and Yuksel, 2025): the one
// solver of the editor. It knows vertices with mass and nothing physical;
// everything physical is a term. Units are metres, seconds, kg and newtons.
//
// Names and arithmetic follow guests/avbd/slang/AvbdSlang/Solve.lean, the
// same method for rigid cubes, so that one Lean source can emit both later.
//
// There is one path and no modes. What differs between hair, flesh and
// contact is numbers: stiffness, bounds on a force, rest values, masses.
// Equal input gives equal bits in any browser: the order is fixed and only
// + - * / and sqrt are used, which every engine rounds alike.
//
// A term is a plain object:
//   arity       vertices of one element
//   vertices    Int32Array, arity per element
//   rows        its constraint rows (row.js), the same number per element
//   begin(body)      at the step start, before any vertex moves
//   primal(vertex, list, from, to, system, body)
//                    add the gradient and Hessian of the listed elements for
//                    this vertex. An entry of `list` is element*arity + slot.
//   dual(body)       after each sweep: update the rows
// `system` is the lower triangle of the 3x3 block, l00 l10 l11 l20 l21 l22,
// then rhs_linear x y z, the gradient. A Hessian added must be positive
// semidefinite. Nothing may allocate in begin, primal or dual.
const {abs,max,min,sqrt}=Math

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
export function make_solver({position,mass,pinned=[],terms=[],iterations=10,alpha=.9,gamma=.999,memory=1/3,quantum=1e-7}){
  const count=mass.length,flat=()=>new Float64Array(3*count)
  const body={
    count,alpha,gamma,memory,iterations,quantum,
    dt:0,                      // the step
    implicit_dt:0,             // the part of it that the end forces act over
    position:Float64Array.from(position),start:Float64Array.from(position),target:Float64Array.from(position),
    inertial:flat(),velocity:flat(),previous_velocity:flat(),
    acceleration:flat(),       // gravity and other loads per mass
    frame_velocity:flat(),     // what drag slows a vertex towards
    drag:0,                    // per second
    // Always applied: a vertex that ends a step faster than this against its
    // frame is slowed to it and forgets its past, as after a blow. Without it
    // a hard enough yank gains speed each step until it overflows. Keep it at
    // or below about two edges a step. `slowed` counts the last step's.
    top_speed:10,slowed:0,
    mass:Float64Array.from(mass),pinned:Uint8Array.from({length:count},(_,i)=>pinned[i]?1:0)
  }
  const {start,target,inertial,velocity,previous_velocity,acceleration,frame_velocity}=body,place=body.position
  const incidence=terms.map(term=>csr(count,term))
  const {colour,colours}=colour_vertices(count,body.pinned,incidence)
  // Sweep order: colour by colour, index order inside a colour.
  const driven=Int32Array.from([...place.keys()].filter(i=>i<count&&body.pinned[i]))
  const order=new Int32Array(count-driven.length),colour_offsets=new Int32Array(colours+1)
  for(let c=0,n=0;c<colours;c++){
    for(let i=0;i<count;i++)if(colour[i]===c)order[n++]=i
    colour_offsets[c+1]=n
  }
  const system=new Float64Array(9),mass_over_dt2=new Float64Array(count),reach=new Float64Array(count)
  // Position and velocity the step departs from, and those one step back.
  const from=flat(),older=flat(),older_velocity=flat(),last_dt=new Float64Array(1)
  // How much of the step before a vertex uses: `memory`, or 0 for a vertex
  // whose speed jumped: at the start, after a change of step, and after a blow.
  // A blow takes two steps, one to reach the surface and one to lose the
  // speed; `steady` counts the steps since.
  const past=new Float64Array(count),steady=new Float64Array(count)

  function begin_step(dt){
    body.dt=dt;body.implicit_dt=dt*(1-memory)
    // Clock times leave noise in the last digits of a step; that is no change.
    if(abs(last_dt[0]-dt)>.01*dt)steady.fill(0)
    last_dt[0]=dt
    start.set(place)
    for(let t=0;t<terms.length;t++)terms[t].begin(body)
    for(let n=0;n<driven.length;n++)for(let k=3*driven[n];k<3*driven[n]+3;k++){
      place[k]=target[k]
      velocity[k]=(target[k]-start[k])/dt
    }
    for(let n=0;n<order.length;n++){
      const i=order[n],o=3*i
      // Adaptive warm start: begin with the share of the load that the last
      // step let act, so a supported vertex doesn't start by falling.
      let along=0,load=1e-30
      for(let k=o;k<o+3;k++){
        along+=(velocity[k]-previous_velocity[k])/dt*acceleration[k]
        load+=acceleration[k]*acceleration[k]
      }
      const weight=max(0,min(1,along/load))
      // Drag acts at the step's end, so it adds to the inertia.
      past[i]=steady[i]>=2?memory:0
      steady[i]++
      const h=dt*(1-past[i]),resistance=1+body.drag*h
      reach[i]=h
      mass_over_dt2[i]=body.mass[i]*resistance/(h*h)
      for(let k=o;k<o+3;k++){
        const x=start[k],v=velocity[k]
        from[k]=x+past[i]*(x-older[k])
        const speed=v+past[i]*(v-older_velocity[k])+frame_velocity[k]*body.drag*h
        inertial[k]=from[k]+(speed*h+acceleration[k]*h*h)/resistance
        place[k]=from[k]+(speed*h+weight*acceleration[k]*h*h)/resistance
        older[k]=x;older_velocity[k]=v;previous_velocity[k]=v
      }
    }
  }

  // Newton's step on one vertex with every other held (Eqs. 4-6): LDL^T.
  function primal(i){
    const o=3*i,inertia=mass_over_dt2[i]
    system[0]=system[2]=system[5]=inertia
    system[1]=system[3]=system[4]=0
    for(let k=0;k<3;k++)system[6+k]=(place[o+k]-inertial[o+k])*inertia
    for(let t=0;t<incidence.length;t++){
      const {term,offsets,list}=incidence[t]
      term.primal(i,list,offsets[i],offsets[i+1],system,body)
    }
    const D1=system[0],L21=system[1]/D1,L31=system[3]/D1
    const D2=system[2]-L21*L21*D1,L32=(system[4]-L21*L31*D1)/D2
    const D3=system[5]-L31*L31*D1-L32*L32*D2
    const y1=-system[6],y2=-system[7]-L21*y1,y3=-system[8]-L31*y1-L32*y2
    const z=y3/D3,y=y2/D2-L32*z,x=y1/D1-L21*y-L31*z
    place[o]+=x;place[o+1]+=y;place[o+2]+=z
    return x*x+y*y+z*z
  }

  // A row that began to push in this step struck its vertices: their speed
  // jumped, so it is taken from this step alone and the past is forgotten.
  function forget_blows(){
    for(let t=0;t<terms.length;t++){
      const {rows,vertices,arity}=terms[t],each=rows.count*arity/vertices.length   // rows of an element
      for(let r=0;r<rows.count;r++)if(rows.started[r]&&rows.lambda[r]){
        const e=arity*Math.floor(r/each)
        for(let v=e;v<e+arity;v++)past[vertices[v]]=steady[vertices[v]]=0
      }
    }
  }

  function step(dt){
    begin_step(dt)
    let it=0,moved=Infinity
    for(;it<body.iterations&&moved>=body.quantum*body.quantum;it++){
      moved=0
      for(let n=0;n<order.length;n++)moved=max(moved,primal(order[n]))
      for(let t=0;t<terms.length;t++)terms[t].dual(body)
    }
    forget_blows()
    body.slowed=0
    for(let n=0;n<order.length;n++){
      const i=order[n],share=past[i]?1:0
      for(let k=3*i;k<3*i+3;k++)velocity[k]=share*(place[k]-from[k])/reach[i]+(1-share)*(place[k]-start[k])/dt
      const o=3*i,x=velocity[o]-frame_velocity[o],y=velocity[o+1]-frame_velocity[o+1],z=velocity[o+2]-frame_velocity[o+2]
      const speed=sqrt(x*x+y*y+z*z)
      if(speed>body.top_speed){
        const keep=body.top_speed/speed
        velocity[o]=frame_velocity[o]+x*keep;velocity[o+1]=frame_velocity[o+1]+y*keep;velocity[o+2]=frame_velocity[o+2]+z*keep
        steady[i]=0;body.slowed++
      }
    }
    return it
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
  const state=[place,velocity,previous_velocity,older,older_velocity,steady,last_dt,
    ...terms.flatMap(({rows})=>[rows.penalty,rows.lambda])]
  return {body,step,reset,carry,readings,state,colour,colours,colour_offsets,order}
}
