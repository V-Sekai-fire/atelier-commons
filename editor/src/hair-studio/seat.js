// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair is modelled over one template head and worn by every other. A vertex has
// the same number on each, so a direction from the template's center names one
// place on the skin: the same lip, hairline or jaw, wherever that head has it.
import {projector} from '../portrait/attachment.js'
import {smooth} from '../portrait/surface.js'
import {N} from './curves.js'

export function seat({anchor,triangles},head,facial){
  const template={anchor,triangles},character={anchor:head?.anchor??anchor,triangles}
  const place=projector(template,true,true,facial),find=projector(character,true,true,facial)
  const center=[0,1.61,.01]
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
    settle({src,fibers}){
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
