// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Strands from hair cards. A card is a curve with a width and a thickness at
// every point, so it says where a lock of hair goes without a mesh in between.
import {hairline} from '../portrait/scalp.js'
import {random,smooth} from '../portrait/surface.js'
import {N,stride} from './curves.js'
import {groupFibers} from './flow.js'

export const rings=64,total=20000,rooted=9000
const {min,max,hypot,atan2,asin,sin,cos,sqrt,floor,PI}=Math
const center=[0,1.61,.01]

// One card is `rings` diamonds of four corners: across the width at 0 and 2,
// through the thickness at 1 and 3. A place in it is u across and v through.
const at=(card,j,u,v,out)=>{
  const k=floor(j),w=j-k,a=12*min(k,rings-1),b=12*min(k+1,rings-1)
  for(let d=0;d<3;d++){
    const point=i=>(card[i+d]+card[i+6+d])/2+u*(card[i+d]-card[i+6+d])/2+v*(card[i+3+d]-card[i+9+d])/2
    out[d]=point(a)*(1-w)+point(b)*w
  }
  return out
}

// How far the neck reaches from the line x=0, z=0, by height and direction.
// The shoulders are not a neck: past `widest` a card may lie as it likes.
const low=1.45,high=1.585,rows=28,turns=72,widest=.13
export function neckRadius({anchor:p,triangles:f}){
  const table=new Float32Array(rows*turns)
  for(let row=0;row<rows;row++){
    const y=low+(high-low)*row/(rows-1)
    for(let t=0;t<f.length;t+=3){
      const cut=[]
      for(let e=0;e<3;e++){
        const a=3*f[t+e],b=3*f[t+(e+1)%3],da=p[a+1]-y,db=p[b+1]-y
        if(da*db<=0&&da!==db)cut.push([p[a]+(p[b]-p[a])*da/(da-db),p[a+2]+(p[b+2]-p[a+2])*da/(da-db)])
      }
      if(cut.length<2)continue
      const [[ax,az],[bx,bz]]=cut
      for(let i=0;i<=8;i++){
        const x=ax+(bx-ax)*i/8,z=az+(bz-az)*i/8,far=hypot(x,z)
        const k=row*turns+(floor((atan2(x,z)/(2*PI)+1)*turns)%turns)
        if(far<widest)table[k]=max(table[k],far)
      }
    }
  }
  return (x,y,z)=>{
    if(y<low||y>high)return 0
    const v=(y-low)/(high-low)*(rows-1),j=min(rows-2,floor(v)),u=(atan2(x,z)/(2*PI)+1)*turns-.5,i=floor(u)
    const at=(row,turn)=>table[row*turns+turn%turns]
    return (at(j,i)*(i+1-u)+at(j,i+1)*(u-i))*(j+1-v)+(at(j+1,i)*(i+1-u)+at(j+1,i+1)*(u-i))*(v-j)
  }
}
/**
 * Cards made for a thinner neck run inside this one. Move them out level, and
 * let what hangs below the neck follow, so that a lock keeps its shape.
 */
export function clearNeck(cards,radius,gap=.003){
  return cards.map(card=>{
    const push=new Float32Array(rings)
    for(let j=0;j<rings;j++)for(let k=0;k<4;k++){
      const [x,y,z]=card.subarray(12*j+3*k,12*j+3*k+3),skin=radius(x,y,z)
      if(skin)push[j]=max(push[j],skin+gap-hypot(x,z))
    }
    // Come out over the 12 rings before, and stay out to the tip.
    for(let j=1;j<rings;j++)push[j]=max(push[j],push[j-1])
    const eased=push.map((v,j)=>{let most=v;for(let i=1;i<=12&&j+i<rings;i++)most=max(most,push[j+i]*(1-smooth(0,1,i/13)));return most})
    const out=card.slice()
    for(let j=0;j<rings;j++){
      const x=(card[12*j]+card[12*j+6])/2,z=(card[12*j+2]+card[12*j+8])/2,far=hypot(x,z)||1
      for(let k=0;k<4;k++){out[12*j+3*k]+=x/far*eased[j];out[12*j+3*k+2]+=z/far*eased[j]}
    }
    return out
  })
}

/**
 * @param cards one Float32Array(rings*12) of corners each, in metres on the template head
 * @param radius scalpRadius() of that head
 * @returns guides, strands and links on that head, for seat().settle()
 */
export function cardStrands(cards,radius,seed=317){
  const rng=random(seed),paths=[],p=[0,0,0]
  const skin=(angle,up)=>{
    const r=.001*radius(angle,up),c=r*cos(up)
    return [center[0]+c*sin(angle),center[1]+r*sin(up),center[2]+c*cos(angle)]
  }
  const middles=cards.map(card=>Float32Array.from({length:rings*3},(_,i)=>at(card,floor(i/3),0,0,p)[i%3]))
  // Follow a card from ring `from`, starting at a root that may lie beside it.
  function grow(card,from,u,v,root,end){
    const points=[],start=at(card,from,u,v,[0,0,0])
    const off=root.map((x,d)=>x-start[d]),far=hypot(...off),reach=max(.012,min(.03,1.6*far))
    let along=0,last=start
    for(let i=0;i<=72;i++){
      const j=from+(end-from)*i/72,close=1-.35*smooth(.7,1,i/72)
      const q=at(card,j,u*close,v*close,[0,0,0])
      along+=hypot(q[0]-last[0],q[1]-last[1],q[2]-last[2]);last=q
      const fade=1-smooth(0,reach,along)
      points.push(q.map((x,d)=>x+off[d]*fade))
    }
    const lengths=[0]
    for(let i=1;i<points.length;i++)lengths.push(lengths[i-1]+hypot(...points[i].map((x,d)=>x-points[i-1][d])))
    if(lengths.at(-1)<.012)return
    const path=new Float32Array(stride)
    for(let n=0,i=0;n<N;n++){
      const want=lengths.at(-1)*n/(N-1)
      while(i<71&&lengths[i+1]<want)i++
      const w=min(1,max(0,(want-lengths[i])/(lengths[i+1]-lengths[i]||1)))
      for(let d=0;d<3;d++)path[3*n+d]=points[i][d]*(1-w)+points[i+1][d]*w
    }
    paths.push(path)
  }
  // Bare skin shows between cards, so most of the scalp gets roots of its own
  // and each takes the nearest card.
  const golden=PI*(3-sqrt(5))
  for(let i=0,tries=rooted*1.65|0;i<tries;i++){
    const y=1-(i+.5)*1.9/tries,r=sqrt(max(0,1-y*y)),angle=atan2(sin(golden*i),cos(golden*i)),up=asin(y)
    if(r&&up<hairline(angle,false))continue
    const root=skin(angle,up)
    let best=Infinity,card=0,from=0
    for(let c=0;c<cards.length;c++)for(let j=0;j<44;j+=2){
      const m=middles[c],d=(m[3*j]-root[0])**2+(m[3*j+1]-root[1])**2+(m[3*j+2]-root[2])**2
      if(d<best){best=d;card=c;from=j}
    }
    if(best>.045**2)continue
    const k=12*from,shape=cards[card],side=[0,1,2].map(d=>shape[k+d]-shape[k+6+d]),wide=hypot(...side)||1
    const u=max(-.9,min(.9,2*root.reduce((s,x,d)=>s+(x-middles[card][3*from+d])*side[d],0)/wide**2))
    grow(shape,from,u,(1-Math.abs(u))*(2*rng()-1),root,63-8*rng())
  }
  // The rest fill the cards themselves, by area.
  const areas=cards.map((card,c)=>{
    let sum=0
    for(let j=1;j<rings;j++){
      const m=middles[c],k=12*j
      sum+=hypot(m[3*j]-m[3*j-3],m[3*j+1]-m[3*j-2],m[3*j+2]-m[3*j-1])*hypot(card[k]-card[k+6],card[k+1]-card[k+7],card[k+2]-card[k+8])
    }
    return sum
  })
  const all=areas.reduce((a,b)=>a+b,0),fill=total-paths.length
  for(let c=0,done=0,sum=0;c<cards.length;c++){
    sum+=areas[c]
    for(const goal=Math.round(fill*sum/all);done<goal;done++){
      const u=2*rng()-1,v=(1-Math.abs(u))*(rng()<.5?-1:1)*sqrt(rng())
      const s=at(cards[c],0,u,v,p),x=s.map((q,d)=>q-center[d]),angle=atan2(x[0],x[2])
      const up=max(asin(x[1]/hypot(...x)),hairline(angle,false)+.02)
      grow(cards[c],0,u,v,skin(angle,up),63-5*rng())
    }
  }
  if(!paths.length)throw Error('These cards are too short for strands.')
  const fibers=new Float32Array(total*stride)
  for(let i=0;i<total;i++)fibers.set(paths[floor(i*paths.length/total)],i*stride)
  return groupFibers(fibers)
}
