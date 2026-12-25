// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Cones with round ends for hair to stay outside, from a skin and the lines
// they run along. Each point of the skin belongs to the line it is nearest to;
// a radius is what leaves a tenth of those points inside, so that the shape
// lies just under the skin and not over its hollows.
/** points  flat xyz. lines  [bone, [x y z], [x y z]] each. */
export function fit_shapes(points,lines,inside=.1){
  const near=lines.map(()=>[[],[]]),spans=lines.map(([,a,b])=>b.map((v,d)=>v-a[d]))
  for(let i=0;i<points.length;i+=3){
    let best=Infinity,line=0,end=0
    lines.forEach(([,a],l)=>{
      const s=spans[l],q=[points[i]-a[0],points[i+1]-a[1],points[i+2]-a[2]],long=s[0]**2+s[1]**2+s[2]**2
      const t=long?Math.min(1,Math.max(0,(q[0]*s[0]+q[1]*s[1]+q[2]*s[2])/long)):0
      const far=Math.hypot(q[0]-t*s[0],q[1]-t*s[1],q[2]-t*s[2])
      if(far<best){best=far;line=l;end=t<.5?0:1}
    })
    near[line][end].push(best)
  }
  return lines.map(([bone,a,b],l)=>{
    const [ra,rb]=near[l].map(list=>list.length<20?undefined:list.sort((x,y)=>x-y)[Math.floor(inside*list.length)])
    return [bone,...a,ra??rb??0,...b,rb??ra??0]
  })
}
