// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {seat} from '../../src/hair-studio/seat.js'
import {skinFollow} from '../../src/hair-studio/skin-follow.js'
import {starter,starters} from '../../src/hair-studio/starter.js'
import {scalpRadius} from '../../src/portrait/scalp.js'
import {projector} from '../../src/portrait/attachment.js'
import {smooth} from '../../src/portrait/surface.js'
import {children,settings,style} from '../../src/hair-studio/curves.js'
import {groupFibers} from '../../src/hair-studio/flow.js'
import {Euler,Matrix4} from 'three'
import {rootHold} from '../../src/hair-studio/flow.js'
import {scalpField} from '../../src/hair-studio/scalp-field.js'
import {lockInput} from '../../src/hair-studio/locks/session.js'
import {buildLocks} from '../../src/hair-studio/locks/build.js'
import {createLiveLocks} from '../../src/hair-studio/locks/live.js'
import {madeHead} from './truth/head.mjs'

const template=madeHead(),wide=madeHead({jaw:.25}),scalp=scalpRadius(template)
const center=[0,1.61,.01],stations=24
const absolute=positions=>positions.map((v,i)=>v+center[i%3])
// The least height of points over the outside of a head, in millimetres, for those above a height.
function least(points,head,above=1.5){
  const skin=new Float32Array(points.length)
  projector(head,true,true,true)(points)(skin)
  let low=Infinity
  for(let i=0;i<points.length;i+=3)if(points[i+1]>above){
    const from=p=>Math.hypot(...center.map((c,d)=>p[i+d]-c))
    low=Math.min(low,1000*(from(points)-from(skin)))
  }
  return low
}
for(const name of Object.keys(starters))test('the '+name+' shape lies over a wider jaw than it was modelled on',()=>{
  const on=head=>absolute(starter(name,scalp,seat(template,head,starters[name].facial)).positions)
  const worn=on(wide),left=on(template)
  // Under the ears hair hangs free, and only strands are kept out of the neck.
  const above=starters[name].facial?1.5:1.6
  assert(least(worn,wide,above)>-6,'inside the skin by '+least(worn,wide,above)+' mm')
  if(starters[name].facial){
    assert(least(worn,wide)>1)
    // The same sheet left where the template has its jaw is inside this one.
    assert(least(left,wide)<-1,'the control must fail: '+least(left,wide))
  }
})

// Does a line from the center of the head through the mouth meet the sheet?
function overMouth({positions:p,indices},angle,up){
  const ray=[Math.cos(up)*Math.sin(angle),Math.sin(up),Math.cos(up)*Math.cos(angle)]
  const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
  for(let i=0;i<indices.length;i+=3){
    const [a,b,c]=[0,1,2].map(k=>p.subarray(3*indices[i+k],3*indices[i+k]+3))
    const s=[dot(ray,cross(a,b)),dot(ray,cross(b,c)),dot(ray,cross(c,a))]
    if((s.every(v=>v>=0)||s.every(v=>v<=0))&&dot(ray,a)>0)return true
  }
  return false
}
test('the beard leaves the lips free and joins the sideburns',()=>{
  const beard=starter('beard',scalp,seat(template,template,true))
  for(const [angle,up] of [[0,-.51],[0,-.57],[0,-.62],[.13,-.535],[.13,-.62],[-.24,-.6],[.24,-.6]])
    assert(!overMouth(beard,angle,up),'hair over the lips at '+angle+', '+up)
  for(const [angle,up] of [[0,-.44],[0,-.75],[0,-.9],[.5,-.8],[-.9,-.7],[1.15,-.3],[-1.2,-.05]])
    assert(overMouth(beard,angle,up),'no beard at '+angle+', '+up)
  // A sheet that closes the hole must be found.
  const rim=[0,110/2]
  const closed={...beard,indices:Uint32Array.from([...beard.indices,rim[0],20,rim[1],rim[0],rim[1],90])}
  assert(overMouth(closed,0,-.57))
})

test('settled strands start on the skin and stay out of it on another head',()=>{
  const {settle}=seat(template,wide,true),paths=[]
  // Strands that start 3 mm over the jaw and dive 5 mm under the skin.
  const find=projector(wide,true,true,true),directions=[]
  for(const angle of [-.9,-.4,.1,.6,1])for(const up of [-.75,-.6,-.4])for(let j=0;j<stations;j++){
    const e=up-.004*j,r=.1
    directions.push(r*Math.cos(e)*Math.sin(angle),1.61+r*Math.sin(e),.01+r*Math.cos(e)*Math.cos(angle))
  }
  const skin=new Float32Array(directions.length)
  find(Float32Array.from(directions))(skin)
  for(let i=0;i<skin.length;i+=3){
    const p=center.map((c,d)=>skin[i+d]-c),r=Math.hypot(...p),off=i/3%stations?-.005:.003
    paths.push(...p.map((v,d)=>center[d]+v*(r+off)/r))
  }
  const curves={src:Float32Array.from(paths),fibers:Float32Array.from(paths)}
  assert(least(curves.fibers,wide)<-4)
  settle(curves)
  // What the studio draws: each root moved to the character, and the strand with it.
  const n=curves.fibers.length/3/stations,roots=new Float32Array(3*n),moved=new Float32Array(3*n),drawn=curves.fibers.slice()
  for(let i=0;i<n;i++)roots.set(drawn.subarray(72*i,72*i+3),3*i)
  projector(template,true,true,true)(roots)(moved,wide)
  for(let i=0;i<n;i++)for(let j=0;j<stations;j++)for(let d=0;d<3;d++)
    drawn[72*i+3*j+d]+=(moved[3*i+d]-roots[3*i+d])*(1-smooth(0,.29,j/23))
  assert(least(drawn,wide)>-.05,'inside the skin by '+least(drawn,wide)+' mm')
  assert.deepEqual(curves.src,curves.fibers)
})

test('a strand of a beard goes with the jaw and not with the skull',()=>{
  const open=madeHead({open:.35}),guides=[],roots=[],ids=[]
  for(const angle of [-.8,-.3,0,.3,.8])for(const up of [-.95,-.8,-.65]){
    const p=center.map((c,d)=>c+.1*[Math.cos(up)*Math.sin(angle),Math.sin(up),Math.cos(up)*Math.cos(angle)][d])
    ids.push(ids.length)
    roots.push(...p)
    for(let j=0;j<stations;j++)guides.push(...p)
  }
  const data=skinFollow(template,Float32Array.from(roots),Float32Array.from(guides),Uint16Array.from(ids),template)(open)
  const at=new Float32Array(roots.length),shut=new Float32Array(roots.length),bind=projector(template,true,true,true)(Float32Array.from(roots))
  bind(shut,template);bind(at,open)
  const far=pick=>{
    let most=0
    for(let i=0;i<at.length;i+=3)most=Math.max(most,1000*Math.hypot(...[0,1,2].map(d=>pick(i+d)-at[i+d])))
    return most
  }
  assert(far(i=>data[12*Math.floor(i/3)+4+i%3])<.01)
  // Hair that keeps to the skull is left behind.
  assert(far(i=>shut[i])>10,'the control must fail: '+far(i=>shut[i]))
  // The chin has turned as far as the jaw, about the line through the ears.
  const chin=3*(3*2),q=[...data.subarray(12*6+8,12*6+12)]
  assert(chin>0&&Math.abs(2*Math.acos(Math.min(1,Math.abs(q[3])))-.35)<.06,'turned by '+2*Math.acos(Math.abs(q[3])))
})

test('facial hair is rooted on the cheek and not on the wall of the mouth',()=>{
  const p=Float32Array.from([.04,1.61-.055,.01+.075]),out=new Float32Array(3)
  const distance=()=>Math.hypot(...center.map((c,d)=>out[d]-c))
  projector(template,true,true,true)(p)(out)
  const cheek=distance()
  projector(template,true,true)(p)(out)
  assert(cheek-distance()>.01)
})

// Made strands in place of solved ones: roots over the crown that all lean their own way.
function solved(count){
  const paths=new Float32Array(72*count),golden=Math.PI*(3-Math.sqrt(5))
  for(let i=0;i<count;i++){
    const y=1-(i+.5)/count,r=Math.sqrt(1-y*y),lean=i*i*.7,p=[r*Math.sin(golden*i),y,r*Math.cos(golden*i)]
    for(let j=0;j<stations;j++)[Math.cos(lean),0,Math.sin(lean)].forEach((v,d)=>paths[72*i+3*j+d]=center[d]+p[d]*.12+.004*j*v)
  }
  return {src:paths.slice(0,72),fibers:paths,renderLockId:Int32Array.from({length:count},(_,i)=>i%7)}
}
const wear=(name,head,count=4000,fitted)=>{
  const place=seat(template,head,!!starters[name].facial),{dress}=starter(name,scalp,place),curves=solved(count)
  place.settle(curves,{...dress,fitted:fitted?.(dress.mesh)})
  return curves
}
// How alike strands leave their roots within 12 mm of each other, near the crown.
function agreement(fibers){
  const cells=new Map()
  for(let i=0;i<fibers.length;i+=72){
    const p=[0,1,2].map(d=>fibers[i+d]-center[d])
    if(p[1]<.085)continue
    const way=[0,1,2].map(d=>fibers[i+15+d]-fibers[i+d]),l=Math.hypot(...way),key=p.map(v=>Math.floor(v/.012)).join()
    const sum=cells.get(key)??[0,0,0,0]
    way.forEach((v,d)=>sum[d]+=v/l);sum[3]++;cells.set(key,sum)
  }
  let along=0,all=0
  for(const c of cells.values())if(c[3]>2){along+=Math.hypot(c[0],c[1],c[2]);all+=c[3]}
  return along/all
}
test('hair at the crown lies one way and leaves no bare place',()=>{
  for(const name of ['short','bob','waves']){
    const {fibers,renderLockId}=wear(name,template)
    assert.equal(fibers.length,72*4000)
    assert.equal(renderLockId.length,4000)
    assert(agreement(fibers)>.9,name+' '+agreement(fibers))
    // Every place on the top of the head has a root close by.
    let widest=0
    for(let a=0;a<6.28;a+=.3)for(let r=0;r<.07;r+=.01){
      const x=r*Math.cos(a),z=r*Math.sin(a)
      let least=Infinity
      for(let i=0;i<fibers.length;i+=72)if(fibers[i+1]>1.65)least=Math.min(least,Math.hypot(fibers[i]-x,fibers[i+2]-.01-z))
      widest=Math.max(widest,least)
    }
    assert(widest<.006,name+' has a bare place '+widest)
  }
  assert(agreement(solved(4000).fibers)<.8,'the control must fail: '+agreement(solved(4000).fibers))
})
test('long waves sway together and a bob hangs straight',()=>{
  const sway=name=>{
    const {fibers}=wear(name,template),most=[]
    for(let i=0;i<fibers.length;i+=72){
      let far=0
      for(let j=12;j<21;j++)if(fibers[i+3*j+1]<1.56){
        const at=k=>[0,1,2].map(d=>fibers[i+3*k+d]),[a,b,c]=[at(j-2),at(j),at(j+2)]
        far=Math.max(far,Math.hypot(...b.map((v,d)=>v-(a[d]+c[d])/2)))
      }
      if(far)most.push(far)
    }
    return most.sort((a,b)=>a-b)[most.length>>1]
  }
  assert(sway('waves')>.004,'waves '+sway('waves'))
  assert(sway('bob')<.002,'bob '+sway('bob'))
})
test('strands go where the mesh was fitted',()=>{
  const lowest=curves=>{let y=Infinity;for(let k=1;k<curves.fibers.length;k+=3)y=Math.min(y,curves.fibers[k]);return y}
  const left=wear('bob',template,1000,mesh=>mesh.map((v,k)=>v+center[k%3]))
  const moved=wear('bob',template,1000,mesh=>mesh.map((v,k)=>v+center[k%3]-(k%3===1?.03:0)))
  assert(Math.abs(lowest(left)-lowest(wear('bob',template,1000)))<1e-4)
  assert(Math.abs(lowest(left)-lowest(moved)-.03)<.002)
})
// The studio's own locks and live solver, driven by the head as a clip drives it.
for(const kind of ['short','bob','waves'])test('the '+kind+' shape stays off the eyes when the head bows and turns',()=>{
  const count=6000,curves=groupFibers(absolute(starter(kind,scalp,seat(template,template,false)).dress.strands(count)))
  const base={...curves,cut:'custom'},guides=curves.src.length/72,roots=new Float32Array(3*guides)
  for(let i=0;i<guides;i++)roots.set(curves.src.subarray(72*i,72*i+3),3*i)
  const s={...settings('custom'),density:count,clump:0,frizz:2,length:100,hold:rootHold(curves.fibers)},styled=style(base,s,roots)
  const {rig}=buildLocks(lockInput(base,styled,children(base,styled,s,count))),locks=rig.parent.length,ease=t=>smooth(0,1,t)
  const motions={
    turn:t=>[80*ease(t/.5)-160*ease((t-.8)/.8)+80*ease((t-1.9)/.5),0],
    bow:t=>[60*Math.sin(2*Math.PI*(t-.5)*.7)*ease((t-.5)/.3)*(1-ease((t-2)/.4)),42*ease(t/.5)]
  }
  for(const [name,motion] of Object.entries(motions)){
    const live=createLiveLocks(rig,s,{scalp:scalpField(template,template)}),neck=[0,1.5,0]
    let most=0
    for(let frame=0;frame<=150;frame++){
      const [yaw,pitch]=motion(frame/60).map(v=>v*Math.PI/180)
      live.update(new Matrix4().makeTranslation(...neck).multiply(new Matrix4().makeRotationFromEuler(new Euler(pitch,yaw,0,'YXZ'))).multiply(new Matrix4().makeTranslation(...neck.map(v=>-v))),frame/60)
      const p=live.solver.positions
      let across=0
      for(let i=0;i<locks;i++){
        let hit=false
        for(let k=72*i;k<72*i+69&&!hit;k+=3)for(let n=0;n<4&&!hit;n++){
          const [x,y,z]=center.map((c,d)=>p[k+d]+(p[k+3+d]-p[k+d])*n/4-c)
          // The open eyes, 17 to 47 mm from the middle of the face.
          hit=z>.06&&Math.abs(x)>.017&&Math.abs(x)<.047&&y>-.008&&y<.004
        }
        if(hit)across++
      }
      most=Math.max(most,across/locks)
    }
    assert(most<=.005,name+': '+(100*most).toFixed(2)+'% of the locks cross the eyes')
  }
})
test('long waves cover the neck from the side, and few lie on the back',()=>{
  const p=starter('waves',scalp,seat(template,template,false)).dress.strands(6000),cell=.004
  // The neck in profile, from under the ear to the shoulder.
  const cols=25,rows=18,covered=new Uint8Array(cols*rows)
  let back=0
  for(let i=0;i<p.length;i+=72){
    const tip=i+69
    if(p[tip+1]<-.2&&p[tip+2]<0)back++
    for(let k=i;k<tip;k+=3)for(let n=0;n<8;n++){
      const [x,y,z]=[0,1,2].map(d=>p[k+d]+(p[k+3+d]-p[k+d])*n/8),c=Math.floor((z+.055)/cell),r=Math.floor((-.09-y)/cell)
      if(x>.03&&c>=0&&c<cols&&r>=0&&r<rows)covered[r*cols+c]=1
    }
  }
  const bare=1-covered.reduce((a,b)=>a+b,0)/covered.length
  assert(bare<.2,'bare neck '+bare)
  // Each of them ends inside the body when the head tilts back.
  assert(back/(p.length/72)<.25,'on the back '+back/(p.length/72))
})
test('a beard is full at the ear, the jaw and under the chin, and fades out',()=>{
  const {grow}=starter('beard',scalp,seat(template,template,true)).dress
  for(const [angle,up] of [[1.3,-.1],[1.3,-.4],[1.25,-.65],[-1.25,-.65],[0,-.97],[.4,-.97]])
    assert(grow(angle,up)>.75,'thin at '+angle+', '+up+': '+grow(angle,up))
  assert(grow(.1,-.44)>1.5)
  // The cheek, the eye, the ear and the neck stay bare, and hair thins towards them.
  for(const [angle,up] of [[.6,-.1],[.4,.1],[1.7,-.3],[0,-1.2]])assert.equal(grow(angle,up),0)
  assert(grow(.8,-.36)<.3&&grow(.8,-.36)>0)
})
test('no hair is rooted in skin that turns with the neck',()=>{
  // Measured on the moving body: below these elevations, by angle from the front,
  // skin leaves the head by more than .4 mm in a turn, a nod or a tilt.
  const line=[[0,-1.07],[.3,-1.06],[.6,-1],[.9,-.91],[1.2,-.83],[1.5,-.81],[1.8,-.66],[2.1,-.58],[2.4,-.49],[2.7,-.41],[2.9,-.36],[3.2,-.36]]
  const moving=(angle,up)=>{
    const a=Math.abs(angle),i=Math.max(1,line.findIndex(p=>p[0]>=a)),[b,c]=[line[i-1],line[i]]
    return up<b[1]+(c[1]-b[1])*(a-b[0])/(c[0]-b[0])
  }
  for(const kind of ['short','bob','waves']){
    const {strands}=starter(kind,scalp,seat(template,template,false)).dress,fibers=strands(3000)
    let low=0
    for(let i=0;i<fibers.length;i+=72){
      const [x,y,z]=[0,1,2].map(d=>fibers[i+d]),angle=Math.atan2(x,z),up=Math.asin(y/Math.hypot(x,y,z))
      if(moving(angle,up))low++
    }
    assert.equal(low,0,kind)
  }
  const {grow}=starter('beard',scalp,seat(template,template,true)).dress
  for(let angle=0;angle<1.7;angle+=.05)for(let up=-1.3;up<-.6;up+=.01)
    if(moving(angle,up))assert.equal(grow(angle,up),0,'beard at '+angle+', '+up)
})
test('short hair on the face keeps its shape in the studio',()=>{
  const count=600,paths=new Float32Array(72*count)
  for(let i=0;i<count;i++)for(let j=0;j<stations;j++){
    const angle=.8+.6*(i%30)/29,up=.1-.6*Math.floor(i/30)/19
    const e=up-.02*j,r=.1+.0002*j
    paths.set([r*Math.cos(e)*Math.sin(angle),1.61+r*Math.sin(e),.01+r*Math.cos(e)*Math.cos(angle)],72*i+3*j)
  }
  const curves=groupFibers(paths),groups=curves.src.length/72,roots=new Float32Array(3*groups)
  for(let i=0;i<groups;i++)roots.set(curves.src.subarray(72*i,72*i+3),3*i)
  const moved=facial=>{
    const s={...settings('custom'),density:count,clump:0,frizz:0,length:100,fit:{follow:true,facial}},base={...curves,cut:'custom'}
    const {out}=children(base,style(base,s,roots),s,count)
    return Math.max(...out.map((v,k)=>Math.abs(v-paths[k])))
  }
  assert(moved(true)<1e-5,'moved by '+moved(true))
  assert(moved(false)>.003,'the control must fail: '+moved(false))
})
