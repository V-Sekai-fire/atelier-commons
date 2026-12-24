// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The constraint row: every spring, rope, stop, contact, friction, weld and
// volume limit in the editor is this one thing. A row has an error, a
// stiffness, and a lower and an upper bound on its force:
//   force = clamp(penalty * (error - kept) + lambda, lower, upper)
// Both ways is (-Infinity, Infinity). A rope only pulls: lower 0. A stop only
// pushes: upper 0. Friction is bounded by the normal force. The force is the
// gradient of the row's energy, so a positive one drives the error down.
//
// The one distinction, read from the stiffness: a finite one is a spring
// whose penalty is that stiffness and which needs no multiplier; Infinity is
// a hard limit, whose penalty ramps up and whose multiplier lambda carries
// the force (Eqs. 11, 16 and 19 of the paper).
const {abs,max,min}=Math
const penalty_max=1e6    // the cap, in units of the row's inertia
const penalty_ramp=4    // gain per sweep and unit of error over `size`

export function make_rows(count){
  const flat=()=>new Float64Array(count)
  return {count,error:flat(),force:flat(),penalty:flat(),lambda:flat(),lower:flat().fill(-Infinity),upper:flat().fill(Infinity),
    kept:flat(),gain:flat(),maximum:flat(),memory:flat(),
    idle:new Uint8Array(count),started:new Uint8Array(count)}
}

// Mass over dt^2 that a row between two vertices works against. Penalties
// are in units of it, so a row acts alike on a hair and on a kilogram.
export function inertia_of(body,a,b=a){
  const x=body.pinned[a]?0:1/body.mass[a],y=a===b||body.pinned[b]?0:1/body.mass[b]
  return x+y>0?1/((x+y)*body.implicit_dt*body.implicit_dt):0
}
// How far a vertex can move in this step, about.
export function travel_of({velocity,acceleration,dt},i){
  let sum=0
  for(let k=3*i;k<3*i+3;k++)sum+=abs(velocity[k]*dt)+abs(acceleration[k]*dt*dt)
  return sum
}

// Start row k's step from its error now. A row whose force stays 0 for any
// error within `reach` of that is idle: nothing looks at it in this step.
// size  the error that counts as large, for the ramp.
export function begin_row(rows,k,body,inertia,stiffness,size,error,reach){
  const {penalty,lambda,lower,upper}=rows,hard=stiffness===Infinity
  rows.error[k]=error;rows.force[k]=0
  rows.started[k]=0
  rows.idle[k]=bounded(rows,k,error-reach)===0&&bounded(rows,k,error+reach)===0?1:0
  if(rows.idle[k]){penalty[k]=lambda[k]=0;return}
  rows.memory[k]=hard?1:0
  rows.maximum[k]=hard?inertia*penalty_max:stiffness
  penalty[k]=min(rows.maximum[k],max(hard?inertia:stiffness,penalty[k]*body.gamma))
  rows.gain[k]=penalty_ramp*inertia/size
  rows.started[k]=lambda[k]===0?1:0
  lambda[k]*=body.alpha*body.gamma
  rows.kept[k]=rows.memory[k]*body.alpha*min(max(error,sign_only(lower[k])),sign_only(upper[k]))
}
const bounded=(rows,k,force)=>min(rows.upper[k],max(rows.lower[k],force))
// An error on the side where the row may not act is no error to keep.
const sign_only=bound=>bound===0?0:bound*Infinity

export function row_force(rows,k,error){
  return min(rows.upper[k],max(rows.lower[k],rows.penalty[k]*(error-rows.kept[k])+rows.lambda[k]))
}
export function dual_row(rows,k,error){
  const force=row_force(rows,k,error)
  rows.error[k]=error;rows.force[k]=force
  rows.lambda[k]=rows.memory[k]*force
  // The penalty grows only while the row holds, not at a bound.
  if(force>rows.lower[k]&&force<rows.upper[k])
    rows.penalty[k]=min(rows.maximum[k],rows.penalty[k]+rows.gain[k]*abs(error-rows.kept[k]))
}

// Add a row to a vertex's block: direction x y z, stiffness and force.
export function stamp(system,x,y,z,stiffness,force){
  system[0]+=stiffness*x*x
  system[1]+=stiffness*y*x;system[2]+=stiffness*y*y
  system[3]+=stiffness*z*x;system[4]+=stiffness*z*y;system[5]+=stiffness*z*z
  system[6]+=force*x;system[7]+=force*y;system[8]+=force*z
}
