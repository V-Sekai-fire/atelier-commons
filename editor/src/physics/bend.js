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
export function bend({hinges,rest=0,stiffness}){
  const vertices=Int32Array.from(hinges),count=vertices.length/4,rows=make_rows(count)
  const fill=v=>typeof v==='number'?new Float64Array(count).fill(v):Float64Array.from(v)
  const rests=fill(rest),stiffnesses=fill(stiffness)
  const cosine=rests.map(t=>(1-t*t)/(1+t*t)),sine=rests.map(t=>2*t/(1+t*t))
  const n=new Float64Array(6),slope=new Float64Array(12)
  // The error of hinge e; with `slopes`, also its change with each corner.
  function measure(p,e,slopes){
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
    const half_cos=Math.sqrt(Math.max(0,1+far_cos)/2)
    const half_sin=Math.sqrt(Math.max(0,1-far_cos)/2)
    if(slopes){
      const s=(cx*ex+cy*ey+cz*ez)/(ee||1e-24),t=(dx*ex+dy*ey+dz*ez)/(ee||1e-24)
      const u=half_cos*edge/cc,v=half_cos*edge/dd
      for(let k=0;k<3;k++){
        const gc=n[k]*u,gd=n[3+k]*v
        slope[6+k]=gc;slope[9+k]=gd
        slope[k]=-(1-s)*gc-(1-t)*gd
        slope[3+k]=-s*gc-t*gd
      }
    }
    return far_sin<0?-2*half_sin:2*half_sin
  }
  function begin(body){
    for(let e=0;e<count;e++)
      begin_row(rows,e,body,inertia_of(body,vertices[4*e+2],vertices[4*e+3]),stiffnesses[e],1,measure(body.position,e),Infinity)
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=list[k]>>2,o=3*(list[k]&3),force=row_force(rows,e,measure(body.position,e,true))
      stamp(system,slope[o],slope[o+1],slope[o+2],rows.penalty[e],force)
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
