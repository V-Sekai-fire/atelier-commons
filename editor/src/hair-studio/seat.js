// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair is modelled over one template head and worn by every other. A vertex has
// the same number on each, so a direction from the template's center names one
// place on the skin: the same lip, hairline or jaw, wherever that head has it.
import {Matrix4,Vector3} from 'three'
import {projector} from '../portrait/attachment.js'
import {smooth} from '../portrait/surface.js'
import {N} from './curves.js'
import {groupFibers} from './flow.js'

// The one move, turn and stretch that takes points to where they were fitted.
function alike(from,to){
  const known=new Float64Array(16),sum=new Float64Array(16)
  for(let i=0;i<from.length;i+=3){
    const p=[from[i],from[i+1],from[i+2],1],q=[to[i],to[i+1],to[i+2],1]
    for(let r=0;r<4;r++)for(let c=0;c<4;c++){
      known[4*c+r]+=p[r]*p[c]
      sum[4*c+r]+=q[r]*p[c]
    }
  }
  const move=new Matrix4().fromArray(sum).multiply(new Matrix4().fromArray(known).invert()),v=new Vector3()
  return paths=>{
    for(let k=0;k<paths.length;k+=3)v.fromArray(paths,k).applyMatrix4(move).toArray(paths,k)
  }
}
export function seat({anchor,triangles},head,facial){
  const template={anchor,triangles},character={anchor:head?.anchor??anchor,triangles}
  const place=projector(template,true,true,facial),find=projector(character,true,true,facial)
  const center=[0,1.61,.01]
  // Move a mesh over the template so that it lies the same over the character.
  // Below the ears hair hangs clear of the head, and moves as the ears do.
  function carry(positions){
    const at=positions.slice()
    if(!facial)for(let i=0;i<at.length;i+=3)at[i+1]=Math.max(at[i+1],1.585)
    const bind=place(at),from=new Float32Array(at.length),to=new Float32Array(at.length)
    bind(from);bind(to,character)
    return positions.map((v,i)=>v+to[i]-from[i])
  }
  // Shorten a strand to a share of itself, with its points spread evenly again.
  function cut(path,share){
    const whole=path.slice()
    for(let j=1;j<N;j++){
      const f=j*share,k=Math.min(N-2,Math.floor(f)),t=f-k
      for(let d=0;d<3;d++)path[3*j+d]=whole[3*k+d]+(whole[3*k+3+d]-whole[3*k+d])*t
    }
  }
  // Fewer strands towards the edge of a beard, and shorter ones.
  // At the ear the solver curls them, so there they are laid down along the cheek.
  function thin({fibers,renderLockId},grow,lie){
    const count=fibers.length/(3*N),roots=new Float32Array(3*count),at=new Float32Array(3*count),skin=new Float32Array(3*count),kept=[],locks=[]
    for(let i=0;i<count;i++)roots.set(fibers.subarray(3*N*i,3*N*i+3),3*i)
    const bind=find(roots)
    bind(at,template);bind(skin)
    for(let i=0;i<count;i++){
      const [x,y,z]=center.map((c,d)=>at[3*i+d]-c),where=[Math.atan2(x,z),Math.asin(y/Math.hypot(x,y,z))],share=grow(...where),flat=lie(...where)
      const some=(i*.6180339887)%1
      if(some>=(share<1?share**.6:share))continue
      const path=fibers.slice(3*N*i,3*N*(i+1))
      const length=.016*(.7+.6*((i*.7548776662)%1)),down=[x/Math.hypot(x,z)*.2,-1,.35+z/Math.hypot(x,z)*.2]
      for(let k=0;k<path.length&&flat;k++)path[k]+=(skin[3*i+k%3]+down[k%3]*length*Math.floor(k/3)/(N-1)-path[k])*flat
      // Hair that counts double is the moustache, trimmed to clear the lips.
      cut(path,share<1?.08+.92*share**1.6:1.43-.43*share)
      kept.push(path);locks.push(renderLockId?.[i])
      // More than one: a second strand a hair's breadth beside it.
      if(some<share-1&&kept.length<20000){
        const beside=path.slice(),turn=2*Math.PI*((i*.7548776662)%1)
        for(let k=0;k<beside.length;k+=3){beside[k]+=.0009*Math.cos(turn);beside[k+1]+=.0009*Math.sin(turn)}
        kept.push(beside);locks.push(renderLockId?.[i])
      }
    }
    const all=new Float32Array(kept.length*3*N)
    kept.forEach((path,i)=>all.set(path,3*N*i))
    return groupFibers(all,renderLockId&&Int32Array.from(locks))
  }
  // The solver roots few strands in some places and follows no one direction at
  // the crown. So take the strands of the locks themselves, in the number it made,
  // and give each the lock of the nearest strand that it solved.
  function comb({fibers,renderLockId},strands,mesh,fitted){
    const count=fibers.length/(3*N),paths=carry(strands(count).map((v,k)=>v+center[k%3]))
    if(fitted)alike(mesh.map((v,k)=>v+center[k%3]),fitted)(paths)
    if(!renderLockId)return groupFibers(paths)
    const locks=new Int32Array(count),roots=new Float32Array(3*count)
    for(let i=0;i<count;i++)roots.set(fibers.subarray(3*N*i,3*N*i+3),3*i)
    for(let i=0;i<count;i++){
      const k=3*N*i,x=paths[k],y=paths[k+1],z=paths[k+2]
      let least=Infinity,at=0
      for(let j=0;j<count;j++){
        const a=roots[3*j]-x,b=roots[3*j+1]-y,c=roots[3*j+2]-z,far=a*a+b*b+c*c
        if(far<least){least=far;at=j}
      }
      locks[i]=renderLockId[at]
    }
    return groupFibers(paths,locks)
  }
  return {
    // The skin of the template in a direction, in millimetres from its center.
    radius(angle,up){
      const c=.1*Math.cos(up),at=new Float32Array(3)
      place(Float32Array.of(c*Math.sin(angle),1.61+.1*Math.sin(up),.01+c*Math.cos(angle)))(at)
      return 1000*Math.hypot(...center.map((v,d)=>at[d]-v))
    },
    carry,
    // Keep solved strands out of the skin, and root each where the studio will.
    // It moves roots from the template to the character, so take that move off.
    settle(curves,{grow,lie,strands,mesh,fitted}={}){
      if(strands)Object.assign(curves,comb(curves,strands,mesh,fitted))
      if(grow)Object.assign(curves,thin(curves,grow,lie))
      const {src,fibers}=curves
      for(const paths of [src,fibers]){
        const roots=new Float32Array(paths.length/N)
        for(let i=0;i<roots.length;i+=3)roots.set(paths.subarray(i*N,i*N+3),i)
        const bind=find(roots),here=new Float32Array(roots.length),there=new Float32Array(roots.length)
        bind(here);bind(there,template)
        for(let i=0;i<roots.length;i+=3)for(let j=0;j<N;j++){
          const k=i*N+3*j,fade=1-smooth(0,.29,j/(N-1))
          for(let d=0;d<3;d++)paths[k+d]+=(here[i+d]-roots[i+d])*fade
        }
        // The skin under each point, seen from the center of the head.
        const skin=new Float32Array(paths.length)
        find(paths)(skin)
        for(let i=0;i<roots.length;i+=3)for(let j=0;j<N;j++){
          const k=i*N+3*j,fade=1-smooth(0,.29,j/(N-1))
          const p=center.map((c,d)=>paths[k+d]-c),q=center.map((c,d)=>skin[k+d]-c)
          const r=Math.hypot(...p),least=Math.hypot(...q)+.001*Math.min(2,j)
          if(j&&p[1]>-.12&&r<least)for(let d=0;d<3;d++)paths[k+d]=center[d]+p[d]*least/r
          for(let d=0;d<3;d++)paths[k+d]+=(there[i+d]-here[i+d])*fade
        }
      }
    }
  }
}
