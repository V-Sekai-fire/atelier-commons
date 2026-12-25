// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair is modelled over one template head and worn by every other. A vertex has
// the same number on each, so a direction from the template's center names one
// place on the skin: the same lip, hairline or jaw, wherever that head has it.
import {projector} from '../portrait/attachment.js'
import {smooth} from '../portrait/surface.js'
import {N} from './curves.js'
import {crown} from './starter.js'
import {groupFibers} from './flow.js'

export function seat({anchor,triangles},head,facial){
  const template={anchor,triangles},character={anchor:head?.anchor??anchor,triangles}
  const place=projector(template,true,true,facial),find=projector(character,true,true,facial)
  const center=[0,1.61,.01]
  // Hair lies close at the crown, where the solver lets it stand.
  function press(paths){
    const skin=new Float32Array(paths.length)
    find(paths)(skin)
    for(let k=0;k<paths.length;k+=3){
      const p=center.map((c,d)=>paths[k+d]-c),r=Math.hypot(...p),floor=Math.hypot(...center.map((c,d)=>skin[k+d]-c))
      const away=Math.acos(Math.min(1,(p[1]*crown[1]+p[2]*crown[2])/r)),over=r-floor-.004
      if(over<=0||away>.9)continue
      const h=floor+.004+over*(.25+.75*smooth(.45,.9,away))
      for(let d=0;d<3;d++)paths[k+d]=center[d]+p[d]*h/r
    }
  }
  return {
    // The skin of the template in a direction, in millimetres from its center.
    radius(angle,up){
      const c=.1*Math.cos(up),at=new Float32Array(3)
      place(Float32Array.of(c*Math.sin(angle),1.61+.1*Math.sin(up),.01+c*Math.cos(angle)))(at)
      return 1000*Math.hypot(...center.map((v,d)=>at[d]-v))
    },
    // Move a mesh over the template so that it lies the same over the character.
    // Below the ears hair hangs clear of the head, and moves as the ears do.
    carry(positions){
      const at=positions.slice()
      if(!facial)for(let i=0;i<at.length;i+=3)at[i+1]=Math.max(at[i+1],1.585)
      const bind=place(at),from=new Float32Array(at.length),to=new Float32Array(at.length)
      bind(from);bind(to,character)
      return positions.map((v,i)=>v+to[i]-from[i])
    },
    // Keep solved strands out of the skin, and root each where the studio will.
    // It moves roots from the template to the character, so take that move off.
    settle(curves,{grow,sway,flat}={}){
      if(grow||flat){
        const {fibers}=curves,count=fibers.length/(3*N),roots=new Float32Array(3*count),at=new Float32Array(3*count)
        for(let i=0;i<count;i++)roots.set(fibers.subarray(3*N*i,3*N*i+3),3*i)
        find(roots)(at,template)
        const kept=[]
        for(let i=0;i<count;i++){
          const path=fibers.slice(3*N*i,3*N*(i+1)),[x,y,z]=center.map((c,d)=>at[3*i+d]-c)
          const share=grow?grow(Math.atan2(x,z),Math.asin(y/Math.hypot(x,y,z))):1
          // Fewer strands towards an edge, and shorter ones.
          const some=(i*.6180339887)%1
          if(some>=share)continue
          for(let k=3;k<path.length&&share<1;k++)path[k]=path[k%3]+(path[k]-path[k%3])*(.15+.85*share)
          sway?.(path)
          kept.push(path)
          // More than one: a second strand a hair's breadth beside it.
          if(some<share-1&&kept.length<20000){
            const beside=path.slice(),turn=2*Math.PI*((i*.7548776662)%1)
            for(let k=0;k<beside.length;k+=3){beside[k]+=.0009*Math.cos(turn);beside[k+1]+=.0009*Math.sin(turn)}
            kept.push(beside)
          }
        }
        const all=new Float32Array(kept.length*3*N)
        kept.forEach((path,i)=>all.set(path,3*N*i))
        if(flat)press(all)
        Object.assign(curves,groupFibers(all))
      }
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
