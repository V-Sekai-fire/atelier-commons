// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {Vector3} from 'three'
import {make_solver} from '../physics/avbd.js'
import {neo_hookean,total_volume} from '../physics/neo_hookean.js'
import {contact} from '../physics/contact.js'
import {stretch} from '../physics/stretch.js'
import {pull} from '../physics/pull.js'

const density=980,gravity=9.81,bulk_ratio=32,clearance=.002
const base=9,side=8,layers=3          // vertices of a layer, of its ring, layers
export const cage_vertices=base*layers
// Skin, from measurements on the breast. Standing stretches it by 31% of the
// length it has in water, and running by 46% (Norris 2020); skin is harmed
// from about 60% on. Its modulus as worn is 39 kPa (196 women, 2024), and
// 344 kPa where it is measured stiffest (Sutradhar and Miller 2013), taken
// here for 60%. In between runs the curve f(s) = low s + high s^5 / 5, per
// area of a section, with s the strain; below its own length skin is slack.
const skin={thickness:.0016,worn:.31,low:15.6e3,high:1538e3}
const anchor=1+side/4                 // the attached vertex above the cage

// Two layers of triangular prisms. Split shared faces using vertex order
// so that the tetrahedra on either side have the same diagonal.
const indices=[]
for(let layer=0;layer<2;layer++)for(let j=0;j<side;j++){
  const a=layer*base,b=a+1+j,c=a+1+(j+1)%side
  const i=Math.min(b,c),k=Math.max(b,c)
  indices.push([a,i,k,k+base],[a,i,i+base,k+base],[a,a+base,i+base,k+base])
}

// The free outside of a cage: faces of one tetrahedron only.
const faces=new Map()
for(const ids of indices)for(let k=0;k<4;k++){
  const face=ids.filter((_,j)=>j!==k).sort((a,b)=>a-b),key=face.join()
  if(faces.has(key))faces.delete(key)
  else faces.set(key,face)
}
export const cage_faces=[...faces.values()].filter(face=>face.some(i=>i>=base))

// A plane carried by the moving body. The depth that the body's own movement
// adds within a step counts as movement, not as an old error.
function carried_plane(){
  const normal=new Vector3(),before=new Vector3()
  let offset=0,offset_before=0,rate=0
  return {
    move(n,distance,dt){
      before.copy(normal);offset_before=offset
      normal.copy(n);offset=distance;rate=1/dt
    },
    sample(x,y,z,out){
      const now=normal.x*x+normal.y*y+normal.z*z-offset
      const then=before.x*x+before.y*y+before.z*z-offset_before
      const speed=(then-now)*rate
      out[0]=normal.x;out[1]=normal.y;out[2]=normal.z;out[3]=now
      out[4]=normal.x*speed;out[5]=normal.y*speed;out[6]=normal.z*speed
    }
  }
}

// One body of soft tissue: the cages of a joint, solved together. The first
// layer of each cage is attached and follows the joint.
export function tissue(cages){
  const count=cages.length*cage_vertices
  const rest=cages.flatMap(c=>c.rest),position=rest.flatMap(p=>[p.x,p.y,p.z])
  const free=[],pinned=rest.map((_,i)=>i%cage_vertices<base)
  for(let i=0;i<count;i++)if(!pinned[i])free.push(i)
  const cage_of=i=>cages[Math.floor(i/cage_vertices)]
  const own=c=>indices.map(ids=>ids.map(i=>i+c*cage_vertices))
  const tetrahedra=cages.flatMap((_,c)=>own(c))
  const mu=cages.flatMap(c=>indices.map(()=>c.mu))
  const elastic=neo_hookean({position,tetrahedra,mu,bulk:mu.map(v=>v*bulk_ratio)})
  const mass=new Float64Array(count)
  tetrahedra.forEach((ids,e)=>{for(const i of ids)mass[i]+=elastic.volume[e]*density/4})

  // A supportive layer shares load over the skin. Gluteal tissue has a broad
  // attachment below the pelvis: hold its lower vertices more than the
  // mobile upper surface.
  const support=pull({vertices:free,target:free.flatMap(i=>rest[i].toArray()),stiffness:free.map(i=>{
    const c=cage_of(i)
    return mass[i]*(c.support*c.support*2700+(c.lowerSupport||0)*Math.max(0,(c.root.y-rest[i].y)/c.height))
  })})
  // The upper tether only pulls, so it slackens under upward acceleration.
  const anchor_of=i=>i-i%cage_vertices+anchor
  const tether=stretch({ends:free.flatMap(i=>[i,anchor_of(i)]),lower:0,
    rest:free.map(i=>rest[i].distanceTo(rest[anchor_of(i)])*1.045),stiffness:free.map(i=>mass[i]*620)})
  // The base, the middle of the body, where left and right meet, and the lower
  // attachment. Vertices of the two sides must not push on each other: which
  // way a pair turns past each other would be a second resting shape.
  const walls=cages.map(()=>[carried_plane(),carried_plane(),carried_plane()])
  const contacts=walls.flatMap((planes,c)=>planes.map(surface=>contact({surface,
    vertices:free.filter(i=>cage_of(i)===cages[c])})))
  const volumes=cages.map((_,c)=>total_volume({position,count,tetrahedra:own(c)}))
  // Edges of the outer surface pull as the skin beside them does: a strip as
  // wide as the area of its triangles over its length.
  const strips=new Map()
  for(const face of cages.flatMap((_,c)=>cage_faces.map(ids=>ids.map(i=>i+c*cage_vertices)))){
    const [a,b,c]=face.map(i=>rest[i]),area=b.clone().sub(a).cross(c.clone().sub(a)).length()/2
    for(let k=0;k<3;k++){
      const ends=[face[k],face[(k+1)%3]].sort((i,j)=>i-j),key=ends.join()
      if(!ends.every(i=>pinned[i]))strips.set(key,{ends,area:area+(strips.get(key)?.area??0)})
    }
  }
  const edges=[...strips.values()].map(({ends,area})=>{
    const length=rest[ends[0]].distanceTo(rest[ends[1]]),slack=length/(1+skin.worn)
    return {ends,slack,stiffness:skin.low*skin.thickness*area/length/slack}
  })
  const cover=stretch({ends:edges.flatMap(e=>e.ends),rest:edges.map(e=>e.slack),stiffness:edges.map(e=>e.stiffness),
    stiffening:skin.high/skin.low/5,lower:0})

  const solver=make_solver({iterations:5,gamma:.9,quantum:1e-6,position,mass,pinned,terms:[elastic,support,tether,cover,...contacts,...volumes]})
  const {body}=solver
  const goal=Float64Array.from(position),started=new Float64Array(1)

  // The sculpt is the shape of a body that stands under gravity, so the tissue
  // already carries that load: a stress that turns with the body and balances
  // gravity and the tension of the skin exactly while it is upright. What is
  // left to act is a change of either. The limits likewise allow what the
  // sculpt does.
  const carried=rest.map(()=>new Vector3(0,gravity,0))
  edges.forEach(({ends:[a,b],slack,stiffness})=>{
    const line=rest[b].clone().sub(rest[a]),length=line.length(),strain=(length-slack)/slack
    line.multiplyScalar(stiffness*slack*strain*(1+cover.stiffening[0]*strain*strain*strain*strain)/length)
    carried[a].addScaledVector(line,-1/mass[a]);carried[b].addScaledVector(line,1/mass[b])
  })
  const room=cages.map((c,n)=>{
    const own=rest.slice(n*cage_vertices+base,(n+1)*cage_vertices),least=f=>Math.min(...own.map(f))
    return {wall:Math.min(clearance,least(p=>p.clone().sub(c.root).dot(c.normal))),
      middle:Math.min(clearance,least(p=>c.sign*p.x)),
      under:Math.min(-c.height*1.14,least(p=>p.y-c.root.y))}
  })

  // Say where the body is at the end of a step of dt.
  const v=new Vector3(),normal=new Vector3(),origin=new Vector3()
  function place(dt,q,t){
    for(let i=0;i<count;i++){
      v.copy(carried[i]).applyQuaternion(q)
      body.acceleration[3*i]=v.x;body.acceleration[3*i+1]=v.y-gravity;body.acceleration[3*i+2]=v.z
    }
    for(let i=0;i<count;i++){
      v.copy(rest[i]).applyQuaternion(q).add(t)
      for(let k=0;k<3;k++){
        const x=k===0?v.x:k===1?v.y:v.z,o=3*i+k
        body.frame_velocity[o]=(x-goal[o])/dt
        goal[o]=body.target[o]=x
      }
    }
    for(let n=0;n<free.length;n++)for(let k=0;k<3;k++)support.target[3*n+k]=goal[3*free[n]+k]
    for(let n=0;n<cages.length;n++){
      const c=cages[n],[wall,middle,under]=walls[n]
      origin.copy(c.root).applyQuaternion(q).add(t)
      normal.copy(c.normal).applyQuaternion(q)
      wall.move(normal,normal.dot(origin)+room[n].wall,dt)
      normal.set(c.sign,0,0).applyQuaternion(q)
      middle.move(normal,normal.dot(t)+room[n].middle,dt)
      normal.set(0,1,0).applyQuaternion(q)
      under.move(normal,normal.dot(origin)+room[n].under,dt)
    }
  }
  // Damping is relative to the moving torso: absolute damping would drag a
  // body backwards even at constant speed. Both cages of a joint share it.
  function step(dt,q,t,settle=false){
    place(dt,q,t)
    // How fast the body goes is known from its second pose on.
    if(started[0]===0&&!settle){solver.carry();started[0]=1}
    body.drag=settle?36:cages[0].damping
    solver.step(dt)
  }
  function reset(q,t){
    started[0]=0
    place(1,q,t)
    body.position.set(goal)
    solver.reset()
    place(1,q,t)
    for(let i=0;i<60;i++)step(1/90,q,t,true)
    // Hard limits give way a little more in long steps: end with live ones.
    for(let i=0;i<30;i++)step(1/300,q,t,true)
  }
  // Displacement of the free vertices of cage c from the rigid pose.
  function offsets(c,out){
    for(let i=base;i<cage_vertices;i++){
      const o=3*(c*cage_vertices+i),{position}=body
      out[i].set(position[o]-goal[o],position[o+1]-goal[o+1],position[o+2]-goal[o+2])
    }
    return out
  }
  // Steps a second: 64 in the period of a cage's own swing, a layer of its
  // depth in shear, so that a small stiff body is as exact as a large soft
  // one. Not under 420, for the skin and for blows.
  const rate=Math.max(420,...cages.map(c=>16*Math.sqrt(c.mu/density)/c.depth))
  function stats(){
    return cages.map((_,c)=>{
      let volume=0,current=0,minJ=Infinity
      for(let e=c*indices.length;e<(c+1)*indices.length;e++){
        const J=elastic.determinant(e,body.position)
        volume+=elastic.volume[e];current+=elastic.volume[e]*J
        minJ=Math.min(minJ,J)
      }
      return {mass:volume*density,volumeRatio:current/volume,minJ,elements:indices.length}
    })
  }
  return {place,step,reset,offsets,stats,rate,solver,state:[...solver.state,started]}
}
