// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT

// Vertices stay outside a surface, with Coulomb friction along it. Any surface
// serves: an object with sample(x,y,z,out) that writes, for where it will be at
// the step's end, out[0..2] the unit normal, out[3] the signed distance
// (negative inside), out[4..6] its velocity there. It is asked once a step, for
// every vertex where the step starts.
// margin: a contact is looked at from this distance on.
export function contact({vertices:ids,surface,friction=0,margin=.005,size=.01}){
  const vertices=Int32Array.from(ids),count=vertices.length,flat=n=>new Float64Array(n*count),out=new Float64Array(7)
  const upper=flat(3).fill(Infinity)
  for(let r=0;r<upper.length;r+=3)upper[r]=0
  const term={kind:'contact',arity:1,vertices,rows_each:3,upper,
    reals:{samples:flat(7),basis:flat(9),offset:flat(3),numbers:[friction,margin,size]},
    prepare({position}){
      for(let e=0;e<count;e++){
        const o=3*term.vertices[e]
        surface.sample(position[o],position[o+1],position[o+2],out)
        for(let k=0;k<7;k++)term.samples[7*e+k]=out[k]
      }
    }}
  return term
}

// The half space normal . x >= offset. Both may move between steps.
export function plane(normal=[0,1,0],offset=0){
  const surface={normal:Float64Array.from(normal),offset,velocity:new Float64Array(3),
    sample(x,y,z,out){
      const n=surface.normal
      out[0]=n[0];out[1]=n[1];out[2]=n[2]
      out[3]=n[0]*x+n[1]*y+n[2]*z-surface.offset
      for(let k=0;k<3;k++)out[4+k]=surface.velocity[k]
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
      for(let k=0;k<3;k++)out[4+k]=surface.velocity[k]
    }}
  return surface
}
