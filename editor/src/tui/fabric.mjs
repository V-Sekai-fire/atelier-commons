// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fabric patterns as vectors, drawn AutoCAD-style from the TUI: lines,
// circles, arcs, polylines and splines, with offset, trim, fillet,
// mirror, scale, rotate and move. Pure: no DOM, no canvas.
export const pt=(x,y)=>({x,y})
export const line=(p1,p2)=>({type:'line',p1,p2})
export const circle=(center,r)=>({type:'circle',center,r})
export const arc=(center,r,start,end)=>({type:'arc',center,r,start,end})
export const polyline=(points,closed=false)=>({type:'polyline',points,closed})
export const spline=(points)=>({type:'spline',points})
export const dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y)
export const length=e=>{
  if(e.type==='line')return dist(e.p1,e.p2)
  if(e.type==='circle')return 2*Math.PI*e.r
  if(e.type==='arc'){let sweep=e.end-e.start;if(sweep<0)sweep+=360;return sweep*Math.PI/180*e.r}
  if(e.type==='polyline'||e.type==='spline'){
    const pts=e.type==='spline'?catmullRom(e.points,8):e.points
    let total=0
    for(let i=1;i<pts.length;i++)total+=dist(pts[i-1],pts[i])
    if(e.closed&&pts.length>1)total+=dist(pts[pts.length-1],pts[0])
    return total
  }
  return 0
}
export function catmullRom(points,stepsPerSegment){
  const out=[points[0]]
  for(let i=0;i<points.length-1;i++){
    const p0=points[Math.max(0,i-1)],p1=points[i],p2=points[i+1],p3=points[Math.min(points.length-1,i+2)]
    for(let s=1;s<=stepsPerSegment;s++){
      const t=s/stepsPerSegment
      out.push(pt(0.5*((2*p1.x)+(-p0.x+p2.x)*t+(2*p0.x-5*p1.x+4*p2.x-p3.x)*t*t+(-p0.x+3*p1.x-3*p2.x+p3.x)*t*t*t),
        0.5*((2*p1.y)+(-p0.y+p2.y)*t+(2*p0.y-5*p1.y+4*p2.y-p3.y)*t*t+(-p0.y+3*p1.y-3*p2.y+p3.y)*t*t*t)))
    }
  }
  return out
}
// Offset a line or circle outward by d (normal direction for lines).
export function offset(e,d){
  if(e.type==='line'){
    const n=unit(turnLeft(e.p2,e.p1))
    return line(pt(e.p1.x+n.x*d,e.p1.y+n.y*d),pt(e.p2.x+n.x*d,e.p2.y+n.y*d))
  }
  if(e.type==='circle')return circle(e.center,e.r+d)
  if(e.type==='arc')return arc(e.center,e.r+d,e.start,e.end)
  if(e.type==='polyline')return polyline(e.points.map(p=>p),e.closed) // offset of a chain is a re-draw; keep shape
  return e
}
export function trim(e,at){
  // Trim a line to end at the point at (keeps the start side).
  if(e.type!=='line')return e
  const d=dist(e.p1,e.p2)
  const t=d>0?clamp(((at.x-e.p1.x)*(e.p2.x-e.p1.x)+(at.y-e.p1.y)*(e.p2.y-e.p1.y))/(d*d),0,1):0
  return line(e.p1,pt(e.p1.x+(e.p2.x-e.p1.x)*t,e.p1.y+(e.p2.y-e.p1.y)*t))
}
export function fillet(l1,l2,radius){
  // Fillet arc tangent to both lines, centered at the corner offset by radius along both normals.
  const n1=unit(turnLeft(l1.p2,l1.p1)),n2=unit(turnLeft(l2.p2,l2.p1))
  const center=pt(l1.p2.x+n1.x*radius,l1.p2.y+n1.y*radius)
  const start=Math.atan2(center.y-l1.p2.y,center.x-l1.p2.x)*180/Math.PI
  const end=Math.atan2(center.y-l2.p1.y,center.x-l2.p1.x)*180/Math.PI
  return arc(center,radius,start,end)
}
export function mirror(e,axis){
  return axis==='y'?mirrorY(e):mirrorX(e)
}
export function mirrorX(e){return mapPoints(e,p=>pt(p.x,-p.y))}
export function mirrorY(e){return mapPoints(e,p=>pt(-p.x,p.y))}
export function scale(e,s,origin=pt(0,0)){
  return mapPoints(e,p=>pt(origin.x+(p.x-origin.x)*s,origin.y+(p.y-origin.y)*s),s)
}
export function rotate(e,angleDeg,origin=pt(0,0)){
  const c=Math.cos(angleDeg*Math.PI/180),s=Math.sin(angleDeg*Math.PI/180)
  return mapPoints(e,p=>pt(origin.x+(p.x-origin.x)*c-(p.y-origin.y)*s,origin.y+(p.x-origin.x)*s+(p.y-origin.y)*c))
}
export function move(e,dx,dy){return mapPoints(e,p=>pt(p.x+dx,p.y+dy))}
export function intersect(l1,l2){
  const d=l1.p2.x-l1.p1.x,e=l2.p2.x-l2.p1.x,f=l1.p2.y-l1.p1.y,g=l2.p2.y-l2.p1.y
  const det=d*g-e*f
  if(Math.abs(det)<1e-12)return null
  const h=((l2.p1.x-l1.p1.x)*g-(l2.p1.y-l1.p1.y)*e)/det
  const x=l1.p1.x+d*h,y=l1.p1.y+f*h
  const s=((x-l2.p1.x)*e+(y-l2.p1.y)*g)/(e*e+g*g)
  const within=v=>v>=-1e-9&&v<=1+1e-9
  return within(h)&&within(s)?pt(x,y):null
}
function mapPoints(e,fn,scaleR=1){
  switch(e.type){
    case 'line':return line(fn(e.p1),fn(e.p2))
    case 'circle':return circle(fn(e.center),e.r*scaleR)
    case 'arc':return arc(fn(e.center),e.r*scaleR,e.start,e.end)
    case 'polyline':return polyline(e.points.map(fn),e.closed)
    case 'spline':return spline(e.points.map(fn))
    default:return e
  }
}
function turnLeft(a,b){return pt(-(b.y-a.y),b.x-a.x)}
function unit(p){const l=Math.hypot(p.x,p.y);return l>0?pt(p.x/l,p.y/l):pt(0,0)}
function clamp(v,lo,hi){return Math.min(hi,Math.max(lo,v))}
