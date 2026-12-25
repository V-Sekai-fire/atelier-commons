// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,stamp} from './row.js'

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
