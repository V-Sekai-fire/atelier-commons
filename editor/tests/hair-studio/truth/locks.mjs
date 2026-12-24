// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A hair mesh whose strands are known. Every lock is a closed tube drawn
// around a centre line given by a formula, so a conversion back to strands
// can be measured against the lines instead of against another conversion.
const {sin,cos,PI,sqrt,hypot,max}=Math
export const samples=48,sides=10

// Head-local metres, Y up, face toward +Z. Angles start at the crown.
export function centreLine(azimuth,start,layer){
  const line=[]
  const reach=1.72-.62*max(0,cos(azimuth))**4
  for(let i=0;i<samples;i++){
    const t=i/(samples-1),turn=azimuth+.09*sin(5*t+azimuth*3)
    const polar=start+(reach-start)*Math.min(1,t*1.7)
    const fall=max(0,t-1/1.7)*.24,lift=.006+layer*.006
    line.push([(.09+lift)*sin(turn)*sin(polar),(.109+lift)*cos(polar)-fall,(.109+lift)*cos(turn)*sin(polar)])
  }
  return line
}
export function knownLocks(){
  const lines=[]
  for(const [row,[start,count]] of [[.32,10],[.62,20],[.95,30],[1.2,34]].entries())
    for(let i=0;i<count;i++)lines.push(centreLine((i+.5*(row%2))*2*PI/count,start,3-row))
  const positions=[],indices=[]
  const unit=v=>{const l=hypot(...v)||1;return v.map(x=>x/l)}
  const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
  for(const line of lines){
    const first=positions.length/3
    line.forEach((p,i)=>{
      const a=line[max(0,i-1)],b=line[Math.min(samples-1,i+1)]
      const along=unit(b.map((x,d)=>x-a[d])),out=unit([p[0],i*2>samples?0:p[1],p[2]])
      const across=unit(cross(along,out)),up=cross(across,along)
      const t=i/(samples-1),taper=sqrt(max(.02,1-t**5))
      for(let k=0;k<sides;k++){
        const w=.0115*cos(k*2*PI/sides)*taper,h=.0042*sin(k*2*PI/sides)*taper
        positions.push(...p.map((x,d)=>x+across[d]*w+up[d]*h))
      }
      if(i)for(let k=0;k<sides;k++){
        const q=first+(i-1)*sides+k,r=first+(i-1)*sides+(k+1)%sides
        indices.push(q,q+sides,r,r,q+sides,r+sides)
      }
    })
    const last=first+(samples-1)*sides
    for(let k=2;k<sides;k++)indices.push(first,first+k-1,first+k,last,last+k,last+k-1)
  }
  return {positions:new Float32Array(positions),indices:new Uint32Array(indices),locks:lines.length}
}
// Fitting is an affine map, so the mean of a fitted ring is the fitted centre.
export function fittedLines(positions,locks){
  const out=new Float32Array(locks*samples*3)
  for(let i=0;i<locks*samples;i++)for(let k=0;k<sides;k++)for(let d=0;d<3;d++)
    out[3*i+d]+=positions[3*(i*sides+k)+d]/sides
  return out
}
// Distance to the nearest known line and the angle to its direction there,
// for every sample past the root, then the share of the known lines that
// has a strand within 10 mm. Millimetres and degrees.
export function recovery(fibers,lines,stride=72,step=5){
  const count=lines.length/3,distances=[],angles=[],covered=new Uint8Array(count)
  const at=(a,i,d)=>a[3*i+d]
  for(let f=0;f<fibers.length;f+=stride*step)for(let j=1;j<stride/3-1;j++){
    const p=f+3*j
    let best=Infinity,id=0
    for(let i=0;i<count;i++){
      const s=(at(lines,i,0)-fibers[p])**2+(at(lines,i,1)-fibers[p+1])**2+(at(lines,i,2)-fibers[p+2])**2
      if(s<best){best=s;id=i}
      if(s<1e-4)covered[i]=1
    }
    const lock=Math.floor(id/samples)*samples,a=max(lock,id-1),b=Math.min(lock+samples-1,id+1)
    let dot=0,m=0,n=0
    for(let d=0;d<3;d++){
      const u=at(lines,b,d)-at(lines,a,d),v=fibers[p+3+d]-fibers[p-3+d]
      dot+=u*v;m+=u*u;n+=v*v
    }
    if(j<3)continue
    distances.push(sqrt(best)*1000)
    angles.push(Math.acos(Math.min(1,Math.abs(dot)/(sqrt(m*n)||1)))*180/PI)
  }
  const pick=(list,q)=>list.sort((a,b)=>a-b)[Math.floor((list.length-1)*q)]
  return {distance:[pick(distances,.5),pick(distances,.95)],angle:[pick(angles,.5),pick(angles,.95)],
    covered:covered.reduce((n,x)=>n+x,0)/count}
}
// The same mesh as an OBJ file, whose reader gives every triangle vertices of its own.
export function objText(){
  const {positions,indices}=knownLocks(),lines=[]
  for(let i=0;i<positions.length;i+=3)lines.push('v '+Array.from(positions.subarray(i,i+3),x=>x.toFixed(5)).join(' '))
  for(let i=0;i<indices.length;i+=3)lines.push('f '+Array.from(indices.subarray(i,i+3),x=>x+1).join(' '))
  return lines.join('\n')
}
// Head hair may not grow from the face: below the brow and forward of the
// ears. Nor may much of it be fragments, under 30 mm on locks of 240 and up.
export function strays(fibers,stride=72){
  let face=0,short=0
  for(let i=0;i<fibers.length;i+=stride){
    let length=0
    for(let k=i+3;k<i+stride;k+=3)length+=hypot(fibers[k]-fibers[k-3],fibers[k+1]-fibers[k-2],fibers[k+2]-fibers[k-1])
    if(length<.03)short++
    if(fibers[i+1]<1.6&&fibers[i+2]>.02)face++
  }
  return {face,short:short*stride/fibers.length}
}
export const tidy=({face,short})=>face===0&&short<.1
