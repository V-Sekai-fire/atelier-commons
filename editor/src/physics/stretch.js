// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of,travel_of,stamp} from './row.js'

// The distance between two vertices against its rest length, one row per
// pair in `ends`. A spring, a rod, a rope (lower 0) or a stop (upper 0) is a
// choice of numbers. rest and stiffness may change between steps.
export function stretch({ends,rest,stiffness=Infinity,lower=-Infinity,upper=Infinity}){
  const vertices=Int32Array.from(ends),count=vertices.length/2,rows=make_rows(count)
  const fill=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const lengths=fill(rest),stiffnesses=fill(stiffness)
  rows.lower.fill(lower);rows.upper.fill(upper)
  function error(p,e){
    const a=3*vertices[2*e],b=3*vertices[2*e+1],x=p[a]-p[b],y=p[a+1]-p[b+1],z=p[a+2]-p[b+2]
    return Math.sqrt(x*x+y*y+z*z)-lengths[e]
  }
  function begin(body){
    for(let e=0;e<count;e++){
      const a=vertices[2*e],b=vertices[2*e+1]
      begin_row(rows,e,body,inertia_of(body,a,b),stiffnesses[e],lengths[e],error(body.position,e),
        .25*lengths[e]+travel_of(body,a)+travel_of(body,b))
    }
  }
  function primal(vertex,list,from,to,system,body){
    const p=body.position
    for(let k=from;k<to;k++){
      const e=list[k]>>1
      if(rows.idle[e])continue
      const a=3*vertex,b=3*vertices[list[k]^1]
      const x=p[a]-p[b],y=p[a+1]-p[b+1],z=p[a+2]-p[b+2]
      const l=Math.sqrt(x*x+y*y+z*z)||1e-12
      const force=row_force(rows,e,l-lengths[e])
      // Tension also resists a sideways turn. Under compression that part
      // of the Hessian is negative, so leave it out.
      const turn=Math.max(0,force/l)
      stamp(system,x/l,y/l,z/l,Math.max(0,rows.penalty[e]-turn),force)
      system[0]+=turn;system[2]+=turn;system[5]+=turn
    }
  }
  function dual(body){
    for(let e=0;e<count;e++)if(!rows.idle[e])dual_row(rows,e,error(body.position,e))
  }
  return {arity:2,vertices,rows,begin,primal,dual,rest:lengths,stiffness:stiffnesses}
}
