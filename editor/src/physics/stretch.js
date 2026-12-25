// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT

// The distance between two vertices against its rest length, one row per
// pair in `ends`. A spring, a rod, a rope (lower 0) or a stop (upper 0) is a
// choice of numbers. rest and stiffness may change between steps.
// stiffening  how fast a spring grows stiffer, as skin does: at a strain s
// its force is stiffness times the extension times 1 + stiffening s^4.
export function stretch({ends,rest,stiffness=Infinity,stiffening=0,lower=-Infinity,upper=Infinity}){
  const vertices=Int32Array.from(ends),count=vertices.length/2
  const fill=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  return {kind:'stretch',arity:2,vertices,rows_each:1,lower:fill(lower),upper:fill(upper),
    reals:{rest:fill(rest),stiffness:fill(stiffness),stiffening:fill(stiffening)}}
}
