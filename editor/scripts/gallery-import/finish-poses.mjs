// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Second pass: turn the palms and pose the fingers from the hand readings, settle, and write
// the finished poses. Everything is matched on SO(3).
//   node scripts/gallery-import/finish-poses.mjs <work folder> <fitted.json> <hands.json> <output.json>
import {readFileSync,writeFileSync} from 'node:fs'
import {fitPose,skeleton,quaternionOf} from './pose-fit.mjs'
import {settle,skin} from './settle.mjs'
import {rotationStar} from './rotation-star.mjs'

const [work,fitted,handFile,out]=process.argv.slice(2),json=f=>JSON.parse(readFileSync(f))
const star=await rotationStar(work+'/tools/rotation-star.wasm'),bones=skeleton(json(work+'/report/rig.json'))
const rows=json(fitted),hands=json(handFile)
const sub=(a,b)=>a.map((v,i)=>v-b[i]),unit=a=>{const n=Math.hypot(...a)||1;return a.map(v=>v/n)}
const turn=(m,v)=>[0,1,2].map(r=>m[3*r]*v[0]+m[3*r+1]*v[1]+m[3*r+2]*v[2]),transpose=a=>[a[0],a[3],a[6],a[1],a[4],a[7],a[2],a[5],a[8]]
const mul=(a,b)=>[0,1,2].flatMap(r=>[0,1,2].map(c=>a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c]))
const fingers={thumb:[1,2,3,4],index:[5,6,7,8],middle:[9,10,11,12],ring:[13,14,15,16],pinky:[17,18,19,20]}
const rest=(a,b)=>unit(sub(bones.at(b),bones.at(a)))

// The best reading of one hand over the pictures. The model names hands as in a mirror, so a
// right hand should be called Left; when it is not, near and far were exchanged.
function best(list,side){
  let top=null
  for(const h of list){
    const wanted=side==='_r'?'Left':'Right',mirrored=h.label!==wanted
    const w=h.world,palm=Math.hypot(...sub(w[9],w[0])),size=Math.hypot(h.image[9][0]-h.image[0][0],h.image[9][1]-h.image[0][1])
    // A hand near the crop's middle and of the expected size.
    const off=Math.hypot(h.image[9][0]-.5,h.image[9][1]-.5)
    const score=h.score*(mirrored?.7:1)-Math.max(0,off-.18)*1.2-(size<.12||size>.6?.4:0)
    if(palm>0&&(!top||score>top.score))top={...h,score,mirrored}
  }
  return top&&top.score>.5?top:null
}
// Points in the figure's axes: y up, z to the viewer.
const camera=h=>h.world.map(([x,y,z])=>[x,-y,(h.mirrored?1:-1)*z])

function fingerTurns(points,side){
  // Bring the read hand into the rest hand's axes, so the palm's own direction does not matter.
  const R=star.match([{to:unit(sub(points[9],points[0])),from:rest('hand'+side,'middle_01'+side)},{to:unit(sub(points[5],points[17])),from:rest('pinky_01'+side,'index_01'+side),weight:.8}])
  const local=points.map(p=>turn(transpose(R),sub(p,points[0]))),turns={}
  for(const [name,list] of Object.entries(fingers)){
    let carried=[1,0,0,0,1,0,0,0,1]
    const joints=[1,2,3].map(k=>name+'_0'+k+side)
    joints.forEach((joint,k)=>{
      const i=bones.index[joint],to=unit(sub(local[list[k+1]],local[list[k]]))
      const from=turn(carried,k<2?rest(joint,joints[k+1]):rest(joints[1],joint))
      // A finger bone bends at most about 100 degrees on the one before it.
      const cos=to[0]*from[0]+to[1]*from[1]+to[2]*from[2],limit=name==='thumb'?1:1.75,angle=Math.acos(Math.max(-1,Math.min(1,cos)))
      let step=star.match([{to,from}])
      if(angle>limit){const q=quaternionOf(step),s=Math.sin(limit/2)/Math.sin(angle/2);const v=q.slice(0,3).map(x=>x*s),w=Math.cos(limit/2);step=matrix([...v,w])}
      const world=mul(step,carried),q=quaternionOf(mul(mul(transpose(bones.frame[i]),mul(transpose(carried),world)),bones.frame[i]))
      if(q[3]<1-1e-7)turns[joint]=q.map(v=>Math.round(v*1e6)/1e6)
      carried=world
    })
  }
  return turns
}
function matrix([x,y,z,w]){return [1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w),2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w),2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]}
// A hand at rest: the editor's own relaxed curl, about each finger joint's hinge.
const curl={pinky:[12,20,4],ring:[18,25,5],middle:[15,20,4],index:[10,15,3]}
function relaxed(side,amount=.6){
  return Object.fromEntries(Object.entries(curl).flatMap(([n,list])=>list.map((d,k)=>{const a=-d*amount*Math.PI/360;return [n+'_0'+(k+1)+side,[0,0,Math.sin(a),Math.cos(a)].map(v=>Math.round(v*1e6)/1e6)]})))
}

const done={},tally={read:0,rest:0,flat:0}
for(const [id,row] of Object.entries(rows)){
  const upper=id.startsWith('upper'),points=structuredClone(row.points),read={}
  for(const side of ['_l','_r']){
    const list=Object.entries(hands[id]??{}).flatMap(([view,l])=>l.filter(h=>h.side===side).map(h=>({...h,view}))),h=best(list,side)
    if(!h)continue
    read[side]=h
    // The hand model sees the palm better than the body model does. Turn it to the figure's axes.
    const k=row.views.indexOf(h.view)
    if(h.score>.8&&k>=0){
      const p=camera(h).map(v=>turn(transpose(row.cameras[k]),v)),wrist=points['hand'+side],size=Math.hypot(...sub(points['middle_01'+side],wrist))/Math.hypot(...sub(p[9],p[0]))
      for(const [name,i] of [['index_01',5],['middle_01',9],['pinky_01',17]])points[name+side]=wrist.map((v,j)=>v+(p[i][j]-p[0][j])*size)
    }
  }
  const raw=fitPose(star,bones,points,{upper,headTurn:row.head}),fit=upper?raw:settle(star,bones,raw,row.kind)
  const turns={...fit.turns}
  for(const side of ['_l','_r']){
    const flat=fit.flat?.includes(side),h=read[side]
    if(flat)tally.flat++
    else if(h)tally.read++
    else tally.rest++
    Object.assign(turns,flat?{}:h?fingerTurns(camera(h),side):relaxed(side))
  }
  done[id]={...row,turns,tilt:fit.tilt??0,moved:fit.moved??0,hands:Object.fromEntries(['_l','_r'].map(s=>[s,fit.flat?.includes(s)?'flat':read[s]?+read[s].score.toFixed(2):'rest']))}
}
writeFileSync(out,JSON.stringify(done))
console.log(Object.keys(done).length+' poses; hands read '+tally.read+', flat on the floor '+tally.flat+', at rest '+tally.rest)
