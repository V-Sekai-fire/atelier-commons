// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair on the one solver. A guide is a chain of vertices with hard lengths, a
// spring to its styled shape and springs along it against bending. The guides
// touch the body and not each other, so each group of them is a solver of its
// own, which a program may run beside the others.
import {make_solver} from '../avbd.js'
import {pull} from '../pull.js'
import {stretch} from '../stretch.js'
import {contact} from '../contact.js'
// Of the memory that packed() writes. Raise it whenever a program built from
// core/ could no longer read what an older one wrote: then the client refuses
// the older file and the avatar keeps the hair it has.
export const version=2
export const knots=24
const line_density=2.6e-3   // kg a metre: some forty hairs a guide

// The numbers of the editor's own strand motion (../../hair-studio/
// dynamics.js), which moves a share of the way to the styled shape each 1/120 s,
// as the stiffness of a spring and a drag a second.
// played  as it moves with a character, not as in the shake test.
export function numbers({stiffness,damping},played=true){
  const s=stiffness*.01,rate=120
  return {
    hold:t=>rate*rate*(played?.0016+s*s*.017+.006*(1-t):.002+s*s*.056+.002*(1-t)),
    bend:rate*rate/((1-s)*.18+.002),
    drag:-rate*Math.log(1-damping*(played?.0035:.006))
  }
}

/**
 * bones  where they are at rest, 3x4 numbers each, rows first, in metres of the
 * solver. bone  the one the hair grows on. guides  x y z of every knot on that
 * bone, 24 a guide. holds  the share of each guide that does not move.
 * shapes  what the hair stays outside: [bone, x y z radius, x y z radius], cones
 * with round ends, where they are at rest.
 * gravity, and air  what the air takes of the head's speed a second, at most
 * air_most: the page's own numbers (../../hair-studio/preview.js).
 * every  solve every so many knots; the ones between follow. group  guides a solver.
 */
export function hang({guides,holds,bones,bone=0,shapes=[],numbers:{hold,bend,drag},every=1,group=20,
  rate=480,sweeps=4,friction=0,longest=.1,jump=.5,gravity=5,air=12,air_most=15}){
  const count=holds.length,solvers=[],own=[],m=bones.slice(12*bone,12*bone+12)
  const out=([x,y,z])=>[0,4,8].map(r=>m[r]*x+m[r+1]*y+m[r+2]*z+m[r+3])
  const into=(b,[x,y,z])=>{const q=bones.slice(12*b,12*b+12),d=[x-q[3],y-q[7],z-q[11]];return [0,1,2].map(c=>q[c]*d[0]+q[4+c]*d[1]+q[8+c]*d[2])}
  shapes=shapes.map(([b,ax,ay,az,ra,bx,by,bz,rb])=>[b,...into(b,[ax,ay,az]),ra,...into(b,[bx,by,bz]),rb])
  for(let j=0;j<knots;j+=every)own.push(j)
  if(own.at(-1)!==knots-1)own.push(knots-1)
  const n=own.length
  for(let first=0;first<count;first+=group){
    const here=Math.min(group,count-first),position=[],mass=[],pinned=[],share=[],ends=[],rest=[],stiffness=[],outputs=[],pulls=[]
    for(let g=0;g<here;g++){
      const at=j=>out([0,1,2].map(d=>guides[3*((first+g)*knots+j)+d])),far=(a,b)=>Math.hypot(...at(a).map((v,d)=>v-at(b)[d]))
      let long=0
      for(let j=1;j<knots;j++)long+=far(j,j-1)
      const each=line_density*long/(n-1)
      own.forEach((j,k)=>{
        const t=j/(knots-1),i=g*n+k,free=k<1?0:Math.min(1,Math.max(0,(t-holds[first+g])*6))
        position.push(...at(j));mass.push(free?each/free:1);pinned.push(free?0:1);share.push(.6+2*t);pulls.push(each*hold(t))
        for(const span of [1,2,4]){
          if(span%every&&span>1||k<Math.max(1,span/every)||!free)continue
          const back=span===1?1:span/every
          if(span>1&&back===1)continue
          ends.push(i,i-back);rest.push(far(j,own[k-back]));stiffness.push(span===1?Infinity:each*bend)
        }
      })
      for(let j=0;j<knots;j++){
        const k=Math.max(1,own.findIndex(v=>v>=j)),a=own[k-1],b=own[k]
        outputs.push([g*n+k-1,g*n+k,(j-a)/(b-a)])
      }
    }
    const ids=[...pinned.keys()].filter(i=>!pinned[i])
    const terms=[pull({vertices:ids,target:ids.flatMap(i=>position.slice(3*i,3*i+3)),stiffness:ids.map(i=>pulls[i])}),
      stretch({ends,rest,stiffness}),contact({vertices:ids,friction,margin:.002,size:.005})]
    // The core looks at the shapes itself.
    delete terms[2].prepare
    if(!shapes.length)terms.pop()
    const solver=make_solver({position,mass,pinned,terms,iterations:sweeps,gamma:.95,memory:0,quantum:0,
      frame:{bones,bone_of:mass.map(()=>bone),share,shapes,outputs,pull:0,contact:shapes.length?2:-1,rate,longest,jump,gravity,air,air_most}})
    solver.body.drag=drag
    solvers.push(solver)
  }
  // Moves the bones to `to` in `time` seconds and gives how far each knot is
  // from its rest, on its bone: 3 numbers a knot.
  const moved=new Float64Array(3*knots*count)
  function run(to,time,push=[0,0,0]){
    solvers.forEach(({body,run_frame},s)=>{
      body.bones.set(to);body.frame.set(push,7);run_frame(time);moved.set(body.moved,3*knots*group*s)
    })
    return moved
  }
  return {solvers,run,moved}
}

// What a program needs to go on from here, as arrays of a file (file.js): the
// memory of every solver, one after the other, and how long each is. name:
// `solver` for the head one wears, `far` for the same hair on others, made with
// fewer knots and steps.
export const packed=({solvers},name='solver')=>({
  [name+'_sizes']:Int32Array.from(solvers.flatMap(s=>[s.integers.length,s.reals.length])),
  [name+'_integers']:Int32Array.from(solvers.flatMap(s=>[...s.integers])),
  [name+'_reals']:Float64Array.from(solvers.flatMap(s=>[...s.reals]))
})
