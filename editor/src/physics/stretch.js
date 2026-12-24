// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {inertia_of,penalty_max,stamp} from './avbd.js'

// Keep pairs of vertices at a rest length. `ends` holds two indices per
// element. A finite stiffness is a spring in N/m; Infinity is a hard limit
// held by a multiplier. side 'longest' only pulls (a tether), 'shortest'
// only pushes (a separation). Stiffness and rest may change between steps.
// ramp: penalty gained per sweep and unit strain, in units of the inertia.
// A steeper ramp holds lengths tighter, but at 10 sweeps or fewer it leaves
// a chain trembling by a millimetre instead of coming to rest.
export function stretch({ends,rest,stiffness=Infinity,side='both',ramp=10}){
  const vertices=Int32Array.from(ends),count=vertices.length/2
  const fill=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const lengths=fill(rest),stiffnesses=fill(stiffness)
  const penalty=new Float64Array(count),lambda=new Float64Array(count)
  const kept=new Float64Array(count),beta=new Float64Array(count),maximum=new Float64Array(count)
  const pulls=side!=='shortest',pushes=side!=='longest'
  const hard=stiffnesses.includes(Infinity)
  const clamp=force=>force>0?(pulls?force:0):pushes?force:0
  function length(p,a,b){
    const x=p[a]-p[b],y=p[a+1]-p[b+1],z=p[a+2]-p[b+2]
    return Math.sqrt(x*x+y*y+z*z)
  }
  function begin(body){
    for(let e=0;e<count;e++){
      if(stiffnesses[e]!==Infinity)continue
      const a=vertices[2*e],b=vertices[2*e+1],inertia=inertia_of(body,a,b)
      maximum[e]=inertia*penalty_max
      beta[e]=ramp*inertia/lengths[e]
      penalty[e]=Math.min(maximum[e],Math.max(inertia,penalty[e]*body.gamma))
      lambda[e]*=body.alpha*body.gamma
      const c0=length(body.position,3*a,3*b)-lengths[e]
      kept[e]=body.alpha*clamp(c0)
    }
  }
  function primal(vertex,list,from,to,system,body){
    const p=body.position
    for(let k=from;k<to;k++){
      const e=list[k]>>1,a=3*vertex,b=3*vertices[list[k]^1]
      const x=p[a]-p[b],y=p[a+1]-p[b+1],z=p[a+2]-p[b+2]
      const l=Math.sqrt(x*x+y*y+z*z)
      if(l<1e-12)continue
      const is_hard=stiffnesses[e]===Infinity,K=is_hard?penalty[e]:stiffnesses[e]
      const force=clamp(K*(l-lengths[e]-(is_hard?kept[e]:0))+(is_hard?lambda[e]:0))
      // A slack spring does nothing; a slack hard limit still resists, or a
      // stale multiplier would throw the vertex to and fro.
      if(!force&&!is_hard&&!(pulls&&pushes))continue
      // Tension also resists a sideways turn. Under compression that part
      // of the Hessian is negative, so leave it out.
      const turn=Math.max(0,force/l)
      stamp(system,x/l,y/l,z/l,K-turn,force)
      system[0]+=turn;system[2]+=turn;system[5]+=turn
    }
  }
  function dual(body){
    for(let e=0;e<count;e++){
      if(stiffnesses[e]!==Infinity)continue
      const value=length(body.position,3*vertices[2*e],3*vertices[2*e+1])-lengths[e]-kept[e]
      lambda[e]=clamp(penalty[e]*value+lambda[e])
      if(lambda[e])penalty[e]=Math.min(maximum[e],penalty[e]+beta[e]*Math.abs(value))
    }
  }
  return {arity:2,vertices,begin,primal,...(hard&&{dual}),state:[penalty,lambda],
    reset(){penalty.fill(0);lambda.fill(0)},rest:lengths,stiffness:stiffnesses,lambda}
}
