// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {make_rows,begin_row,row_force,dual_row,inertia_of,travel_of,stamp} from './row.js'

// Vertices stay outside a surface, with Coulomb friction along it: a stop
// along the normal and two rows across it whose bounds follow the normal
// force. Any surface serves: an object with sample(x,y,z,out) that writes,
// for where it will be at the step's end, out[0..2] the unit normal, out[3]
// the signed distance (negative inside), out[4..6] its velocity there.
//
// As in the cube solver, the normal is taken once at the step start and the
// distance is linear in the step's movement, so a vertex moving fast cannot
// pass through. margin: a contact is looked at from this distance on.
export function contact({vertices:ids,surface,friction=0,margin=.005,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length,rows=make_rows(3*count)
  const basis=new Float64Array(9*count)      // rows n, t1, t2
  const offset=new Float64Array(3*count)     // error of each row at the step start
  const sample=new Float64Array(7)
  // Without friction the two rows across have no stiffness at all.
  const across=friction>0?Infinity:0
  for(let r=0;r<rows.count;r+=3)rows.upper[r]=0

  function begin(body){
    const {position,dt}=body
    for(let e=0;e<count;e++){
      const o=3*vertices[e],b=9*e,r=3*e
      surface.sample(position[o],position[o+1],position[o+2],sample)
      const x=sample[0],y=sample[1],z=sample[2]
      basis[b]=x;basis[b+1]=y;basis[b+2]=z
      // A tangent from the axis least along the normal; t2 completes the frame.
      const i=Math.abs(x)<=Math.abs(y)&&Math.abs(x)<=Math.abs(z)?0:Math.abs(y)<=Math.abs(z)?1:2
      const d=basis[b+i],s=1/Math.sqrt(1-d*d)
      for(let k=0;k<3;k++)basis[b+3+k]=((k===i?1:0)-d*basis[b+k])*s
      const u=basis[b+3],v=basis[b+4],w=basis[b+5]
      basis[b+6]=y*w-z*v;basis[b+7]=z*u-x*w;basis[b+8]=x*v-y*u
      offset[r]=sample[3]
      for(let row=1;row<3;row++){
        const t=b+3*row
        offset[r+row]=-(basis[t]*sample[4]+basis[t+1]*sample[5]+basis[t+2]*sample[6])*dt
      }
      // Depth that the surface's own movement adds in this step is not an
      // old error: measure that from where the surface was.
      const carried=(x*sample[4]+y*sample[5]+z*sample[6])*dt
      const inertia=inertia_of(body,vertices[e]),reach=margin+travel_of(body,vertices[e])+Math.abs(carried)
      begin_row(rows,r,body,inertia,Infinity,size,offset[r]+carried,reach)
      for(let row=1;row<3;row++){
        // Unbounded until the normal force is known.
        rows.upper[r+row]=Infinity;rows.lower[r+row]=-Infinity
        begin_row(rows,r+row,body,inertia,across,size,0,Infinity)
      }
    }
  }
  const error=(body,e,row)=>{
    const {position,start}=body,o=3*vertices[e],t=9*e+3*row
    return offset[3*e+row]+basis[t]*(position[o]-start[o])+basis[t+1]*(position[o+1]-start[o+1])+basis[t+2]*(position[o+2]-start[o+2])
  }
  // Friction bounds from the normal force. Where the two rows together leave
  // the cone, each is bounded by its share of the edge.
  function bound(e,normal_force,u,v){
    const r=3*e,limit=-normal_force*friction
    const a=rows.penalty[r+1]*(u-rows.kept[r+1])+rows.lambda[r+1],b=rows.penalty[r+2]*(v-rows.kept[r+2])+rows.lambda[r+2]
    const scale=Math.sqrt(a*a+b*b),slides=scale>limit
    rows.upper[r+1]=slides?Math.abs(a)*limit/scale:limit
    rows.upper[r+2]=slides?Math.abs(b)*limit/scale:limit
    rows.lower[r+1]=-rows.upper[r+1];rows.lower[r+2]=-rows.upper[r+2]
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=list[k],r=3*e
      if(rows.idle[r])continue
      const n=error(body,e,0),u=error(body,e,1),v=error(body,e,2),force=row_force(rows,r,n)
      bound(e,force,u,v)
      const b=9*e
      // Each row's penalty resists even at zero force. Without that, a
      // multiplier left from a blow throws the vertex to and fro every sweep.
      stamp(system,basis[b],basis[b+1],basis[b+2],rows.penalty[r],force)
      stamp(system,basis[b+3],basis[b+4],basis[b+5],rows.penalty[r+1],row_force(rows,r+1,u))
      stamp(system,basis[b+6],basis[b+7],basis[b+8],rows.penalty[r+2],row_force(rows,r+2,v))
    }
  }
  function dual(body){
    for(let e=0;e<count;e++){
      const r=3*e
      if(rows.idle[r])continue
      const n=error(body,e,0),u=error(body,e,1),v=error(body,e,2)
      bound(e,row_force(rows,r,n),u,v)
      dual_row(rows,r,n);dual_row(rows,r+1,u);dual_row(rows,r+2,v)
    }
  }
  return {arity:1,vertices,rows,begin,primal,dual}
}

// The half space normal . x >= offset. Both may move between steps.
export function plane(normal=[0,1,0],offset=0){
  const surface={normal:Float64Array.from(normal),offset,velocity:new Float64Array(3),
    sample(x,y,z,out){
      const n=surface.normal
      out[0]=n[0];out[1]=n[1];out[2]=n[2]
      out[3]=n[0]*x+n[1]*y+n[2]*z-surface.offset
      out.set(surface.velocity,4)
    }}
  return surface
}

// Distance to an ellipsoid along its axes to first order: exact on the
// surface and for a sphere, close near it.
export function ellipsoid(center,radii){
  const surface={center:Float64Array.from(center),radii:Float64Array.from(radii),velocity:new Float64Array(3),
    sample(x,y,z,out){
      const c=surface.center,r=surface.radii
      const a=(x-c[0])/r[0],b=(y-c[1])/r[1],d=(z-c[2])/r[2]
      const scale=Math.sqrt(a*a+b*b+d*d)
      const nx=a/r[0],ny=b/r[1],nz=d/r[2],slope=Math.sqrt(nx*nx+ny*ny+nz*nz)
      if(slope<1e-9){
        out[0]=0;out[1]=1;out[2]=0;out[3]=-r[1]
      }else{
        out[0]=nx/slope;out[1]=ny/slope;out[2]=nz/slope
        out[3]=scale*(scale-1)/slope
      }
      out.set(surface.velocity,4)
    }}
  return surface
}
