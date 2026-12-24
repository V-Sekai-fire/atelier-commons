// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {inertia_of,penalty_max} from './avbd.js'

// Pull vertices towards places of their own: tissue on its support, a hair on
// its styled shape, a tendon on its bone. Finite stiffness is N/m; Infinity
// is a weld held by a multiplier. `target` is flat xyz per listed vertex and
// may move between steps. size: the length scale that the ramp works in.
export function pull({vertices:ids,target,stiffness=Infinity,ramp=10,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length,goal=Float64Array.from(target)
  const stiffnesses=typeof stiffness==='number'?new Float64Array(count).fill(stiffness):Float64Array.from(stiffness)
  const hard=stiffnesses.includes(Infinity)
  const penalty=new Float64Array(count),lambda=new Float64Array(3*count),kept=new Float64Array(3*count)
  const inertia=new Float64Array(count)
  function begin(body){
    for(let e=0;e<count;e++){
      if(stiffnesses[e]!==Infinity)continue
      inertia[e]=inertia_of(body,vertices[e])
      penalty[e]=Math.min(inertia[e]*penalty_max,Math.max(inertia[e],penalty[e]*body.gamma))
      for(let k=0;k<3;k++){
        lambda[3*e+k]*=body.alpha*body.gamma
        kept[3*e+k]=body.alpha*(body.position[3*vertices[e]+k]-goal[3*e+k])
      }
    }
  }
  function primal(vertex,list,from,to,system,body){
    for(let n=from;n<to;n++){
      const e=list[n],weld=stiffnesses[e]===Infinity,K=weld?penalty[e]:stiffnesses[e]
      system[0]+=K;system[2]+=K;system[5]+=K
      for(let k=0;k<3;k++){
        const value=body.position[3*vertex+k]-goal[3*e+k]
        system[6+k]+=weld?K*(value-kept[3*e+k])+lambda[3*e+k]:K*value
      }
    }
  }
  function dual(body){
    for(let e=0;e<count;e++){
      if(stiffnesses[e]!==Infinity)continue
      let worst=0
      for(let k=0;k<3;k++){
        const value=body.position[3*vertices[e]+k]-goal[3*e+k]-kept[3*e+k]
        lambda[3*e+k]+=penalty[e]*value
        worst=Math.max(worst,Math.abs(value))
      }
      penalty[e]=Math.min(inertia[e]*penalty_max,penalty[e]+ramp*inertia[e]/size*worst)
    }
  }
  return {arity:1,vertices,begin,primal,...(hard&&{dual}),state:[penalty,lambda],
    reset(){penalty.fill(0);lambda.fill(0)},target:goal,stiffness:stiffnesses}
}
