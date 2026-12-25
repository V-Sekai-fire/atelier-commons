// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fit joint rotations to points read from pictures. Every rotation is solved on
// SO(3) by matching directions (rotation-star.mjs); no Euler angle is formed.
// Directions rather than positions, so a reference with other proportions still
// gives this body the same pose. World axes: x to the figure's left, y up, z forward.
import {Quaternion} from 'three'

const sub=(a,b)=>a.map((v,i)=>v-b[i]),add=(a,b,s=1)=>a.map((v,i)=>v+s*b[i])
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2],norm=a=>Math.sqrt(dot(a,a))
const unit=a=>{const n=norm(a);return n>1e-9?a.map(v=>v/n):[0,0,0]}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const middle=(a,b)=>add(a,b).map(v=>v/2)
const mul=(a,b)=>[0,1,2].flatMap(r=>[0,1,2].map(c=>a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c]))
const transpose=a=>[a[0],a[3],a[6],a[1],a[4],a[7],a[2],a[5],a[8]]
const turn=(m,v)=>[0,1,2].map(r=>m[3*r]*v[0]+m[3*r+1]*v[1]+m[3*r+2]*v[2])
export function matrixOf([x,y,z,w]){
  return [1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]
}
export function quaternionOf(m){
  // Take the largest component first, so no turn is ill conditioned.
  const t=[m[0]-m[4]-m[8],m[4]-m[0]-m[8],m[8]-m[0]-m[4],m[0]+m[4]+m[8]],k=t.indexOf(Math.max(...t)),s=2*Math.sqrt(1+t[k])
  const q=k===3?[(m[7]-m[5])/s,(m[2]-m[6])/s,(m[3]-m[1])/s,s/4]:k===0?[s/4,(m[1]+m[3])/s,(m[2]+m[6])/s,(m[7]-m[5])/s]:
    k===1?[(m[1]+m[3])/s,s/4,(m[5]+m[7])/s,(m[2]-m[6])/s]:[(m[2]+m[6])/s,(m[5]+m[7])/s,s/4,(m[3]-m[1])/s]
  const n=Math.hypot(...q)*(q[3]<0?-1:1)
  return q.map(v=>v/n+0)
}
const between=(a,b,t)=>matrixOf(new Quaternion(...quaternionOf(a)).slerp(new Quaternion(...quaternionOf(b)),t).toArray())

export function skeleton({jointNames,parents,joints,rotations}){
  const index=Object.fromEntries(jointNames.map((n,i)=>[n,i]))
  const rest=jointNames.map((_,i)=>joints.slice(3*i,3*i+3)),frame=jointNames.map((_,i)=>matrixOf(unitQuaternion(rotations.slice(4*i,4*i+4))))
  const parentOf=i=>parents[i]>=0&&parents[i]!==i?parents[i]:-1
  return {index,rest,frame,names:jointNames,parentOf,
    at:name=>rest[index[name]],
    // Pose the joints from local turns: quaternions in each joint's own rest frame.
    forward(turns){
      const world=[],position=[]
      jointNames.forEach((name,i)=>{
        const p=parentOf(i),q=turns[name]?matrixOf(turns[name]):null
        const bind=p<0?frame[i]:mul(transpose(frame[p]),frame[i])
        const offset=p<0?rest[i]:turn(transpose(frame[p]),sub(rest[i],rest[p]))
        world[i]=p<0?bind:mul(world[p],bind)
        if(q)world[i]=mul(world[i],q)
        position[i]=p<0?offset:add(position[p],turn(world[p],offset))
      })
      return {world,position,at:name=>position[index[name]]}
    }}
}
function unitQuaternion(q){const n=Math.hypot(...q);return q.map(v=>v/n)}

const about=([x,y,z],t)=>{const c=Math.cos(t),s=Math.sin(t),d=1-c;return [c+x*x*d,x*y*d-z*s,x*z*d+y*s,y*x*d+z*s,c+y*y*d,y*z*d-x*s,z*x*d-y*s,z*y*d+x*s,c+z*z*d]}
const degrees=Math.PI/180
// How far a limb may turn about its own bone from its natural turn.
export const twistLimit={upperarm:75*degrees,thigh:42*degrees,hand:85*degrees}

// points: {name:[x,y,z]} in any one scale. Needed: thighs, upper arms, lower arms, hands,
// calves and feet of both sides. Used when present: neck_01, head, nose and ears, knuckles
// (middle_01, index_01, pinky_01), balls of the feet. A limb without its points keeps rest.
export function fitPose(star,bones,points,{levelFeet=false,upper=false,noseRest=[0,-.12,1],headTurn=null}={}){
  const has=(...names)=>names.every(n=>points[n])
  const want=(a,b)=>unit(sub(points[b],points[a]))
  const rest=(a,b)=>unit(sub(bones.at(b),bones.at(a)))
  const W={}                         // World turn of each solved joint, from rest.
  const mids=p=>unit(sub(middle(p('upperarm_l'),p('upperarm_r')),middle(p('thigh_l'),p('thigh_r'))))
  if(!has('thigh_l','thigh_r','upperarm_l','upperarm_r'))throw Error('Hips and shoulders are needed.')
  const trunk={to:mids(n=>points[n]),from:mids(bones.at)}
  // The turn about the vertical alone, for what a picture of the upper body does not show.
  const facing=cross(want('upperarm_r','upperarm_l'),[0,1,0]),heading=star.match([{to:unit([facing[0],0,facing[2]]),from:[0,0,1]},{to:[0,1,0],from:[0,1,0]}])
  W.pelvis=star.match([{to:want('thigh_r','thigh_l'),from:rest('thigh_r','thigh_l')},trunk])
  const chest=star.match([{to:want('upperarm_r','upperarm_l'),from:rest('upperarm_r','upperarm_l')},trunk])
  if(upper){
    W.pelvis=between(heading,chest,.3)
    W.thigh_l=W.thigh_r=heading
  }
  for(let k=1;k<=5;k++)W['spine_0'+k]=between(W.pelvis,chest,k/5)
  // One more direction on top of a parent's turn, by the shortest arc.
  const follow=(parent,pairs)=>mul(star.match(pairs.map(p=>({...p,from:turn(parent,p.from)}))),parent)

  // Face direction from nose and ears when they were seen, else the neck line alone.
  let head=chest
  if(headTurn)head=headTurn
  else if(has('nose','ear_l','ear_r')){
    const across=want('ear_r','ear_l'),ahead=unit(sub(points.nose,middle(points.ear_l,points.ear_r)))
    head=star.match([{to:across,from:[1,0,0]},{to:ahead,from:unit(noseRest)}])
  }else if(has('neck_01','head'))head=follow(chest,[{to:want('neck_01','head'),from:rest('neck_01','head')}])
  W.neck_01=between(chest,head,1/3);W.neck_02=between(chest,head,2/3);W.head=head

  // A limb is two bones and a hinge. The rig's local +Z is the hinge, and both the
  // elbow and the knee fold about -Z. The hinge direction fades out as the limb straightens.
  // The turn about direction `u` that separates two turns which both carry the bone onto it.
  function twistAbout(R,u){
    const frame=star.match([{to:[1,0,0],from:u}])
    return star.swingTwist(mul(mul(frame,R),transpose(frame)),0).angle
  }
  // Carrying a bone to a far direction by the shortest arc twists it at random once the two
  // are nearly opposite. Shoulders pass through the side of the body, so arms do here.
  function natural(base,root,hinge,u){
    const from=turn(base,rest(root,hinge))
    if(!root.startsWith('upperarm'))return mul(star.match([{to:u,from}]),base)
    const side=turn(base,[root.endsWith('_l')?1:-1,0,0])
    return mul(mul(star.match([{to:u,from:side}]),star.match([{to:side,from}])),base)
  }
  function limb(base,root,hinge,end,adjust){
    let upper=want(root,hinge),lower=want(hinge,end)
    if(adjust)[upper,lower]=adjust(upper,lower)
    const f=bones.frame[bones.index[hinge]],axis=[f[2],f[5],f[8]]
    const normal=cross(upper,lower),bend=Math.min(1,norm(normal)/.35)
    const pair={to:unit(normal).map(v=>-v),from:axis,weight:bend}
    const add=bend>.05?[pair]:[]
    const plain=natural(base,root,hinge,upper)
    let angle=0
    if(add.length){
      const seen=follow(base,[{to:upper,from:rest(root,hinge)},{...pair,weight:.5}]),limit=twistLimit[root.replace(/_[lr]$/,'')]
      angle=twistAbout(mul(seen,transpose(plain)),upper)*Math.min(1,bend*1.5)
      angle=Math.max(-limit,Math.min(limit,angle))
    }
    W[root]=mul(about(upper,angle),plain)
    W[hinge]=follow(W[root],[{to:lower,from:rest(hinge,end)},...add])
  }
  for(const s of ['_l','_r']){
    W['clavicle'+s]=chest
    if(has('lowerarm'+s,'hand'+s)){
      limb(chest,'upperarm'+s,'lowerarm'+s,'hand'+s)
      const knuckles=[]
      if(has('middle_01'+s))knuckles.push({to:want('hand'+s,'middle_01'+s),from:rest('hand'+s,'middle_01'+s)})
      if(has('index_01'+s,'pinky_01'+s))knuckles.push({to:want('pinky_01'+s,'index_01'+s),from:rest('pinky_01'+s,'index_01'+s),weight:.7})
      if(knuckles.length){
        const hand=follow(W['lowerarm'+s],knuckles)
        // The forearm carries a turn of the palm. Take the twist about the bone out of
        // the wrist and give it to the forearm; its direction does not change.
        const along=want('lowerarm'+s,'hand'+s),relative=mul(hand,transpose(W['lowerarm'+s]))
        let angle=twistAbout(relative,along),held=hand
        // A palm read from behind arrives half a turn away. Take the reading an arm can make.
        if(Math.abs(angle)>105*degrees){
          const back=want('hand'+s,'middle_01'+s)
          held=mul(about(back,Math.PI),hand)
          angle=twistAbout(mul(held,transpose(W['lowerarm'+s])),along)
        }
        const kept=Math.max(-twistLimit.hand,Math.min(twistLimit.hand,angle))
        if(kept!==angle)held=mul(about(along,kept-angle),held)
        W['lowerarm'+s]=mul(about(along,kept),W['lowerarm'+s])
        W['hand'+s]=held
      }
    }
  }
  const length=(a,b)=>norm(sub(bones.at(a),bones.at(b)))
  const ankles={}
  for(const s of ['_l','_r'])if(has('calf'+s,'foot'+s)){
    const hip=turn(W.pelvis,sub(bones.at('thigh'+s),bones.at('pelvis')))
    ankles[s]={hip,at:add(add(hip,want('thigh'+s,'calf'+s),length('thigh'+s,'calf'+s)),want('calf'+s,'foot'+s),length('calf'+s,'foot'+s))}
  }
  const level=levelFeet&&ankles._l&&ankles._r?(ankles._l.at[1]+ankles._r.at[1])/2:null
  for(const s of ['_l','_r'])if(ankles[s]){
    limb(W.pelvis,'thigh'+s,'calf'+s,'foot'+s,level===null?null:(upper,lower)=>{
      // Move the ankle to the shared height and close the leg again in its own plane.
      const {hip,at}=ankles[s],a=length('thigh'+s,'calf'+s),b=length('calf'+s,'foot'+s)
      const reach=sub([at[0],level,at[2]],hip),d=Math.min(a+b-1e-4,norm(reach)),line=unit(reach)
      let out=add(upper,line,-dot(upper,line))
      out=unit(norm(out)>1e-3?out:[0,0,1])
      const along=(a*a-b*b+d*d)/(2*d),knee=add(line.map(v=>v*along),out,Math.sqrt(Math.max(0,a*a-along*along)))
      return [unit(knee),unit(sub(line.map(v=>v*d),knee))]
    })
    if(has('ball'+s)){
      const to=want('foot'+s,'ball'+s),from=rest('foot'+s,'ball'+s)
      // A sole on the floor keeps its rest slope and takes only the heading.
      if(level!==null){const flat=unit([to[0],0,to[2]]),run=Math.hypot(from[0],from[2]);to.splice(0,3,flat[0]*run,from[1],flat[2]*run)}
      W['foot'+s]=follow(W['calf'+s],[{to,from}])
    }
  }

  // Local turns: what each joint adds after its parent, in its own rest frame.
  const turns={},world={}
  bones.names.forEach((name,i)=>{
    const p=bones.parentOf(i),carried=p<0?[1,0,0,0,1,0,0,0,1]:world[bones.names[p]]
    world[name]=W[name]??carried
    if(!W[name])return
    const q=quaternionOf(mul(mul(transpose(bones.frame[i]),mul(transpose(carried),world[name])),bones.frame[i]))
    if(q[3]<1-1e-9)turns[name]=q.map(v=>Math.round(v*1e6)/1e6)
  })
  const posed=bones.forward(turns),errors={}
  const measure=(a,b)=>{if(has(a,b))errors[a+'>'+b]=Math.acos(Math.max(-1,Math.min(1,dot(unit(sub(posed.at(b),posed.at(a))),want(a,b)))))*180/Math.PI}
  if(!upper)measure('thigh_r','thigh_l')
  measure('upperarm_r','upperarm_l')
  for(const s of ['_l','_r'])for(const [a,b] of [['upperarm','lowerarm'],['lowerarm','hand'],['hand','middle_01'],['thigh','calf'],['calf','foot'],['foot','ball']])measure(a+s,b+s)
  const list=Object.values(errors)
  return {turns,errors,at:posed.at,chest,head,world,mean:list.reduce((s,v)=>s+v,0)/list.length,max:Math.max(...list)}
}

// Points read by hand from a front and a side picture, each in its own pixels. The side
// picture shows the figure's left side, facing image left.
export function combine(front,side){
  const points={}
  for(const name of Object.keys(front))if(side[name])points[name]=[front[name][0],-(front[name][1]+side[name][1])/2,-side[name][0]]
  return points
}
