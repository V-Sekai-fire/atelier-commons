// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of} from './row.js'

// Pull vertices towards places of their own, three rows each along x, y, z:
// tissue on its support, a hair on its styled shape, a tendon on its bone.
// `target` is flat xyz per listed vertex and may move between steps.
export function pull({vertices:ids,target,stiffness=Infinity,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length,goal=Float64Array.from(target)
  const stiffnesses=typeof stiffness==='number'?new Float64Array(count).fill(stiffness):Float64Array.from(stiffness)
  const rows=make_rows(3*count)
  function begin(body){
    for(let e=0;e<count;e++)for(let k=0;k<3;k++)
      begin_row(rows,3*e+k,body,inertia_of(body,vertices[e]),stiffnesses[e],size,
        body.position[3*vertices[e]+k]-goal[3*e+k],Infinity)
  }
  function primal(vertex,list,from,to,system,body){
    for(let n=from;n<to;n++)for(let k=0;k<3;k++){
      const r=3*list[n]+k
      system[k===0?0:k===1?2:5]+=rows.penalty[r]
      system[6+k]+=row_force(rows,r,body.position[3*vertex+k]-goal[r])
    }
  }
  function dual(body){
    for(let r=0;r<rows.count;r++)dual_row(rows,r,body.position[3*vertices[Math.floor(r/3)]+r%3]-goal[r])
  }
  return {arity:1,vertices,rows,begin,primal,dual,target:goal,stiffness:stiffnesses}
}
