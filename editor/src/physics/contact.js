// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {inertia_of,penalty_max,stamp} from './avbd.js'

// Vertices stay outside a surface, with Coulomb friction along it. A surface
// is any object with sample(x,y,z,out) that writes, for the surface where it
// will be at the step's end: out[0..2] the unit normal, out[3] the signed
// distance (negative inside), out[4..6] the velocity of the surface there.
//
// As in the cube solver, the normal is taken once at the step start and the
// distance is linear in the step's movement, so a vertex moving fast cannot
// pass through. margin: a contact is looked at from this distance on.
export function contact({vertices:ids,surface,friction=0,margin=.005,ramp=10,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length
  const basis=new Float64Array(9*count)      // rows n, t1, t2
  const offset=new Float64Array(3*count)     // value of each row at the step start
  const penalty=new Float64Array(3*count),lambda=new Float64Array(3*count)
  const inertia=new Float64Array(count),live=new Uint8Array(count)
  const sample=new Float64Array(7),value=new Float64Array(3),force=new Float64Array(3)
  const rows=friction>0?3:1

  function begin(body){
    const {position,velocity,acceleration,dt}=body
    for(let e=0;e<count;e++){
      const o=3*vertices[e],b=9*e,r=3*e
      surface.sample(position[o],position[o+1],position[o+2],sample)
      const x=sample[0],y=sample[1],z=sample[2],distance=sample[3]
      let reach=margin
      for(let k=0;k<3;k++)reach+=Math.abs(velocity[o+k]*dt)+Math.abs(acceleration[o+k]*dt*dt)
      live[e]=distance<reach?1:0
      if(!live[e]){
        for(let k=r;k<r+3;k++)penalty[k]=lambda[k]=0
        continue
      }
      basis[b]=x;basis[b+1]=y;basis[b+2]=z
      // A tangent from the axis least along the normal; t2 completes the frame.
      const i=Math.abs(x)<=Math.abs(y)&&Math.abs(x)<=Math.abs(z)?0:Math.abs(y)<=Math.abs(z)?1:2
      const d=basis[b+i],s=1/Math.sqrt(1-d*d)
      for(let k=0;k<3;k++)basis[b+3+k]=((k===i?1:0)-d*basis[b+k])*s
      const u=basis[b+3],v=basis[b+4],w=basis[b+5]
      basis[b+6]=y*w-z*v;basis[b+7]=z*u-x*w;basis[b+8]=x*v-y*u
      // Keep a share of the depth from the last step, but none of the depth
      // that the surface's own movement adds in this one.
      const travel=(x*sample[4]+y*sample[5]+z*sample[6])*dt
      offset[r]=distance-body.alpha*Math.min(0,distance+travel)
      for(let row=1;row<3;row++){
        const t=b+3*row
        offset[r+row]=-(basis[t]*sample[4]+basis[t+1]*sample[5]+basis[t+2]*sample[6])*dt
      }
      inertia[e]=inertia_of(body,vertices[e])
      for(let k=r;k<r+3;k++){
        penalty[k]=Math.min(inertia[e]*penalty_max,Math.max(inertia[e],penalty[k]*body.gamma))
        lambda[k]*=body.alpha*body.gamma
      }
    }
  }
  // Force of each row, the friction rows scaled back onto the cone. True
  // when the contact sticks. The normal force is negative or zero.
  function evaluate(e,body){
    const {position,start}=body,o=3*vertices[e],b=9*e,r=3*e
    const x=position[o]-start[o],y=position[o+1]-start[o+1],z=position[o+2]-start[o+2]
    for(let row=0;row<rows;row++){
      const t=b+3*row
      value[row]=offset[r+row]+basis[t]*x+basis[t+1]*y+basis[t+2]*z
      force[row]=penalty[r+row]*value[row]+lambda[r+row]
    }
    force[0]=Math.min(0,force[0])
    if(rows===1)return true
    const bound=-force[0]*friction,scale=Math.sqrt(force[1]*force[1]+force[2]*force[2])
    if(scale<=bound)return true
    force[1]*=bound/scale;force[2]*=bound/scale
    return false
  }
  function primal(vertex,list,from,to,system,body){
    for(let k=from;k<to;k++){
      const e=list[k]
      if(!live[e])continue
      // Its penalty resists even at zero force. Without that, a multiplier
      // left over from a blow throws the vertex off and back every sweep.
      evaluate(e,body)
      for(let row=0;row<rows;row++){
        const t=9*e+3*row
        stamp(system,basis[t],basis[t+1],basis[t+2],penalty[3*e+row],force[row])
      }
    }
  }
  function dual(body){
    for(let e=0;e<count;e++){
      if(!live[e])continue
      const sticks=evaluate(e,body),gain=ramp*inertia[e]/size,maximum=inertia[e]*penalty_max
      for(let row=0;row<rows;row++){
        const k=3*e+row
        lambda[k]=force[row]
        if(row?sticks:force[0]<0)penalty[k]=Math.min(maximum,penalty[k]+gain*Math.abs(value[row]))
      }
    }
  }
  return {arity:1,vertices,begin,primal,dual,state:[penalty,lambda],
    reset(){penalty.fill(0);lambda.fill(0)},lambda}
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
