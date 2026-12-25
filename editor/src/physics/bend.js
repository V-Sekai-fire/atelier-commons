// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of,stamp} from './row.js'

// The fold between two triangles, one row to a shared edge. Its error is
// 2 sin(d/2), where d is how far the fold is from its rest angle: d itself for
// small folds, and it needs no trigonometry (Bridson et al. 2003).
// `hinges` holds four vertices for each: the edge a b, then the third corner
// of the triangle a b c and of the triangle b a d. A fold towards the side
// that a b c faces is positive. rest is the tangent of half the rest angle, so
// that every engine agrees on it; stiffness is in newton metres.
// loss  seconds: the fold also resists its own speed, by loss times the
//   stiffness. This is what the yarns lose where they rub on each other.
export function bend({hinges,rest=0,stiffness,loss=0}){
  const vertices=Int32Array.from(hinges),count=vertices.length/4,rows=make_rows(count)
  const fill=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const rests=fill(rest),stiffnesses=fill(stiffness)
  const cosine=rests.map(t=>(1-t*t)/(1+t*t)),sine=rests.map(t=>2*t/(1+t*t))
  const n=new Float64Array(6),slope=new Float64Array(3)
  // The error of hinge e; for a corner from 0 to 3, also its slope there.
  function measure(p,e,corner=-1){
    const a=3*vertices[4*e],b=3*vertices[4*e+1],c=3*vertices[4*e+2],d=3*vertices[4*e+3]
    const ex=p[b]-p[a],ey=p[b+1]-p[a+1],ez=p[b+2]-p[a+2]
    const cx=p[c]-p[a],cy=p[c+1]-p[a+1],cz=p[c+2]-p[a+2]
    const dx=p[d]-p[a],dy=p[d+1]-p[a+1],dz=p[d+2]-p[a+2]
    n[0]=ey*cz-ez*cy;n[1]=ez*cx-ex*cz;n[2]=ex*cy-ey*cx
    n[3]=dy*ez-dz*ey;n[4]=dz*ex-dx*ez;n[5]=dx*ey-dy*ex
    const ee=ex*ex+ey*ey+ez*ez,edge=Math.sqrt(ee)||1e-12
    const cc=n[0]*n[0]+n[1]*n[1]+n[2]*n[2]||1e-24,dd=n[3]*n[3]+n[4]*n[4]+n[5]*n[5]||1e-24
    const scale=1/Math.sqrt(cc*dd)
    const cos=(n[0]*n[3]+n[1]*n[4]+n[2]*n[5])*scale
    // Towards the facing side: d rises above the plane of a b c.
    const sin=(dx*n[0]+dy*n[1]+dz*n[2])*edge*scale
    const far_sin=sin*cosine[e]-cos*sine[e],far_cos=cos*cosine[e]+sin*sine[e]
    const half_sin=Math.sqrt(Math.max(0,1-far_cos)/2)
    if(corner>=0){
      // The far corners turn the fold; the edge takes the opposite push,
      // shared by where the far corners stand along it.
      const turn=Math.sqrt(Math.max(0,1+far_cos)/2)*edge
      let u=0,v=0
      if(corner===2)u=turn/cc
      else if(corner===3)v=turn/dd
      else{
        const s=(cx*ex+cy*ey+cz*ez)/(ee||1e-24),t=(dx*ex+dy*ey+dz*ez)/(ee||1e-24)
        u=-(corner?s:1-s)*turn/cc;v=-(corner?t:1-t)*turn/dd
      }
      slope[0]=n[0]*u+n[3]*v;slope[1]=n[1]*u+n[4]*v;slope[2]=n[2]*u+n[5]*v
    }
    return far_sin<0?-2*half_sin:2*half_sin
  }
  function begin(body){
    const share=loss/body.dt
    for(let e=0;e<count;e++){
      const error=measure(body.position,e)
      begin_row(rows,e,body,inertia_of(body,vertices[4*e+2],vertices[4*e+3]),stiffnesses[e]*(1+share),1,error,Infinity)
      // k error + k loss (error - error at the start) / dt, as one spring.
      rows.kept[e]=error*share/(1+share)
    }
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=list[k]>>2,force=row_force(rows,e,measure(body.position,e,list[k]&3))
      stamp(system,slope[0],slope[1],slope[2],rows.penalty[e],force)
    }
  }
  function dual(body){
    for(let e=0;e<count;e++)dual_row(rows,e,measure(body.position,e))
  }
  return {arity:4,vertices,rows,begin,primal,dual,rest:rests,stiffness:stiffnesses}
}

// The hinges of a triangle mesh: every edge that two triangles share.
export function hinges_of(triangles){
  const open=new Map(),hinges=[]
  for(let i=0;i<triangles.length;i+=3)for(let k=0;k<3;k++){
    const a=triangles[i+k],b=triangles[i+(k+1)%3],c=triangles[i+(k+2)%3],other=open.get(b+' '+a)
    if(other===undefined)open.set(a+' '+b,c)
    else{open.delete(b+' '+a);hinges.push(b,a,other,c)}
  }
  return Int32Array.from(hinges)
}
