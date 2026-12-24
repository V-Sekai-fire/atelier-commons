// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of,stamp} from './row.js'

// Stable Neo-Hookean tetrahedra (Smith, de Goes and Kim 2018, in the form of
// Macklin and Mueller 2021): with F = Ds Dm^-1 and J = det F,
//   energy = V (mu/2 |F|^2 + bulk/2 (J - 1 - mu/bulk)^2), moduli in Pa.
// It has no force at rest and stays finite when an element turns inside out.
// J is linear in the place of any one vertex, so the vertex Hessian
//   V (mu |g|^2 I + bulk s s^T),  g the shape gradient, s = dJ/dx,
// is exact and positive definite: nothing to project.
//
// Both parts need only the edges from the vertex and numbers fixed at rest:
//   mu part  V mu sum_j (g . g_j) (x_j - x)
//   bulk part  s = w (b - a) x (c - a) over the opposite face a b c,
//              J = s . (x - a)
export function neo_hookean({position,tetrahedra,mu,bulk}){
  const vertices=Int32Array.from(tetrahedra.flat()),count=vertices.length/4
  const volume=new Float64Array(count)
  const moduli=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const mus=moduli(mu),bulks=moduli(bulk)
  const at=i=>[0,1,2].map(k=>position[3*i+k]),minus=(m,n)=>m.map((v,k)=>v-n[k])
  const dot=(m,n)=>m[0]*n[0]+m[1]*n[1]+m[2]*n[2]
  const cross=(m,n)=>[m[1]*n[2]-m[2]*n[1],m[2]*n[0]-m[0]*n[2],m[0]*n[1]-m[1]*n[0]]
  // Per corner: the face opposite, and w, V g . g_a, V g . g_b, V g . g_c.
  const faces=new Int32Array(12*count),constants=new Float64Array(16*count)
  for(let e=0;e<count;e++){
    const ids=[...vertices.subarray(4*e,4*e+4)]
    const corners=ids.map((i,n)=>{
      const face=ids.filter((_,m)=>m!==n),[pa,pb,pc]=face.map(at)
      const normal=cross(minus(pb,pa),minus(pc,pa)),determinant=dot(normal,minus(at(i),pa))
      if(Math.abs(determinant)<1e-11)throw Error('Degenerate tissue element')
      volume[e]=Math.abs(determinant)/6
      return {face,w:1/determinant,g:normal.map(v=>v/determinant)}
    })
    corners.forEach(({face,w,g},n)=>{
      const k=4*e+n
      face.forEach((i,m)=>{faces[3*k+m]=3*i})
      constants.set([w,...face.map(i=>volume[e]*dot(g,corners[ids.indexOf(i)].g))],4*k)
    })
  }
  function primal(vertex,list,from,to,system,{position:p}){
    const x=p[3*vertex],y=p[3*vertex+1],z=p[3*vertex+2]
    let diagonal=0,force_x=0,force_y=0,force_z=0
    for(let n=from;n<to;n++){
      const k=list[n],e=k>>2,a=faces[3*k],b=faces[3*k+1],c=faces[3*k+2]
      const ax=p[a]-x,ay=p[a+1]-y,az=p[a+2]-z
      const bx=p[b]-x,by=p[b+1]-y,bz=p[b+2]-z
      const cx=p[c]-x,cy=p[c+1]-y,cz=p[c+2]-z
      const mu=mus[e],ka=mu*constants[4*k+1],kb=mu*constants[4*k+2],kc=mu*constants[4*k+3]
      diagonal-=ka+kb+kc
      force_x+=ka*ax+kb*bx+kc*cx;force_y+=ka*ay+kb*by+kc*cy;force_z+=ka*az+kb*bz+kc*cz
      const w=constants[4*k],ux=bx-ax,uy=by-ay,uz=bz-az,vx=cx-ax,vy=cy-ay,vz=cz-az
      const sx=w*(uy*vz-uz*vy),sy=w*(uz*vx-ux*vz),sz=w*(ux*vy-uy*vx)
      const J=-(sx*ax+sy*ay+sz*az),bulk=bulks[e]*volume[e]
      stamp(system,sx,sy,sz,bulk,bulk*(J-1)-mu*volume[e])
    }
    system[0]+=diagonal;system[2]+=diagonal;system[5]+=diagonal
    system[6]+=force_x;system[7]+=force_y;system[8]+=force_z
  }
  function determinant(e,p){
    const k=4*e,[a,b,c]=[0,1,2].map(m=>[0,1,2].map(d=>p[faces[3*k+m]+d]))
    return constants[4*k]*dot(cross(minus(b,a),minus(c,a)),minus([0,1,2].map(d=>p[3*vertices[k]+d]),a))
  }
  // V |F|^2 is minus the sum over the edges i j of V g_i . g_j |x_i - x_j|^2.
  function energy(p){
    let sum=0
    for(let e=0;e<count;e++){
      const h=determinant(e,p)-1-mus[e]/bulks[e]
      sum+=volume[e]*bulks[e]*h*h/2
      for(let k=4*e;k<4*e+4;k++)for(let m=0;m<3;m++){
        const o=3*vertices[k],q=faces[3*k+m],x=p[o]-p[q],y=p[o+1]-p[q+1],z=p[o+2]-p[q+2]
        sum-=mus[e]*constants[4*k+1+m]*(x*x+y*y+z*z)/4
      }
    }
    return sum
  }
  return {arity:4,vertices,rows:make_rows(0),begin(){},primal,dual(){},volume,determinant,energy}
}

// Keep the volume that the tetrahedra enclose together, as one hard row.
// Each cell may still give way a little; the body as a whole may not. It
// touches every vertex of the outer surface, so these share no colour.
export function total_volume({position,tetrahedra,count=position.length/3}){
  const faces=new Map()
  for(const [a,b,c,d] of tetrahedra){
    const p=[a,b,c,d].map(i=>[0,1,2].map(k=>position[3*i+k])),e=[1,2,3].map(j=>p[j].map((v,k)=>v-p[0][k]))
    const det=e[0][0]*(e[1][1]*e[2][2]-e[1][2]*e[2][1])+e[0][1]*(e[1][2]*e[2][0]-e[1][0]*e[2][2])+e[0][2]*(e[1][0]*e[2][1]-e[1][1]*e[2][0])
    // Faces wound to look outward, whichever way the tetrahedron is listed.
    for(const face of [[b,c,d],[a,d,c],[a,b,d],[a,c,b]]){
      const key=[...face].sort((m,n)=>m-n).join()
      if(faces.has(key))faces.delete(key)
      else faces.set(key,det>0?face:[face[0],face[2],face[1]])
    }
  }
  const triangles=[...faces.values()]
  const vertices=Int32Array.from([...new Set(triangles.flat())].sort((a,b)=>a-b))
  // The two other corners of every surface triangle around each vertex.
  const offsets=new Int32Array(count+1),corners=new Int32Array(6*triangles.length)
  let filled=0
  for(let i=0;i<count;i++){
    for(const t of triangles){
      const k=t.indexOf(i)
      if(k>=0){corners[filled++]=t[(k+1)%3];corners[filled++]=t[(k+2)%3]}
    }
    offsets[i+1]=filled
  }
  const g=new Float64Array(3),rows=make_rows(1)
  let volume=0,last=-1,last_x=0,last_y=0,last_z=0
  // Gradient of the volume with respect to vertex i, 1/6 of the sum of cross
  // products. Taken about the vertex itself so that distance from the origin
  // costs no precision.
  function gradient(i,p){
    let x=0,y=0,z=0
    const o=3*i
    for(let k=offsets[i];k<offsets[i+1];k+=2){
      const a=3*corners[k],b=3*corners[k+1]
      const ax=p[a]-p[o],ay=p[a+1]-p[o+1],az=p[a+2]-p[o+2]
      const bx=p[b]-p[o],by=p[b+1]-p[o+1],bz=p[b+2]-p[o+2]
      x+=ay*bz-az*by;y+=az*bx-ax*bz;z+=ax*by-ay*bx
    }
    g[0]=x/6;g[1]=y/6;g[2]=z/6
  }
  function measure(p){
    const o=3*vertices[0]
    let sum=0
    for(const [i,j,k] of triangles){
      const a=3*i,b=3*j,c=3*k
      const ax=p[a]-p[o],ay=p[a+1]-p[o+1],az=p[a+2]-p[o+2]
      const bx=p[b]-p[o],by=p[b+1]-p[o+1],bz=p[b+2]-p[o+2]
      const cx=p[c]-p[o],cy=p[c+1]-p[o+1],cz=p[c+2]-p[o+2]
      sum+=ax*(by*cz-bz*cy)+ay*(bz*cx-bx*cz)+az*(bx*cy-by*cx)
    }
    return sum/6
  }
  const rest=measure(position)
  let surface=0
  for(const i of vertices){gradient(i,position);surface+=3*Math.sqrt(g[0]*g[0]+g[1]*g[1]+g[2]*g[2])}
  // The volume is linear in each vertex, so the change made by the vertex
  // solved before this one is exact without measuring the whole again.
  function catch_up(p){
    if(last<0)return
    const o=3*last
    volume+=g[0]*(p[o]-last_x)+g[1]*(p[o+1]-last_y)+g[2]*(p[o+2]-last_z)
    last=-1
  }
  function begin(body){
    let free=0
    for(const i of vertices)free+=body.pinned[i]?0:inertia_of(body,i)
    // A row in cubic metres: a vertex's movement counts by the area it moves.
    const area=surface/vertices.length/3
    volume=measure(body.position);last=-1
    begin_row(rows,0,body,free/vertices.length/(area*area),Infinity,rest,volume-rest,Infinity)
    volume=NaN
  }
  function primal(vertex,list,from,to,system,body){
    const p=body.position,o=3*vertex
    // The first vertex of the step finds the others moved by their warm start.
    if(volume!==volume)volume=measure(p)
    catch_up(p)
    gradient(vertex,p)
    stamp(system,g[0],g[1],g[2],rows.penalty[0],row_force(rows,0,volume-rest))
    last=vertex;last_x=p[o];last_y=p[o+1];last_z=p[o+2]
  }
  function dual(body){
    volume=measure(body.position);last=-1
    dual_row(rows,0,volume-rest)
  }
  return {arity:vertices.length,vertices,rows,begin,primal,dual,rest,measure,triangles}
}
