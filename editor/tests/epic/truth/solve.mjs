// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The truth for the soft-tissue cages, by a method that shares nothing with
// the editor's solver: explicit leapfrog steps some hundred times smaller
// than the live ones, forces from the deformation gradient, and the hard
// limits met exactly after every step (SHAKE with clamped impulses).
import {Quaternion,Vector3} from 'three'
import {transfer} from '../../../src/epic/soft-body.js'

const density=980,base=9,side=8,nodes=27
const cells=[]
for(let layer=0;layer<2;layer++)for(let j=0;j<side;j++){
  const a=layer*base,b=a+1+j,c=a+1+(j+1)%side,i=Math.min(b,c),k=Math.max(b,c)
  cells.push([a,i,k,k+base],[a,i,i+base,k+base],[a,a+base,i+base,k+base])
}
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]]
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]

export function world(cages){
  const count=cages.length*nodes,rest=cages.flatMap(c=>c.rest.map(p=>p.toArray()))
  const mass=new Float64Array(count),attached=i=>i%nodes<base,cage=i=>cages[Math.floor(i/nodes)]
  // Columns of the inverse rest matrix, row-major, and the signed volume.
  const elements=cages.flatMap((c,n)=>cells.map(cell=>{
    const ids=cell.map(i=>i+n*nodes),[a,b,d]=[1,2,3].map(k=>sub(rest[ids[k]],rest[ids[0]]))
    const det=dot(a,cross(b,d)),inverse=[cross(b,d),cross(d,a),cross(a,b)].map(r=>r.map(v=>v/det))
    const volume=Math.abs(det)/6
    for(const i of ids)mass[i]+=volume*density/4
    return {ids,inverse,volume,mu:c.mu,bulk:c.bulk_ratio*c.mu}
  }))
  const x=Float64Array.from(rest.flat()),v=new Float64Array(3*count),force=new Float64Array(3*count)
  const goal=Float64Array.from(x)
  const free=[]
  for(let i=0;i<count;i++)if(!attached(i))free.push(i)
  const hold=free.map(i=>{const c=cage(i);return 2700*c.support**2+(c.lowerSupport||0)*Math.max(0,(c.root.y-rest[i][1])/c.height)})
  const anchor=i=>i-i%nodes+3
  const slack=free.map(i=>1.045*Math.hypot(...sub(rest[i],rest[anchor(i)])))
  const walls=free.flatMap((i,k)=>[0,1,2].map(kind=>({i,kind,impulse:0})))
  const planes=cages.map(()=>[[0,0,0,0],[0,0,0,0],[0,0,0,0]])
  // Skin on the outside: springs along the edges of the faces that only one
  // element has, from 39 kPa as worn (31% strain) to 344 kPa at 60%.
  const seen=new Map()
  for(const {ids} of elements)for(let k=0;k<4;k++){
    const face=ids.filter((_,j)=>j!==k).sort((a,b)=>a-b),key=face.join()
    if(seen.has(key))seen.delete(key)
    else seen.set(key,face)
  }
  const skin=new Map()
  for(const [a,b,c] of seen.values())if(![a,b,c].every(attached)){
    const area=Math.hypot(...cross(sub(rest[b],rest[a]),sub(rest[c],rest[a])))/2
    for(const [i,j] of [[a,b],[a,c],[b,c]])if(!attached(i)||!attached(j)){
      const l=Math.hypot(...sub(rest[i],rest[j])),e=skin.get(i+' '+j)??{i,j,own:l/1.31,width:0}
      e.width+=area/l
      skin.set(i+' '+j,e)
    }
  }
  // Damping of volume: critical for the breathing of each element by itself,
  // whose square rate is 4 bulk sum |g|^2 / density over the shape gradients g.
  for(const e of elements){
    const [a,b,c]=e.inverse,g=[a,b,c,a.map((v,k)=>-v-b[k]-c[k])]
    e.damping=2*e.bulk/Math.sqrt(4*e.bulk*g.reduce((s,r)=>s+dot(r,r),0)/density)
  }
  const tension=(e,l)=>{const s=Math.max(0,l/e.own-1);return e.width*.0016*(15600*s+1538000*s**5/5)}
  // Force at rest that holds the skin's own tension, turned with the body.
  const held=new Float64Array(3*count),hold_now=new Float64Array(3*count)
  for(const e of skin.values()){
    const d=sub(rest[e.j],rest[e.i]),l=Math.hypot(...d),f=tension(e,l)/l
    for(let k=0;k<3;k++){held[3*e.i+k]-=f*d[k];held[3*e.j+k]+=f*d[k]}
  }
  // How far past the usual limits the sculpt itself reaches, per plane.
  const allowed=cages.map(()=>[.002,.002,Infinity])
  const F=new Float64Array(9),P=new Float64Array(9),C=new Float64Array(9)

  for(const i of free){
    const n=Math.floor(i/nodes),c=cages[n],from_root=sub(rest[i],c.root.toArray())
    allowed[n][0]=Math.min(allowed[n][0],dot(from_root,c.normal.toArray()))
    allowed[n][1]=Math.min(allowed[n][1],c.sign*rest[i][0])
    allowed[n][2]=Math.min(allowed[n][2],-1.14*c.height,from_root[1])
  }
  // Stress at rest: per kilogram it lifts by one g along the body's own up.
  const lift=[0,9.81,0]

  function deformation(e){
    const {ids,inverse}=e,o=3*ids[0]
    F.fill(0)
    for(let k=0;k<3;k++){
      const a=3*ids[k+1],r=inverse[k]
      for(let i=0;i<3;i++)for(let j=0;j<3;j++)F[3*i+j]+=(x[a+i]-x[o+i])*r[j]
    }
    C[0]=F[4]*F[8]-F[5]*F[7];C[1]=F[5]*F[6]-F[3]*F[8];C[2]=F[3]*F[7]-F[4]*F[6]
    C[3]=F[2]*F[7]-F[1]*F[8];C[4]=F[0]*F[8]-F[2]*F[6];C[5]=F[1]*F[6]-F[0]*F[7]
    C[6]=F[1]*F[5]-F[2]*F[4];C[7]=F[2]*F[3]-F[0]*F[5];C[8]=F[0]*F[4]-F[1]*F[3]
    return F[0]*C[0]+F[1]*C[1]+F[2]*C[2]
  }
  // out += scale * V * T Dm^-T for the corners of e.
  function spread(e,T,scale,out){
    const {ids,inverse,volume}=e,o=3*ids[0]
    for(let k=0;k<3;k++){
      const a=3*ids[k+1],r=inverse[k]
      for(let i=0;i<3;i++){
        const f=scale*volume*(T[3*i]*r[0]+T[3*i+1]*r[1]+T[3*i+2]*r[2])
        out[a+i]+=f;out[o+i]-=f
      }
    }
  }
  // dJ/dt of the element whose cofactors are in C.
  function swelling({ids,inverse}){
    const o=3*ids[0]
    let sum=0
    for(let k=0;k<3;k++){
      const a=3*ids[k+1],r=inverse[k]
      for(let i=0;i<3;i++)for(let j=0;j<3;j++)sum+=(v[a+i]-v[o+i])*r[j]*C[3*i+j]
    }
    return sum
  }
  function forces(){
    force.fill(0)
    for(const e of elements){
      const J=deformation(e),pressure=e.bulk*(J-1)-e.mu+e.damping*swelling(e)
      for(let k=0;k<9;k++)P[k]=e.mu*F[k]+pressure*C[k]
      spread(e,P,-1,force)
    }
    for(const e of skin.values()){
      const a=3*e.i,b=3*e.j,d=[x[b]-x[a],x[b+1]-x[a+1],x[b+2]-x[a+2]],l=Math.hypot(...d),f=tension(e,l)/l
      for(let k=0;k<3;k++){force[a+k]+=f*d[k];force[b+k]-=f*d[k]}
    }
    for(let k=0;k<3*count;k++)force[k]+=hold_now[k]
    for(let n=0;n<free.length;n++){
      const i=free[n],o=3*i,a=3*anchor(i),m=mass[i]
      let l=0
      for(let k=0;k<3;k++){
        force[o+k]-=m*hold[n]*(x[o+k]-goal[o+k])
        l+=(x[o+k]-x[a+k])**2
      }
      l=Math.sqrt(l)
      if(l>slack[n])for(let k=0;k<3;k++)force[o+k]-=620*m*(l-slack[n])*(x[o+k]-x[a+k])/l
      for(let k=0;k<3;k++)force[o+k]+=m*lift[k]
      force[o+1]-=m*9.81
    }
  }
  function project(limit){
    for(const w of walls)w.impulse=0
    for(let pass=0;pass<400;pass++){
      let worst=0
      for(const w of walls){
        const [nx,ny,nz,d]=planes[Math.floor(w.i/nodes)][w.kind],o=3*w.i
        const gap=nx*x[o]+ny*x[o+1]+nz*x[o+2]-d,move=Math.max(-w.impulse,-gap)
        if(!move)continue
        w.impulse+=move;x[o]+=nx*move;x[o+1]+=ny*move;x[o+2]+=nz*move
        worst=Math.max(worst,Math.abs(move))
      }
      if(worst<limit)return pass
    }
    return 400
  }
  const t3=new Vector3(),n3=new Vector3(),o3=new Vector3()
  function place(q,t){
    n3.set(0,9.81,0).applyQuaternion(q).toArray(lift)
    for(let i=0;i<count;i++)n3.fromArray(held,3*i).applyQuaternion(q).toArray(hold_now,3*i)
    rest.forEach((p,i)=>t3.fromArray(p).applyQuaternion(q).add(t).toArray(goal,3*i))
    cages.forEach((c,n)=>{
      o3.copy(c.root).applyQuaternion(q).add(t)
      const set=(k,d)=>{const w=planes[n][k];w[0]=n3.x;w[1]=n3.y;w[2]=n3.z;w[3]=d}
      n3.copy(c.normal).applyQuaternion(q);set(0,n3.dot(o3)+allowed[n][0])
      n3.set(c.sign,0,0).applyQuaternion(q);set(1,n3.dot(t)+allowed[n][1])
      n3.set(0,1,0).applyQuaternion(q);set(2,n3.dot(o3)+allowed[n][2])
    })
  }
  const before=new Float64Array(3*count),old_goal=new Float64Array(3*count)
  // `fresh`: the body was not seen before, so its tissue moves with it.
  function step(h,q,t,drag,fresh){
    old_goal.set(goal);before.set(x)
    forces()
    place(q,t)
    const keep=Math.exp(-drag*h)
    for(let i=0;i<count;i++)for(let k=3*i;k<3*i+3;k++){
      if(attached(i)){x[k]=goal[k];continue}
      const carried=(goal[k]-old_goal[k])/h
      if(fresh)v[k]=carried
      v[k]=carried+(v[k]-carried)*keep+h*force[k]/mass[i]
      x[k]+=h*v[k]
    }
    const passes=project(1e-10)
    for(let k=0;k<v.length;k++)v[k]=(x[k]-before[k])/h
    return passes
  }
  // Rest under gravity: heavy drag until nothing moves.
  function settle(q,t,h){
    // Move out of the limits first. Done inside a step, a millimetre in a
    // tiny step would be a blow of many metres a second.
    place(q,t);x.set(goal);project(1e-10);v.fill(0)
    let speed=1
    for(let i=0;i<6/h&&speed>1e-9;i++){
      step(h,q,t,30)
      speed=v.reduce((m,s)=>Math.max(m,Math.abs(s)),0)
    }
    v.fill(0)
    return speed
  }
  const offsets=n=>Array.from({length:nodes},(_,i)=>{
    const o=3*(n*nodes+i)
    return new Vector3(x[o]-goal[o],x[o+1]-goal[o+1],x[o+2]-goal[o+2])
  })
  return {step,settle,offsets,x,v,goal,mass,free,forces,force,elements,planes,walls,cages,place}
}

// The same calls as soft-body.js. `substeps` explicit steps per 1/60 s
// frame; the joint moves in a straight line between frames, as it does live.
export function build(substeps,record){
  function cageMotion(body,rest,cages){
    const w=world(cages),root=new Vector3().fromArray(rest.joints),lastQ=new Quaternion(),lastT=new Vector3()
    const q=new Quaternion(),t=new Vector3(),r=new Quaternion(),s=new Vector3()
    w.place(q,t)
    let started=false,moved=false
    function apply(frame){
      q.fromArray(frame.rotations)
      t.copy(root).applyQuaternion(q).negate().add(s.fromArray(frame.joints))
      if(started)for(let j=1;j<=substeps;j++,moved=true)
        w.step(1/60/substeps,r.slerpQuaternions(lastQ,q,j/substeps),s.lerpVectors(lastT,t,j/substeps),cages[0].damping,!moved)
      else w.settle(q,t,1/60/substeps)
      started=true
      lastQ.copy(q);lastT.copy(t)
      const all=cages.map((_,n)=>w.offsets(n))
      record?.(all)
      cages.forEach((c,n)=>transfer(c,frame.positions,all[n]))
    }
    return {apply,stats:()=>[]}
  }
  return {cageMotion}
}
