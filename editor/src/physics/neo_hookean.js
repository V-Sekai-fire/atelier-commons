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
export function neo_hookean({position,tetrahedra,mu,bulk}){
  const vertices=Int32Array.from(tetrahedra.flat()),count=vertices.length/4
  const gradients=new Float64Array(3*vertices.length),volume=new Float64Array(count)
  const moduli=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const mus=moduli(mu),bulks=moduli(bulk)
  // Columns x, y, z of F, their cofactors u, v, w, and J.
  const f=new Float64Array(18)
  for(let e=0;e<count;e++){
    const p=k=>[0,1,2].map(d=>position[3*vertices[4*e+k]+d]),o=p(0)
    const [a,b,c]=[1,2,3].map(k=>p(k).map((v,d)=>v-o[d]))
    const cross=(m,n)=>[m[1]*n[2]-m[2]*n[1],m[2]*n[0]-m[0]*n[2],m[0]*n[1]-m[1]*n[0]]
    const rows=[cross(b,c),cross(c,a),cross(a,b)]
    const det=a[0]*rows[0][0]+a[1]*rows[0][1]+a[2]*rows[0][2]
    if(Math.abs(det)<1e-11)throw Error('Degenerate tissue element')
    volume[e]=Math.abs(det)/6
    for(let d=0;d<3;d++){
      for(let k=0;k<3;k++){
        gradients[12*e+3*(k+1)+d]=rows[k][d]/det
        gradients[12*e+d]-=rows[k][d]/det
      }
    }
  }
  function deform(e,p){
    const k=4*e,g=12*e,o=3*vertices[k],a=3*vertices[k+1],b=3*vertices[k+2],c=3*vertices[k+3]
    const ox=p[o],oy=p[o+1],oz=p[o+2]
    const ax=p[a]-ox,ay=p[a+1]-oy,az=p[a+2]-oz
    const bx=p[b]-ox,by=p[b+1]-oy,bz=p[b+2]-oz
    const cx=p[c]-ox,cy=p[c+1]-oy,cz=p[c+2]-oz
    let l=gradients[g+3],m=gradients[g+6],n=gradients[g+9]
    const x0=ax*l+bx*m+cx*n,x1=ay*l+by*m+cy*n,x2=az*l+bz*m+cz*n
    l=gradients[g+4];m=gradients[g+7];n=gradients[g+10]
    const y0=ax*l+bx*m+cx*n,y1=ay*l+by*m+cy*n,y2=az*l+bz*m+cz*n
    l=gradients[g+5];m=gradients[g+8];n=gradients[g+11]
    const z0=ax*l+bx*m+cx*n,z1=ay*l+by*m+cy*n,z2=az*l+bz*m+cz*n
    f[0]=x0;f[1]=x1;f[2]=x2;f[3]=y0;f[4]=y1;f[5]=y2;f[6]=z0;f[7]=z1;f[8]=z2
    const u0=y1*z2-y2*z1,u1=y2*z0-y0*z2,u2=y0*z1-y1*z0
    f[9]=u0;f[10]=u1;f[11]=u2
    f[12]=z1*x2-z2*x1;f[13]=z2*x0-z0*x2;f[14]=z0*x1-z1*x0
    f[15]=x1*y2-x2*y1;f[16]=x2*y0-x0*y2;f[17]=x0*y1-x1*y0
    return x0*u0+x1*u1+x2*u2
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=list[k]>>2,g=3*list[k],V=volume[e],mu=mus[e]*V,bulk=bulks[e]*V
      const J=deform(e,body.position)
      const a=gradients[g],b=gradients[g+1],c=gradients[g+2],K=mu*(a*a+b*b+c*c)
      system[0]+=K;system[2]+=K;system[5]+=K
      system[6]+=mu*(f[0]*a+f[3]*b+f[6]*c)
      system[7]+=mu*(f[1]*a+f[4]*b+f[7]*c)
      system[8]+=mu*(f[2]*a+f[5]*b+f[8]*c)
      stamp(system,f[9]*a+f[12]*b+f[15]*c,f[10]*a+f[13]*b+f[16]*c,f[11]*a+f[14]*b+f[17]*c,
        bulk,bulk*(J-1)-mu)
    }
  }
  const determinant=(e,position)=>deform(e,position)
  function energy(position){
    let sum=0
    for(let e=0;e<count;e++){
      const J=deform(e,position),h=J-1-mus[e]/bulks[e]
      let I=0
      for(let k=0;k<9;k++)I+=f[k]*f[k]
      sum+=volume[e]*(mus[e]*I+bulks[e]*h*h)/2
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
  return {arity:vertices.length,vertices,rows,begin,primal,dual,rest,measure}
}
