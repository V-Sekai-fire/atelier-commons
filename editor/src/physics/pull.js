// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT

// Pull vertices towards places of their own, three rows each along x, y, z:
// tissue on its support, a hair on its styled shape, a tendon on its bone.
// `target` is flat xyz per listed vertex and may move between steps.
export function pull({vertices:ids,target,stiffness=Infinity,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length
  return {kind:'pull',arity:1,vertices,rows_each:3,reals:{target:Float64Array.from(target),
    stiffness:typeof stiffness==='number'?new Float64Array(count).fill(stiffness):Float64Array.from(stiffness),size:[size]}}
}
