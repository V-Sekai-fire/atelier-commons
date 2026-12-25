// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Rest a fitted pose on the floor the way its kind of pose rests, then close the limbs onto
// it. A small move that a viewer would not notice is preferred to a figure that floats.
import {fitPose} from './pose-fit.mjs'

const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const turn=(m,v)=>[0,1,2].map(r=>m[3*r]*v[0]+m[3*r+1]*v[1]+m[3*r+2]*v[2])
// Flesh between a joint and the floor, in metres on the Atelier body.
export const skin={thigh:.105,calf:.055,foot:.075,ball:.02,hand:.035,lowerarm:.045,upperarm:.075,head:.1,spine_04:.12}
const two=n=>[n+'_l',n+'_r']
const both={stand:two('foot'),squat:two('ball'),sit:two('thigh'),kneel:two('calf'),lie:[...two('thigh'),...two('upperarm')]}

export function restKind(category,name=''){
  if(/跪/.test(name))return /单膝/.test(name)?'half':'kneel'
  if(/四肢着地|四つん/.test(name+category))return 'crawl'
  if(/卧|躺|趴/.test(name))return 'lie'
  if(/蹲/.test(name+category))return 'squat'
  if(/站|前倾|后仰/.test(name)&&!/坐/.test(name))return 'stand'
  if(/坐/.test(name+category))return 'sit'
  if(/跪/.test(category))return 'kneel'
  if(/卧|躺|趴/.test(category))return 'lie'
  return 'stand'
}

export function settle(star,bones,fit,kind,hold=.2){
  const names=[...two('thigh'),...two('calf'),...two('foot'),...two('ball'),...two('hand'),...two('lowerarm'),...two('upperarm'),'head']
  const radius=n=>skin[n.replace(/_[lr]$/,'')]
  const p=Object.fromEntries(names.map(n=>[n,fit.at(n)])),pelvis=fit.at('pelvis')
  const mean=list=>list[0].map((_,k)=>list.reduce((s,v)=>s+v[k],0)/list.length)
  const mass=mean([p.thigh_l,p.thigh_r,p.upperarm_l,p.upperarm_r,p.upperarm_l,p.upperarm_r,p.calf_l,p.calf_r,p.head])
  const height=(n,u)=>dot(p[n],u)-radius(n)
  let need=both[kind]??[]
  // One raised leg stands on the other. A half kneel rests on one knee and the other foot.
  if(kind==='stand'){const d=p.foot_l[1]-p.foot_r[1];if(Math.abs(d)>.16)need=[d<0?'foot_l':'foot_r']}
  if(kind==='half')need=p.calf_l[1]<p.calf_r[1]?['calf_l','ball_r']:['calf_r','ball_l']
  if(kind==='crawl')need=[...two('calf'),...two('hand')]
  const cost=u=>{
    const h=Object.fromEntries(names.map(n=>[n,height(n,u)])),floor=Math.min(...Object.values(h))
    let sum=0
    for(const n of need)sum+=Math.min(.09,(h[n]-floor)**2)*6
    // Whatever else already lies low belongs on the floor too.
    for(const n of ['foot_l','foot_r','hand_l','hand_r','calf_l','calf_r'])if(!need.includes(n)){const d=h[n]-floor;if(d<.16)sum+=.9*d*d}
    const low=names.filter(n=>h[n]-floor<.05).map(n=>p[n].map((v,k)=>v-u[k]*dot(p[n],u))),flat=mass.map((v,k)=>v-u[k]*dot(mass,u))
    // The weight should be over what carries it.
    if(low.length){const c=mean(low),reach=Math.max(.06,...low.map(q=>Math.hypot(...q.map((v,k)=>v-c[k]))));sum+=.35*Math.max(0,Math.hypot(...flat.map((v,k)=>v-c[k]))-reach)**2*4}
    return sum+hold*Math.acos(Math.min(1,u[1]))**2
  }
  let best=[0,1,0],value=cost(best),step=.5
  for(let n=0;n<9;n++,step*=.55){
    const from=best
    for(let i=0;i<24;i++){
      const a=i*Math.PI/12
      for(const s of [step,step/2]){
        const u=[from[0]+s*Math.cos(a),from[1],from[2]+s*Math.sin(a)],l=Math.hypot(...u),v=u.map(x=>x/l),c=cost(v)
        if(c<value&&v[1]>.6){best=v;value=c}
      }
    }
  }
  const R=star.match([{to:[0,1,0],from:best}]),q=Object.fromEntries(names.map(n=>[n,turn(R,p[n].map((v,k)=>v-pelvis[k]))]))
  const floor=Math.min(...need.map(n=>q[n][1]-radius(n)),...names.map(n=>q[n][1]-radius(n)))
  // Put the ends that should touch on the floor. Feet and hands follow with bent limbs.
  let moved=0
  const drop=(end,limit)=>{
    const gap=q[end][1]-radius(end.replace('ball','foot'))-floor
    if(gap>.004&&gap<limit){q[end][1]-=gap;moved=Math.max(moved,gap)}
  }
  for(const s of ['_l','_r']){
    const foot='foot'+s,carries=need.includes(foot)||need.includes('ball'+s),before=q[foot][1]
    drop(foot,carries?.3:.12)
    q['ball'+s]=q['ball'+s].map((v,k)=>k===1?v+q[foot][1]-before:v)
    // The sole or the toes, whichever is lower, ends on the floor and never below it.
    if(q['ball'+s][1]-skin.ball<floor)q['ball'+s][1]=floor+skin.ball
    if(kind==='stand'&&carries&&q[foot][1]-floor<.1)q['ball'+s][1]=floor+skin.ball
    drop('hand'+s,kind==='stand'?.05:.12)
  }
  const points={...q}
  for(const n of ['middle_01','index_01','pinky_01','lowerarm'])for(const s of ['_l','_r']){
    const at=turn(R,fit.at(n+s).map((v,k)=>v-pelvis[k])),wrist=turn(R,fit.at('hand'+s).map((v,k)=>v-pelvis[k]))
    points[n+s]=n==='lowerarm'?at:at.map((v,k)=>v+q['hand'+s][k]-wrist[k])
  }
  // A hand that carries weight lies flat, with the fingers along the floor.
  const flat=[]
  for(const s of ['_l','_r'])if(q['hand'+s][1]-floor<.075&&points['hand'+s][1]<points['upperarm'+s][1]-.2){
    flat.push(s)
    q['hand'+s][1]=points['hand'+s][1]=floor+.045
    const w=points['hand'+s],m=points['middle_01'+s],size=Math.hypot(...m.map((v,k)=>v-w[k]))
    let out=[m[0]-w[0],0,m[2]-w[2]],l=Math.hypot(...out)
    if(l<.25*size){const e=points['lowerarm'+s];out=[w[0]-e[0],0,w[2]-e[2]];l=Math.hypot(...out)||1}
    out=out.map(v=>v/l)
    const across=[out[2],0,-out[0]],sign=s==='_l'?1:-1
    // Palm down: the index finger is on the thumb's side.
    points['middle_01'+s]=[w[0]+out[0]*size*.97,floor+.022,w[2]+out[2]*size*.97]
    points['index_01'+s]=points['middle_01'+s].map((v,k)=>v+across[k]*-sign*.024)
    points['pinky_01'+s]=points['middle_01'+s].map((v,k)=>v+across[k]*sign*.045)
  }
  // Close each limb again: the middle joint stays in the limb's own plane.
  const length=(a,b)=>Math.hypot(...bones.at(a).map((v,k)=>v-bones.at(b)[k]))
  for(const s of ['_l','_r'])for(const [root,mid,end] of [['thigh','calf','foot'],['upperarm','lowerarm','hand']].map(l=>l.map(n=>n+s))){
    const a=length(root,mid),b=length(mid,end),line=points[end].map((v,k)=>v-points[root][k]),far=Math.hypot(...line),d=Math.min(a+b-1e-4,Math.max(Math.abs(a-b)+1e-4,far)),u=line.map(v=>v/far)
    const side=points[mid].map((v,k)=>v-points[root][k]),along=dot(side,u),out=side.map((v,k)=>v-u[k]*along),l=Math.hypot(...out)||1
    const x=(a*a-b*b+d*d)/(2*d),y=Math.sqrt(Math.max(0,a*a-x*x))
    points[mid]=points[root].map((v,k)=>v+u[k]*x+out[k]/l*y)
    points[end]=points[root].map((v,k)=>v+u[k]*d)
  }
  points.neck_01=turn(R,fit.at('neck_01').map((v,k)=>v-pelvis[k]))
  const times=(a,b)=>[0,1,2].flatMap(r=>[0,1,2].map(c=>a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c]))
  const result=fitPose(star,bones,points,{headTurn:times(R,fit.head)})
  return {...result,tilt:Math.acos(Math.min(1,best[1]))*180/Math.PI,moved,kind,flat}
}
