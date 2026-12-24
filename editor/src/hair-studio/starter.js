// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair meshes for somebody who has none: closed locks combed over the scalp.
import {hairline} from '../portrait/scalp.js'
import {smooth} from '../portrait/surface.js'

const {sin,cos,PI,hypot,min,max,sign,sqrt,asin,atan2}=Math
// Half axes of the scalp, in metres from the center of the head.
const head=[.09,.111,.105]
const rings=28,sides=8
export const starters={
  short:{label:'Short',length:.075,locks:320,width:.0095,lift:.006,wave:0},
  bob:{label:'Bob',length:.19,locks:260,width:.0115,lift:.007,wave:.0015},
  waves:{label:'Long waves',length:.42,locks:260,width:.012,lift:.009,wave:.015},
  beard:{label:'Beard',facial:true}
}
// The scalp stops at the hairline. Only its upper part carries roots.
function roots(count){
  const list=[],golden=PI*(3-sqrt(5))
  for(let i=0;list.length<count;i++){
    const total=count*2.1,y=1-(i+.5)*2/total
    if(y<-1)break
    const r=sqrt(1-y*y),x=r*sin(golden*i),z=r*cos(golden*i)
    if(asin(y)>hairline(atan2(x,z),false))list.push([x,y,z])
  }
  return list
}
function comb(root,i,style){
  const lift=style.lift*(.55+.9*((i*.618)%1)),axes=head.map(v=>v+lift)
  const p=root.map((v,d)=>v*(head[d]+.002)),line=[],step=style.length*(.86+.14*sin(i*7.3))/(rings-1)
  const side=sign(p[0]-.012)||1
  for(let j=0;j<rings;j++){
    const t=j/(rings-1),roll=style.wave*sin(t*style.length*42+atan2(p[0],p[2])*2)*smooth(.15,.5,t)
    line.push([p[0]+roll*cos(i),p[1],p[2]+roll*sin(i)])
    // Fall under gravity, parted at the front so that the face stays clear.
    const front=smooth(.01,.08,p[2]),v=[side*(.25+1.1*front),-1,-.5*front-.1]
    const n=p.map((x,d)=>x/axes[d]**2),l=hypot(...n)
    const inside=hypot(...p.map((x,d)=>x/axes[d]))
    const facing=(v[0]*n[0]+v[1]*n[1]+v[2]*n[2])/l
    if(p[1]>-.02)for(let d=0;d<3;d++)v[d]-=facing*n[d]/l
    else{v[0]=0;v[2]=0}
    const speed=hypot(...v)
    for(let d=0;d<3;d++)p[d]+=v[d]/speed*step
    const now=hypot(...p.map((x,d)=>x/axes[d]))
    if(p[1]>-.02&&(now<1||inside>.999))for(let d=0;d<3;d++)p[d]*=1+(1/now-1)*min(1,.25+t*4)
  }
  return line
}
const unit=v=>{const l=hypot(...v)||1;return v.map(x=>x/l)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
// Half axes of the face and its center, by height above the head center.
const face=[[-.11,.045,.072,-.001],[-.1,.044,.086,.011],[-.09,.052,.093,.01],[-.068,.062,.099,.001],[-.04,.07,.102,-.004],[0,.074,.102,-.006]]
function faceAt(y){
  let i=0
  while(i<face.length-2&&face[i+1][0]<y)i++
  const [a,b]=[face[i],face[i+1]],t=min(1,max(0,(y-a[0])/(b[0]-a[0])))
  return [1,2,3].map(d=>a[d]+(b[d]-a[d])*t)
}
// One open sheet around the jaw, highest above the skin at the chin. The solver
// roots a beard under such a sheet. In a closed shell it leaves the chin bare.
function beard(positions,indices){
  const cols=49,rows=15
  for(let j=0;j<rows;j++)for(let i=0;i<cols;i++){
    const u=2*i/(cols-1)-1,v=j/(rows-1),angle=u*1.4,k=j*cols+i
    const top=-.058+.046*u*u,y=top+(-.106-top)*v
    const [x,z,middle]=faceAt(y),edge=sqrt(max(0,1-u**4))*sin(PI*(.12+.76*v))
    const out=.002+edge*(.004+.009*v)
    positions.push((x+out)*sin(angle),y-.006*v*edge,middle+(z+out)*cos(angle))
    if(j<rows-1&&i<cols-1)indices.push(k,k+cols,k+1,k+1,k+cols,k+cols+1)
  }
}
export function starter(name){
  const style=starters[name]
  if(!style)throw Error('Choose a starting shape.')
  const positions=[],indices=[]
  if(style.facial)beard(positions,indices)
  else locks(style,positions,indices)
  const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity]
  positions.forEach((v,i)=>{lo[i%3]=min(lo[i%3],v);hi[i%3]=max(hi[i%3],v)})
  // Undo the automatic size and centering, so that a starter lands where it was modelled.
  const mm=v=>Math.round(1000*v)
  const fit={scale:Math.round((hi[0]-lo[0])/.22*100),x:mm((lo[0]+hi[0])/2),y:mm(hi[1]+1.61-1.737),z:mm((lo[2]+hi[2])/2+.01)}
  if(style.facial)fit.facial=true
  return {positions:new Float32Array(positions),indices:new Uint32Array(indices),fit}
}
function locks(style,positions,indices){
  for(const [i,root] of roots(style.locks).entries()){
    const line=comb(root,i,style),first=positions.length/3
    line.forEach((p,j)=>{
      const a=line[max(0,j-1)],b=line[min(rings-1,j+1)],along=unit(b.map((x,d)=>x-a[d]))
      const across=unit(cross(along,unit([p[0],p[1]>0?p[1]:0,p[2]]))),up=cross(across,along)
      const t=j/(rings-1),taper=(.55+.45*smooth(0,.12,t))*sqrt(max(.03,1-t**6))
      for(let k=0;k<sides;k++){
        const w=style.width*cos(k*2*PI/sides)*taper,h=.0038*sin(k*2*PI/sides)*taper
        positions.push(...p.map((x,d)=>x+across[d]*w+up[d]*h))
      }
      if(j)for(let k=0;k<sides;k++){
        const q=first+(j-1)*sides+k,r=first+(j-1)*sides+(k+1)%sides
        indices.push(q,q+sides,r,r,q+sides,r+sides)
      }
    })
    const last=first+(rings-1)*sides
    for(let k=2;k<sides;k++)indices.push(first,first+k-1,first+k,last,last+k,last+k-1)
  }
}
