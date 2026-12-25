// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A garment as rows on the shared solver: a woven sheet with folds, held where
// it is pinned and kept outside the body. Metres, seconds, kg and newtons.
import {make_solver} from '../physics/avbd.js'
import {membrane} from '../physics/membrane.js'
import {bend,hinges_of} from '../physics/bend.js'
import {contact} from '../physics/contact.js'
import {layerTree} from './cloth-contact.js'

export const gravity=9.81

// The flat measures of a sewn mesh. `material` holds u v for every corner of
// every triangle, because the two sides of a seam lie apart in the flat cloth.
// fabric: density kg/m2; warp, weft N/m; shear N/m per radian; bend_warp,
// bend_weft, bend_bias N m, as the KES-F tester defines them; loss in seconds,
// what shearing and bending lose (membrane.js, bend.js).
export function measure_cloth({count,triangles,material,fabric}){
  const mass=new Float64Array(count),hinges=hinges_of(triangles)
  const area=e=>{
    const m=6*e,q=material
    return Math.abs((q[m+2]-q[m])*(q[m+5]-q[m+1])-(q[m+3]-q[m+1])*(q[m+4]-q[m]))/2
  }
  const sides=new Map()
  for(let e=0;e<triangles.length/3;e++){
    const a=area(e)
    for(let k=0;k<3;k++){
      const i=triangles[3*e+k],j=triangles[3*e+(k+1)%3],m=6*e+2*k,n=6*e+2*((k+1)%3)
      mass[i]+=a*fabric.density/3
      const side={area:a,u:material[n]-material[m],v:material[n+1]-material[m+1]}
      sides.set(i+' '+j,side)
    }
  }
  const {bend_warp:warp,bend_weft:weft,bend_bias:bias}=fabric
  const stiffness=new Float64Array(hinges.length/4)
  for(let h=0;h<stiffness.length;h++){
    const a=hinges[4*h],b=hinges[4*h+1],one=sides.get(a+' '+b),two=sides.get(b+' '+a)
    // The cloth bends across the edge: along the warp when the edge is weft.
    const square=one.u*one.u+one.v*one.v,c=one.u*one.u/square,s=one.v*one.v/square
    const rigidity=warp*c*c+weft*s*s+(4*bias-warp-weft)*c*s
    stiffness[h]=rigidity*square/(one.area+two.area)
  }
  return {mass,hinges,stiffness}
}

// A posed skin that moves in a straight line from one place to the next.
// Cloth stays `thickness` away from it.
export function moving_surface({positions,triangles,thickness=.002,reach=.04}){
  const mesh={positions:Float32Array.from(positions),indices:triangles},tree=layerTree(mesh)
  const p=mesh.positions,velocity=new Float32Array(p.length)
  return {
    // Go to `next` in dt seconds. Call it before the step that ends there.
    move(next,dt){
      for(let i=0;i<p.length;i++){velocity[i]=(next[i]-p[i])/dt;p[i]=next[i]}
      tree.refit()
    },
    sample(x,y,z,out){
      if(!tree.closest(x,y,z,reach)){out[0]=out[2]=out[4]=out[5]=out[6]=0;out[1]=1;out[3]=reach;return}
      const {dx,dy,dz,nx,ny,nz,u,v}=tree,far=Math.sqrt(dx*dx+dy*dy+dz*dz)
      const side=dx*nx+dy*ny+dz*nz<0?-1:1
      if(far>1e-4){out[0]=side*dx/far;out[1]=side*dy/far;out[2]=side*dz/far}
      else{out[0]=nx;out[1]=ny;out[2]=nz}
      out[3]=side*far-thickness
      const a=3*triangles[tree.face],b=3*triangles[tree.face+1],c=3*triangles[tree.face+2],w=1-u-v
      for(let k=0;k<3;k++)out[4+k]=w*velocity[a+k]+u*velocity[b+k]+v*velocity[c+k]
    }
  }
}

// Step it 960 times a second. Fewer steps or sweeps leave stiff cloth unsolved:
// a skirt at rest creeps by centimetres at 300 steps of 5 sweeps. `memory` at
// 1/3 follows a motion more closely, but only a fabric with loss stays at rest
// with it. quantum is small because sweeps that stop early leave an error in
// every step, and it adds up.
export function make_cloth({position,triangles,material,fabric,pinned,surface,rest=0,friction=.4,drag=1,iterations=8,memory=0,quantum=1e-12}){
  const count=position.length/3,{mass,hinges,stiffness}=measure_cloth({count,triangles,material,fabric})
  const terms=[membrane({triangles,material,...fabric}),bend({hinges,rest,stiffness,loss:fabric.loss})]
  const loose=Array.from({length:count},(_,i)=>i).filter(i=>!pinned[i])
  if(surface)terms.push(contact({vertices:loose,surface,friction}))
  const solver=make_solver({position,mass,pinned,terms,iterations,memory,quantum}),{body}=solver
  for(let i=0;i<count;i++)body.acceleration[3*i+1]=-gravity
  body.drag=drag
  return {...solver,terms,mass,hinges,stiffness}
}
