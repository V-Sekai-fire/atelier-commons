// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row} from '../physics/row.js'

// Bending of a strand about its styled shape, three rows for each run of
// three vertices. The error is the change of unit tangent across the middle
// vertex, less the one the style has there. A row's stiffness is the bending
// stiffness of the fiber (N m2) over the length the middle vertex stands for.
//
// The styled bend turns with the strand, by the shortest rotation from the
// styled tangent to the present one, again in every sweep: once a step would
// make a curl lag by a step. `swing` is the force on the ends because of that
// turn, without which a curl could gain energy. Twist is not followed, so a
// curl that rolls about its own axis is not resisted.
export function bend({triples,shape,stiffness}){
  const vertices=Int32Array.from(triples),count=vertices.length/3,rows=make_rows(3*count)
  const stiffnesses=typeof stiffness==='number'?new Float64Array(count).fill(stiffness):Float64Array.from(stiffness)
  const before=new Float64Array(count),after=new Float64Array(count)
  const styled=new Float64Array(3*count),tangent=new Float64Array(3*count),turned=new Float64Array(3*count),swing=new Float64Array(3*count)
  const u=new Float64Array(3)
  // Unit chord across the triple, into `out`.
  function chord(p,e,out,o){
    let l=0
    for(let k=0;k<3;k++){
      const d=p[3*vertices[3*e+2]+k]-p[3*vertices[3*e]+k]
      out[o+k]=d;l+=d*d
    }
    l=Math.sqrt(l)||1e-12
    for(let k=0;k<3;k++)out[o+k]/=l
    return l
  }
  const change=(p,e,k)=>{
    const a=p[3*vertices[3*e]+k],b=p[3*vertices[3*e+1]+k],c=p[3*vertices[3*e+2]+k]
    return (c-b)*after[e]-(b-a)*before[e]
  }
  for(let e=0;e<count;e++){
    for(const [out,i] of [[before,0],[after,1]]){
      let l=0
      for(let k=0;k<3;k++)l+=(shape[3*vertices[3*e+i+1]+k]-shape[3*vertices[3*e+i]+k])**2
      out[e]=1/(Math.sqrt(l)||1e-12)
    }
    chord(shape,e,tangent,3*e)
    for(let k=0;k<3;k++)styled[3*e+k]=change(shape,e,k)
    stiffnesses[e]*=2/(1/before[e]+1/after[e])
  }
  function turn(p){
    for(let e=0;e<count;e++){
      const o=3*e,l=chord(p,e,u,0)
      const tx=tangent[o],ty=tangent[o+1],tz=tangent[o+2],x=styled[o],y=styled[o+1],z=styled[o+2]
      // Rodrigues' formula with the axis t cross u, unnormalized.
      const ax=ty*u[2]-tz*u[1],ay=tz*u[0]-tx*u[2],az=tx*u[1]-ty*u[0],c=tx*u[0]+ty*u[1]+tz*u[2]
      const s=(ax*x+ay*y+az*z)/Math.max(1e-6,1+c)
      turned[o]=c*x+ay*z-az*y+ax*s
      turned[o+1]=c*y+az*x-ax*z+ay*s
      turned[o+2]=c*z+ax*y-ay*x+az*s
      const f=stiffnesses[e]*(change(p,e,0)-turned[o]),g=stiffnesses[e]*(change(p,e,1)-turned[o+1]),h=stiffnesses[e]*(change(p,e,2)-turned[o+2])
      const wx=y*h-z*g,wy=z*f-x*h,wz=x*g-y*f,fx=f*x+g*y+h*z,share=(f*ax+g*ay+h*az)/Math.max(1e-6,1+c)
      const qx=tx*fx+wy*tz-wz*ty+s*(g*tz-h*ty)+share*(y*tz-z*ty-s*tx)
      const qy=ty*fx+wz*tx-wx*tz+s*(h*tx-f*tz)+share*(z*tx-x*tz-s*ty)
      const qz=tz*fx+wx*ty-wy*tx+s*(f*ty-g*tx)+share*(x*ty-y*tx-s*tz),along=qx*u[0]+qy*u[1]+qz*u[2]
      swing[o]=(qx-along*u[0])/l;swing[o+1]=(qy-along*u[1])/l;swing[o+2]=(qz-along*u[2])/l
    }
  }
  function begin(body){
    turn(body.position)
    for(let r=0;r<rows.count;r++){
      const e=Math.floor(r/3)
      begin_row(rows,r,body,0,stiffnesses[e],1,change(body.position,e,r%3)-turned[r],Infinity)
    }
  }
  function primal(vertex,list,from,to,system,body){
    for(let n=from;n<to;n++){
      const e=Math.floor(list[n]/3),slot=list[n]-3*e
      const arm=slot===0?before[e]:slot===1?-before[e]-after[e]:after[e]
      for(let k=0;k<3;k++){
        const r=3*e+k
        system[k===0?0:k===1?2:5]+=rows.penalty[r]*arm*arm
        system[6+k]+=arm*row_force(rows,r,change(body.position,e,k)-turned[r])+(1-slot)*swing[r]
      }
    }
  }
  // The block between two vertices of a triple, for a solver that moves a
  // strand together: see tests/hair-studio/motion/runs.mjs.
  function couple(list,from,to,band,stride){
    for(let n=from;n<to;n+=3){
      const e=Math.floor(list[n]/3),o=list[n+2]
      const arm=slot=>slot===0?before[e]:slot===1?-before[e]-after[e]:after[e]
      const k=stiffnesses[e]*arm(list[n]-3*e)*arm(list[n+1])
      band[o]+=k;band[o+stride+1]+=k;band[o+2*stride+2]+=k
    }
  }
  function dual(body){
    turn(body.position)
    for(let r=0;r<rows.count;r++)dual_row(rows,r,change(body.position,Math.floor(r/3),r%3)-turned[r])
  }
  return {arity:3,vertices,rows,begin,primal,couple,dual,stiffness:stiffnesses}
}
