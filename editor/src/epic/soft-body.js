// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {Quaternion,Vector3} from 'three'
import {tissue,cage_vertices} from './tissue.js'

const vec=()=>new Vector3()
const N=8,L=N+1

// The caller supplies a local frame and the material patch. Keep the
// particles in body space until the driving joint moves.
export function makeCage({apex,normal,tangent,width,height,depth,points,sign,...material},bindingCache){
  const root=apex.clone().addScaledVector(normal,-depth)
  const rest=[]
  for(let k=0;k<3;k++){
    rest.push(root.clone().addScaledVector(normal,depth*[0,.5,1][k]))
    for(let i=0;i<N;i++){
      const theta=i*2*Math.PI/N,r=[1,.93,.6][k]
      const p=root.clone().addScaledVector(normal,depth*[0,.34,.77][k])
      p.addScaledVector(tangent,width*r*Math.cos(theta))
      p.y+=height*r*Math.sin(theta)
      rest.push(p)
    }
  }
  const bindings=bindingCache?.get(points)??bindPatch(points,rest,root,tangent,normal,width,height,depth)
  bindingCache?.set(points,bindings)
  return {rest,root,normal,sign,bindings,depth,height,...material}
}

function bindPatch(points,rest,root,tangent,normal,width,height,depth){
  // Interpolate material displacements instead of snapping the render mesh
  // to a coarse proxy. The attached border fades to the original skin.
  // Project each cage node once, using this sculpt's dimensions and axes.
  const nodes=rest.slice(L).map(p=>{
    const d=p.clone().sub(root)
    return {u:d.dot(tangent)/width,h:d.y/height,z:d.dot(normal)/depth}
  })
  return points.map(({i,edge,u,h})=>{
    const weights=new Array(nodes.length)
    let sum=0
    for(let j=0;j<nodes.length;j++){
      const node=nodes[j],du=node.u-u,dv=node.h-h,dz=node.z-edge
      const w=Math.exp(-3.5*(du*du+dv*dv+dz*dz))
      weights[j]=w;sum+=w
    }
    for(let j=0;j<weights.length;j++)weights[j]/=sum
    return {i,edge,weights}
  })
}

// Move the visible vertices p by the cage displacements delta.
export function transfer(c,p,delta,q,bind){
  const d=vec(),v=vec(),local=vec()
  for(const pt of c.bindings){
    d.setScalar(0)
    for(let j=0;j<pt.weights.length;j++){
      const i=L+j
      v.copy(delta[i])
      if(!bind)v.sub(local.copy(c.upright[i]).applyQuaternion(q))
      d.addScaledVector(v,pt.weights[j])
    }
    // The cage already lowers the surface. A second shear proportional
    // to vertical travel creates a pointed ledge at the attached border.
    if(bind){
      d.multiplyScalar(1-c.preload)
      d.x=0
    }
    const limit=c.limit??.033
    d.multiplyScalar(pt.edge*limit/Math.sqrt(limit*limit+d.lengthSq()))
    const i=pt.i
    p[i]+=d.x;p[i+1]+=d.y;p[i+2]+=d.z
  }
}

export function settleCages(p,cages){
  const q=new Quaternion(),zero=vec()
  const system=tissue(cages)
  system.reset(q,zero)
  cages.forEach((c,i)=>{
    c.upright=system.offsets(i,Array.from({length:cage_vertices},vec))
    transfer(c,p,c.upright,q,true)
  })
  return cages
}

// Each playback owns its particles. Seeking, loop cuts and teleports start
// at the new pose's equilibrium, never carrying an impulse across the cut.
export function cageMotion(body,rest,cages,joint){
  if(!cages)return null
  const driver=body.jointNames.indexOf(joint)
  const bind=new Quaternion().fromArray(rest.rotations,4*driver).normalize().invert()
  const root=vec().fromArray(rest.joints,3*driver)
  const system=tissue(cages),delta=Array.from({length:cage_vertices},vec),lastQ=new Quaternion(),lastT=vec()
  const q=new Quaternion(),t=vec(),rotation=new Quaternion(),translation=vec()
  let last,dir
  function apply(frame,time=0,seek=false){
    q.fromArray(frame.rotations,4*driver).normalize().multiply(bind)
    t.copy(root).applyQuaternion(q).negate().add(translation.fromArray(frame.joints,3*driver))
    const elapsed=time-last
    // Whole microseconds: equal frames then take equal steps, whatever the
    // clock's last digits say.
    const dt=Math.round(Math.abs(elapsed)*1e6)/1e6
    if(last===undefined||seek||dt>.15||t.distanceTo(lastT)>.45||q.angleTo(lastQ)>.65||dir&&dir*elapsed<0){
      system.reset(q,t)
      dir=0
    }else if(dt>1e-6){
      dir=Math.sign(elapsed)
      const count=Math.max(1,Math.ceil(dt*300-1e-2))
      for(let j=1;j<=count;j++){
        rotation.slerpQuaternions(lastQ,q,j/count)
        translation.lerpVectors(lastT,t,j/count)
        system.step(dt/count,rotation,translation)
      }
    }
    for(let i=0;i<cages.length;i++)transfer(cages[i],frame.positions,system.offsets(i,delta),q,false)
    last=time;lastQ.copy(q);lastT.copy(t)
  }
  // A contact track can restore the state immediately before a sample.
  const size=system.state.reduce((n,a)=>n+a.length,9)
  function snapshot(){
    if(last===undefined)return null
    const data=new Float64Array(size)
    data.set([last,dir]);lastQ.toArray(data,2);lastT.toArray(data,6)
    let at=9
    for(const a of system.state){data.set(a,at);at+=a.length}
    return data
  }
  function restore(data){
    if(!data){last=undefined;return}
    last=data[0];dir=data[1];lastQ.fromArray(data,2);lastT.fromArray(data,6)
    let at=9
    for(const a of system.state){a.set(data.subarray(at,at+a.length));at+=a.length}
    system.place(1,lastQ,lastT)
  }
  return {apply,snapshot,restore,stats:system.stats}
}

// Cages on different joints have independent transforms and integration
// histories. Both act on the freshly skinned positions before normals.
export function softBodyMotion(body,rest){
  const chest=cageMotion(body,rest,rest.breastCages,'spine_04')
  const hips=cageMotion(body,rest,rest.gluteCages,'pelvis')
  if(!chest||!hips)return chest||hips
  return {
    apply(frame,time,seek){chest.apply(frame,time,seek);hips.apply(frame,time,seek)},
    snapshot:()=>[chest.snapshot(),hips.snapshot()],
    restore(state){chest.restore(state?.[0]);hips.restore(state?.[1])},
    stats:()=>[...chest.stats(),...hips.stats()]
  }
}
