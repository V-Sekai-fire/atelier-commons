// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {Quaternion,Vector3} from 'three'
import {tissue,cage_vertices,cage_faces} from './tissue.js'

const vec=()=>new Vector3()
const N=8

// The caller supplies a local frame and the material patch. Keep the
// particles in body space until the driving joint moves.
// Tissue hardly compresses: it resists that 1000 times as much as shear, which
// is Poisson's ratio 0.4995. Each cell keeps its own volume. One row over the
// whole cage converges badly, and a hard row in every cell locks the cage.
const bulk_ratio=1000

export function makeCage({apex,normal,tangent,width,height,depth,points,positions,sign,...material},bindingCache){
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
  const bindings=bindingCache?.get(points)??bindPatch(points,rest,positions)
  bindingCache?.set(points,bindings)
  return {rest,root,normal,sign,bindings,depth,height,bulk_ratio,...material}
}

// Read the cage itself: every visible vertex moves as the nearest place on the
// cage's outside does. The attached border fades to the original skin.
function bindPatch(points,rest,positions){
  const p=vec()
  return points.map(({i,edge})=>({i,edge,...nearest(rest,p.fromArray(positions,i))}))
}

// The face nearest to p and the weights of its corners there.
function nearest(rest,p){
  const ab=vec(),ac=vec(),to=vec(),q=vec()
  let least=Infinity,found
  for(const corners of cage_faces){
    const [a,b,c]=corners.map(i=>rest[i])
    ab.subVectors(b,a);ac.subVectors(c,a)
    const along=from=>{to.subVectors(p,from);return [ab.dot(to),ac.dot(to)]}
    const [d1,d2]=along(a),[d3,d4]=along(b),[d5,d6]=along(c)
    const va=d3*d6-d5*d4,vb=d5*d2-d1*d6,vc=d1*d4-d3*d2
    let weights
    if(d1<=0&&d2<=0)weights=[1,0,0]
    else if(d3>=0&&d4<=d3)weights=[0,1,0]
    else if(d6>=0&&d5<=d6)weights=[0,0,1]
    else if(vc<=0&&d1>=0&&d3<=0){const s=d1/(d1-d3);weights=[1-s,s,0]}
    else if(vb<=0&&d2>=0&&d6<=0){const s=d2/(d2-d6);weights=[1-s,0,s]}
    else if(va<=0&&d4>=d3&&d5>=d6){const s=(d4-d3)/(d4-d3+d5-d6);weights=[0,1-s,s]}
    else{const sum=va+vb+vc;weights=[va/sum,vb/sum,vc/sum]}
    q.set(0,0,0)
    corners.forEach((i,k)=>q.addScaledVector(rest[i],weights[k]))
    const distance=q.distanceToSquared(p)
    if(distance<least){least=distance;found={corners,weights}}
  }
  return found
}

export function transfer(c,p,delta){
  const d=vec()
  for(const pt of c.bindings){
    d.setScalar(0)
    for(let k=0;k<3;k++)d.addScaledVector(delta[pt.corners[k]],pt.weights[k])
    d.multiplyScalar(pt.edge)
    const i=pt.i
    p[i]+=d.x;p[i+1]+=d.y;p[i+2]+=d.z
  }
}

// Each playback owns its particles. Seeking, loop cuts and teleports start
// at the new pose's equilibrium, never carrying an impulse across the cut.
//
// A piece is one cage. It depends on the joint's motion and on its own past, on
// no other cage, so pieces may be solved in any order, or each somewhere else.
function piece(body,rest,cage,joint){
  const driver=body.jointNames.indexOf(joint)
  const bind=new Quaternion().fromArray(rest.rotations,4*driver).normalize().invert()
  const root=vec().fromArray(rest.joints,3*driver)
  const system=tissue([cage]),delta=Array.from({length:cage_vertices},vec),lastQ=new Quaternion(),lastT=vec()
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
      const count=Math.max(1,Math.ceil(dt*system.rate-1e-2))
      for(let j=1;j<=count;j++){
        // The last one ends on the pose itself, bit for bit: that is the pose a
        // saved state goes on from.
        if(j<count){
          rotation.slerpQuaternions(lastQ,q,j/count)
          translation.lerpVectors(lastT,t,j/count)
        }else{rotation.copy(q);translation.copy(t)}
        system.step(dt/count,rotation,translation)
      }
    }
    transfer(cage,frame.positions,system.offsets(0,delta))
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

export function cageMotion(body,rest,cages,joint){
  if(!cages)return null
  const pieces=cages.map(cage=>piece(body,rest,cage,joint))
  return {
    pieces,
    apply(frame,time,seek){for(const p of pieces)p.apply(frame,time,seek)},
    snapshot:()=>pieces.map(p=>p.snapshot()),
    restore(state){pieces.forEach((p,n)=>p.restore(state?.[n]))},
    stats:()=>pieces.flatMap(p=>p.stats())
  }
}

// Both act on the freshly skinned positions before normals.
export function softBodyMotion(body,rest){
  const chest=cageMotion(body,rest,rest.breastCages,'spine_04')
  const hips=cageMotion(body,rest,rest.gluteCages,'pelvis')
  if(!chest||!hips)return chest||hips
  return {
    pieces:[...chest.pieces,...hips.pieces],
    apply(frame,time,seek){chest.apply(frame,time,seek);hips.apply(frame,time,seek)},
    snapshot:()=>[chest.snapshot(),hips.snapshot()],
    restore(state){chest.restore(state?.[0]);hips.restore(state?.[1])},
    stats:()=>[...chest.stats(),...hips.stats()]
  }
}
