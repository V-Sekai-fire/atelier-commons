// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair meshes for somebody who has none: closed locks combed over the scalp.
import {hairline} from '../portrait/scalp.js'
import {smooth} from '../portrait/surface.js'

const {sin,cos,PI,hypot,min,max,sign,sqrt,asin,atan2,abs}=Math
const rings=28,sides=8
export const starters={
  short:{label:'Short',length:.075,cut:-1,locks:320,width:.0095,lift:.006,wave:0},
  bob:{label:'Bob',length:.3,cut:-.105,locks:260,width:.0115,lift:.007,wave:.0015},
  waves:{label:'Long waves',length:.42,cut:-.3,locks:260,width:.012,lift:.009,wave:.015},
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
  // Close locks around the crown, where hair leaves in every direction.
  for(let i=0;i<72;i++){
    const r=.28*sqrt((i+.3)/72),x=r*cos(golden*i),y=r*sin(golden*i)
    list.push(unit(crown.map((v,d)=>v+(d===0?x:d===1?-y*crown[2]:y*crown[1]))))
  }
  return list
}
const unit=v=>{const l=hypot(...v)||1;return v.map(x=>x/l)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
// Hair turns out from the crown and falls. Over the forehead it ends in a fringe
// above the brows, and beside the face it hangs clear of the eyes.
const crown=[0,sin(1.2),-cos(1.2)]
function comb(root,i,style,radius){
  const lift=style.lift*(.55+.9*((i*.618)%1)),length=style.length*(.86+.14*sin(i*7.3)),fine=96
  let p=root.map(v=>v*.05)
  const path=[],on=h=>{
    const r=hypot(...p),e=asin(p[1]/r),skin=.001*radius(atan2(p[0],p[2]),e)+h
    if(e>-.2||r<skin)p=p.map(x=>x/r*skin)
  }
  for(let j=0;j<=fine;j++){
    const t=j/fine,h=.002+lift*smooth(0,.3,t)
    on(h)
    const n=unit(p),e=asin(n[1]),angle=abs(atan2(p[0],p[2]))
    if(j>8&&p[1]<style.cut)break
    if(j>8&&e<.2-1.5*smooth(.62,1,angle))break
    path.push(p.slice())
    // Away from the crown with a slight turn, and straight down lower on the head.
    const c=n[0]*crown[0]+n[1]*crown[1]+n[2]*crown[2],turn=cross(n,crown)
    const away=unit(n.map((x,d)=>x*c-crown[d]+.35*turn[d])),fall=smooth(.5,-.1,e)
    const v=unit(e<-.2?[0,-1,0]:away.map((x,d)=>x*(1-fall)+fall*(d===1?-1:0)))
    p=p.map((x,d)=>x+v[d]*length/fine)
  }
  const last=path.length-1
  return Array.from({length:rings},(_,j)=>{
    const f=j/(rings-1)*last,k=min(last-1,Math.floor(f)),t=j/(rings-1)
    const q=path[k].map((x,d)=>x+(path[k+1][d]-x)*(f-k))
    const roll=style.wave*sin(t*length*42+atan2(q[0],q[2])*2)*smooth(.02,-.06,q[1])
    return [q[0]+roll*cos(i),q[1],q[2]+roll*sin(i)]
  })
}
// The beard is one open sheet around the mouth, from under the nose over the jaw
// to the end of the sideburns. The solver keeps a hole of that shape clear. Each
// row is a place at its inner edge and one at its outer edge, from the middle of
// the upper lip to the middle of the chin: angles round from the front and up
// from the center, on the skin of the template head.
const edges=[
  [0,-.465,0,-.41],[.08,-.47,.1,-.41],[.16,-.495,.25,-.43],[.235,-.54,.48,-.47],[.28,-.585,.8,-.34],[.297,-.62,1.13,.04],
  [.3,-.64,1.27,.04],[.29,-.66,1.26,-.45],[.27,-.675,1.16,-.7],[.23,-.685,.85,-.93],[.13,-.68,.42,-.96],[0,-.678,0,-.96]]
function beard(radius,positions,indices){
  const last=edges.length-1,fine=5,cols=2*last*fine,rows=17
  // The left half mirrors the right one.
  const at=i=>{
    const k=(i+2*last)%(2*last)
    return k>last?edges[2*last-k].map((v,d)=>d%2?v:-v):edges[k]
  }
  for(let j=0;j<rows;j++)for(let i=0;i<cols;i++){
    const f=Math.floor(i/fine),t=i/fine-f,v=j/(rows-1),k=j*cols
    const [a,b,c,d]=[-1,0,1,2].map(n=>at(f+n))
    const p=b.map((_,n)=>.5*(2*b[n]+(c[n]-a[n])*t+(2*a[n]-5*b[n]+4*c[n]-d[n])*t*t+(3*b[n]-a[n]-3*c[n]+d[n])*t**3))
    const angle=p[0]+(p[2]-p[0])*v,up=p[1]+(p[3]-p[1])*v
    const r=.001*radius(angle,up)+.002+.013*sin(PI*(.1+.8*v))
    positions.push(r*cos(up)*sin(angle),r*sin(up),r*cos(up)*cos(angle))
    const n=(i+1)%cols
    if(j<rows-1)indices.push(k+i,k+cols+i,k+n,k+n,k+cols+i,k+cols+n)
  }
}
// Shapes are modelled on the skin of the template head and carried from there onto
// the character. The scalp is under the ears. The cheeks are over the mouth.
export function starter(name,scalp,{radius,carry}){
  const style=starters[name]
  if(!style)throw Error('Choose a starting shape.')
  const modelled=[],indices=[]
  if(style.facial)beard(radius,modelled,indices)
  else locks(style,scalp,modelled,indices)
  const center=[0,1.61,.01]
  const positions=carry(Float32Array.from(modelled,(v,i)=>v+center[i%3])).map((v,i)=>v-center[i%3])
  const lo=[Infinity,Infinity,Infinity],hi=[-Infinity,-Infinity,-Infinity]
  positions.forEach((v,i)=>{lo[i%3]=min(lo[i%3],v);hi[i%3]=max(hi[i%3],v)})
  // Undo the automatic size and centering, so that a starter lands where it was modelled.
  const mm=v=>Math.round(1000*v)
  const fit={scale:Math.round((hi[0]-lo[0])/.22*100),x:mm((lo[0]+hi[0])/2),y:mm(hi[1]+1.61-1.737),z:mm((lo[2]+hi[2])/2+.01)}
  if(style.facial)fit.facial=true
  return {positions,indices:new Uint32Array(indices),fit}
}
function locks(style,radius,positions,indices){
  for(const [i,root] of roots(style.locks).entries()){
    const line=comb(root,i,style,radius),first=positions.length/3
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
