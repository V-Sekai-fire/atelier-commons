// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of,stamp} from './row.js'

// A woven sheet in its own plane, three rows to a triangle: how far the warp
// is stretched, how far the weft is, and how far their right angle is sheared.
// `material` is u v of each corner in metres of flat cloth, u along the weft
// and v along the warp, six numbers to a triangle. The stiffnesses are newtons
// per metre of width, as fabric testers print them: warp and weft per unit of
// strain, shear per radian. One number for all, or one for each triangle.
// loss  seconds: shearing also resists its own speed, by loss times the
//   stiffness, as the yarns rub where they cross. Pulling has none.
export function membrane({triangles,material,warp,weft,shear,loss=0}){
  const vertices=Int32Array.from(triangles),count=vertices.length/3,rows=make_rows(3*count)
  const slope=new Float64Array(6*count)      // d/du and d/dv of each corner
  const area=new Float64Array(count),stiffnesses=new Float64Array(3*count)
  const at=(value,e)=>typeof value==='number'?value:value[e]
  for(let e=0;e<count;e++){
    const m=6*e,a=material[m+2]-material[m],b=material[m+3]-material[m+1],c=material[m+4]-material[m],d=material[m+5]-material[m+1]
    const twice=a*d-b*c,s=6*e
    if(!twice)throw Error('A cloth triangle has no area.')
    slope[s+2]=d/twice;slope[s+3]=-c/twice
    slope[s+4]=-b/twice;slope[s+5]=a/twice
    slope[s]=-slope[s+2]-slope[s+4];slope[s+1]=-slope[s+3]-slope[s+5]
    area[e]=Math.abs(twice)/2
    // A row's energy is half its stiffness times its error squared, so the
    // area it speaks for belongs to the stiffness.
    stiffnesses[3*e]=at(weft,e)*area[e];stiffnesses[3*e+1]=at(warp,e)*area[e];stiffnesses[3*e+2]=at(shear,e)*area[e]
  }
  // One metre of flat weft and of flat warp as they lie now, u then v.
  const now=new Float64Array(6)
  function measure(p,e){
    const a=3*vertices[3*e],b=3*vertices[3*e+1],c=3*vertices[3*e+2],s=6*e
    for(let k=0;k<3;k++){
      now[k]=slope[s]*p[a+k]+slope[s+2]*p[b+k]+slope[s+4]*p[c+k]
      now[3+k]=slope[s+1]*p[a+k]+slope[s+3]*p[b+k]+slope[s+5]*p[c+k]
    }
  }
  const length=o=>Math.sqrt(now[o]*now[o]+now[o+1]*now[o+1]+now[o+2]*now[o+2])||1e-12
  const across=()=>now[0]*now[3]+now[1]*now[4]+now[2]*now[5]
  function begin(body){
    const share=loss/body.dt
    for(let e=0;e<count;e++){
      measure(body.position,e)
      const inertia=inertia_of(body,vertices[3*e],vertices[3*e+1])
      begin_row(rows,3*e,body,inertia,stiffnesses[3*e],1,length(0)-1,Infinity)
      begin_row(rows,3*e+1,body,inertia,stiffnesses[3*e+1],1,length(3)-1,Infinity)
      const angle=across()
      begin_row(rows,3*e+2,body,inertia,stiffnesses[3*e+2]*(1+share),1,angle,Infinity)
      // k angle + k loss (angle - angle at the start) / dt, as one spring.
      rows.kept[3*e+2]=angle*share/(1+share)
    }
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=(list[k]/3)|0,s=6*e+2*(list[k]-3*e),bu=slope[s],bv=slope[s+1]
      measure(body.position,e)
      yarn(system,0,bu,3*e);yarn(system,3,bv,3*e+1)
      const r=3*e+2
      stamp(system,bu*now[3]+bv*now[0],bu*now[4]+bv*now[1],bu*now[5]+bv*now[2],rows.penalty[r],row_force(rows,r,across()))
    }
  }
  // Tension also resists a sideways turn of the yarn. Under compression that
  // part of the Hessian is negative, so it is left out.
  function yarn(system,o,b,r){
    const l=length(o),force=row_force(rows,r,l-1),turn=Math.max(0,force/l)*b*b
    stamp(system,now[o]/l*b,now[o+1]/l*b,now[o+2]/l*b,rows.penalty[r],force)
    const x=now[o]/l,y=now[o+1]/l,z=now[o+2]/l
    system[0]+=turn*(1-x*x)
    system[1]-=turn*y*x;system[2]+=turn*(1-y*y)
    system[3]-=turn*z*x;system[4]-=turn*z*y;system[5]+=turn*(1-z*z)
  }
  function dual(body){
    for(let e=0;e<count;e++){
      measure(body.position,e)
      dual_row(rows,3*e,length(0)-1);dual_row(rows,3*e+1,length(3)-1);dual_row(rows,3*e+2,across())
    }
  }
  return {arity:3,vertices,rows,begin,primal,dual,area,stiffness:stiffnesses}
}
