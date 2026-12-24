// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A made-up head: an egg with the numbering of the real one, so that a shape
// can be judged without character data. A second wall behind the cheeks stands
// for the inside of the mouth.
const across=140,down=84,walls=[1,.8]
export function madeHead({jaw=0,open=0}={}){
  const anchor=[],triangles=[]
  for(const wall of walls)for(let j=0;j<=down;j++)for(let i=0;i<across;i++){
    const up=Math.PI*(.5-j/down),angle=2*Math.PI*i/across,low=Math.max(0,-Math.sin(up))
    const x=.088*(1+jaw*low)*Math.cos(up)*Math.sin(angle),y=.112*Math.sin(up),z=.106*Math.cos(up)*Math.cos(angle)
    // The jaw turns about the ears, all of it at the chin and none above the mouth.
    const turn=open*Math.min(1,Math.max(0,(-y-.05)/.04))*(z>0?1:0),c=Math.cos(turn),s=Math.sin(turn)
    const inner=wall<1&&(y>-.03||z<.02)?1.0001/wall:1
    anchor.push(wall*inner*x,1.61+wall*inner*(c*y-s*z),.01+wall*inner*(s*y+c*z))
  }
  walls.forEach((_,w)=>{
    const first=w*(down+1)*across
    for(let j=0;j<down;j++)for(let i=0;i<across;i++){
      const a=first+j*across+i,b=first+j*across+(i+1)%across
      if(w){
        // Only the part that stands clear of the outside is a mouth.
        const y=anchor[3*a+1]-1.61,z=anchor[3*a+2]-.01
        if(y>-.03||z<.02)continue
      }
      triangles.push(a,a+across,b,b,a+across,b+across)
    }
  })
  return {anchor:new Float32Array(anchor),triangles:new Uint32Array(triangles)}
}
