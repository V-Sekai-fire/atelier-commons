// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A trial, for the test bench only: src/physics/avbd.js with one change. It
// moves a run of vertices together where that file moves one. A run is a
// property of the data, and a run of one vertex takes the same path and gives
// the same bits. The rest is that file as it stands, so compare the two.
//
// A term with elements inside a run also has
//   couple(list, from, to, band, stride, body)
// which adds the Hessian block between two vertices of one element. `list`
// has three numbers a block: element*arity + slot of the later vertex, slot
// of the earlier one, and where the block starts in `band`.
import {row_force} from '../../../src/physics/row.js'
const {abs,max,min}=Math

// Runs that share an element never share a colour. First fit in order
// gives the same colours for the same terms.
function colour_runs(runs,run_of,incidence){
  const colour=new Int32Array(runs.length).fill(-1),used=new Int32Array(runs.length+1).fill(-1)
  let colours=0
  for(let r=0;r<runs.length;r++){
    for(const i of runs[r])for(const {term,offsets,list} of incidence)for(let k=offsets[i];k<offsets[i+1];k++){
      const first=list[k]-list[k]%term.arity
      for(let j=first;j<first+term.arity;j++){
        const run=run_of[term.vertices[j]]
        if(run>=0&&run!==r&&colour[run]>=0)used[colour[run]]=r
      }
    }
    let c=0
    while(used[c]===r)c++
    colour[r]=c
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
// quantum  a sweep that moves no vertex this far, in metres, is the last.
export function make_solver({position,mass,pinned=[],terms=[],iterations=10,runs,alpha=.9,gamma=.999,quantum=1e-7}){
  const count=mass.length,flat=()=>new Float64Array(3*count)
  const body={
    count,alpha,gamma,iterations,quantum,
    dt:0,                      // the step
    implicit_dt:0,             // the part of it that the end forces act over
    position:Float64Array.from(position),start:Float64Array.from(position),target:Float64Array.from(position),
    inertial:flat(),velocity:flat(),previous_velocity:flat(),
    acceleration:flat(),       // gravity and other loads per mass
    frame_velocity:flat(),     // what drag slows a vertex towards
    drag:0,                    // per second
    mass:Float64Array.from(mass),pinned:Uint8Array.from({length:count},(_,i)=>pinned[i]?1:0)
  }
  const {start,target,inertial,velocity,previous_velocity,acceleration,frame_velocity}=body,place=body.position
  const incidence=terms.map(term=>csr(count,term))
  const driven=Int32Array.from([...place.keys()].filter(i=>i<count&&body.pinned[i]))
  // runs  lists of free vertices that move together, in order. Without one
  // a vertex is a run of its own.
  const given=(runs??[]).map(run=>Int32Array.from(run)),run_of=new Int32Array(count).fill(-1)
  given.forEach((run,r)=>run.forEach(i=>run_of[i]=r))
  const lists=[...given,...Array.from({length:count},(_,i)=>i).filter(i=>!body.pinned[i]&&run_of[i]<0).map(i=>Int32Array.of(i))]
    .sort((a,b)=>a[0]-b[0])
  const place_in=new Int32Array(count)
  lists.forEach((run,r)=>run.forEach((i,n)=>{run_of[i]=r;place_in[i]=n}))
  const {colour,colours}=colour_runs(lists,run_of,incidence)
  // Sweep order: colour by colour, order of the first vertex inside a colour.
  const sorted=[]
  for(let c=0;c<colours;c++)lists.forEach((run,r)=>{if(colour[r]===c)sorted.push(run)})
  const order=Int32Array.from(sorted.flatMap(run=>[...run])),first=new Int32Array(sorted.length+1)
  sorted.forEach((run,r)=>first[r+1]=first[r]+run.length)
  // Blocks between the vertices of a run, and how far apart they reach.
  const reach_of=new Int32Array(sorted.length)
  const pairs=incidence.map(({term,offsets,list})=>{
    const found=sorted.map((run,r)=>{
      const blocks=[]
      for(const i of run)for(let k=offsets[i];k<offsets[i+1];k++){
        const start=list[k]-list[k]%term.arity
        for(let slot=0;slot<term.arity;slot++){
          const j=term.vertices[start+slot],apart=place_in[i]-place_in[j]
          if(run_of[j]===run_of[i]&&apart>0){blocks.push([list[k],slot,place_in[i],apart]);reach_of[r]=max(reach_of[r],apart)}
        }
      }
      return blocks
    })
    return {term,found}
  })
  // Each row of the band holds its entries up to the diagonal, the last one.
  const stride_of=reach_of.map(reach=>3*reach+2)
  const couples=pairs.map(({term,found})=>{
    const at=new Int32Array(sorted.length+1)
    found.forEach((blocks,r)=>at[r+1]=at[r]+3*blocks.length)
    return {term,at,blocks:Int32Array.from(found.flatMap((blocks,r)=>blocks.flatMap(([entry,slot,n,apart])=>
      [entry,slot,3*n*(stride_of[r]+1)+stride_of[r]-3*apart])))}
  }).filter(({blocks})=>blocks.length)
  const longest=max(1,...sorted.map(run=>run.length)),widest=max(2,...stride_of)
  const band=new Float64Array(3*longest*(widest+1)),answer=new Float64Array(3*longest)
  const system=new Float64Array(9),mass_over_dt2=new Float64Array(count),reach=new Float64Array(count)
  // Position and velocity the step departs from, and those one step back.
  const from=flat(),older=flat(),older_velocity=flat(),last_dt=new Float64Array(1)
  // How much of the step before a vertex uses: 1/3 makes the step second
  // order (BDF2), which keeps a swing that backward Euler would damp away.
  // 0 is backward Euler, for a vertex whose speed jumped: at the start, after
  // a change of step, and after a blow. A blow takes two steps, one to reach
  // the surface and one to lose the speed; `steady` counts the steps since.
  const past=new Float64Array(count),steady=new Float64Array(count)

  function begin_step(dt){
    body.dt=dt;body.implicit_dt=dt*2/3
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
      past[i]=steady[i]>=2?1/3:0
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

  // Newton's step on one run with every other held (Eqs. 4-6): LDL^T of the
  // band. For one vertex these are the operations of the 3x3 case, in order.
  function primal(r){
    const from=first[r],size=3*(first[r+1]-from),w=stride_of[r]
    band.fill(0,0,size*(w+1))
    for(let n=0;n<size;n+=3){
      const i=order[from+n/3],o=3*i,inertia=mass_over_dt2[i],d=n*(w+1)+w
      system[0]=system[2]=system[5]=inertia
      system[1]=system[3]=system[4]=0
      for(let k=0;k<3;k++)system[6+k]=(place[o+k]-inertial[o+k])*inertia
      for(let t=0;t<incidence.length;t++){
        const {term,offsets,list}=incidence[t]
        term.primal(i,list,offsets[i],offsets[i+1],system,body)
      }
      band[d]=system[0]
      band[d+w]=system[1];band[d+w+1]=system[2]
      band[d+2*w]=system[3];band[d+2*w+1]=system[4];band[d+2*w+2]=system[5]
      for(let k=0;k<3;k++)answer[n+k]=-system[6+k]
    }
    for(let t=0;t<couples.length;t++)couples[t].term.couple(couples[t].blocks,couples[t].at[r],couples[t].at[r+1],band,w,body)
    // Row i of the band starts at column i-w, so entry (i,j) is at i*w+w+j.
    for(let i=0;i<size;i++){
      const row=i*w+w,start=max(0,i-w)
      // The products stand in the order of the 3x3 case, which rounds alike.
      for(let j=start;j<i;j++){
        const other=j*w+w
        let v=band[row+j]
        for(let k=start;k<j;k++)v-=band[other+k]*band[row+k]*band[k*w+w+k]
        band[row+j]=v/band[other+j]
      }
      let v=band[row+i],y=answer[i]
      for(let k=start;k<i;k++){
        const l=band[row+k]
        v-=l*l*band[k*w+w+k]
        y-=l*answer[k]
      }
      band[row+i]=v;answer[i]=y
    }
    let moved=0
    for(let i=size-1;i>=0;i--){
      let x=answer[i]/band[i*w+w+i]
      const end=min(size-1,i+w)
      for(let k=i+1;k<=end;k++)x-=band[k*w+w+i]*answer[k]
      answer[i]=x
    }
    for(let n=0;n<size;n+=3){
      const o=3*order[from+n/3],x=answer[n],y=answer[n+1],z=answer[n+2]
      place[o]+=x;place[o+1]+=y;place[o+2]+=z
      moved=max(moved,x*x+y*y+z*z)
    }
    return moved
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
      for(let r=0;r<sorted.length;r++)moved=max(moved,primal(r))
      for(let t=0;t<terms.length;t++)terms[t].dual(body)
    }
    forget_blows()
    for(let n=0;n<order.length;n++){
      const i=order[n],share=past[i]*3
      for(let k=3*i;k<3*i+3;k++)velocity[k]=share*(place[k]-from[k])/reach[i]+(1-share)*(place[k]-start[k])/dt
    }
    return it
  }

  // Stop at the present position and forget the past.
  function reset(){
    velocity.fill(0);previous_velocity.fill(0);steady.fill(0)
    for(const {rows} of terms){rows.penalty.fill(0);rows.lambda.fill(0)}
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
  return {body,step,reset,readings,state,colours,order}
}

// What stretch.js would add: minus the block it stamps on its own vertices.
export function coupled_stretch(term){
  const {rows,vertices,rest}=term
  function couple(list,from,to,band,stride,body){
    const p=body.position
    for(let n=from;n<to;n+=3){
      const e=list[n]>>1,o=list[n+2]
      if(rows.idle[e])continue
      const a=3*vertices[2*e],b=3*vertices[2*e+1]
      const x=p[a]-p[b],y=p[a+1]-p[b+1],z=p[a+2]-p[b+2]
      const l=Math.sqrt(x*x+y*y+z*z)||1e-12,turn=Math.max(0,row_force(rows,e,l-rest[e])/l)
      const k=-Math.max(0,rows.penalty[e]-turn)/(l*l)
      const xy=k*x*y,xz=k*x*z,yz=k*y*z
      band[o]+=k*x*x-turn;band[o+1]+=xy;band[o+2]+=xz
      band[o+stride]+=xy;band[o+stride+1]+=k*y*y-turn;band[o+stride+2]+=yz
      band[o+2*stride]+=xz;band[o+2*stride+1]+=yz;band[o+2*stride+2]+=k*z*z-turn
    }
  }
  return {...term,couple}
}
