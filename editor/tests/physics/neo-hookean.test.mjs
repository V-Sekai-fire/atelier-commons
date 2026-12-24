// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../src/physics/avbd.js'
import {neo_hookean,total_volume} from '../../src/physics/neo_hookean.js'

// A bar of n cubes of side a, five tetrahedra each.
function bar(n,a){
  const position=[],tetrahedra=[],at=(i,j,k)=>4*i+2*j+k
  for(let i=0;i<=n;i++)for(let j=0;j<2;j++)for(let k=0;k<2;k++)position.push(i*a,j*a,k*a)
  for(let i=0;i<n;i++){
    const v=(x,y,z)=>i%2?at(i+1-x,y,z):at(i+x,y,z)
    tetrahedra.push([v(0,0,0),v(1,0,0),v(0,1,0),v(0,0,1)],[v(1,1,0),v(1,0,0),v(0,1,0),v(1,1,1)],
      [v(1,0,1),v(1,0,0),v(0,0,1),v(1,1,1)],[v(0,1,1),v(0,1,0),v(0,0,1),v(1,1,1)],[v(1,0,0),v(0,1,0),v(0,0,1),v(1,1,1)])
  }
  return {position,tetrahedra}
}
function body(n=4,mu=600,edit=terms=>terms){
  const {position,tetrahedra}=bar(n,.03),elastic=neo_hookean({position,tetrahedra,mu,bulk:32*mu})
  const mass=new Float64Array(position.length/3)
  tetrahedra.forEach((ids,e)=>{for(const i of ids)mass[i]+=elastic.volume[e]*245})
  const volume=total_volume({position,tetrahedra})
  const solver=make_solver({position,mass,pinned:[1,1,1,1],terms:edit([elastic,volume]),iterations:10,gamma:.9})
  return {solver,elastic,volume,position,mass,energy(){
    const {velocity}=solver.body,p=solver.body.position
    let sum=elastic.energy(p)
    for(let i=0;i<mass.length;i++)for(let k=3*i;k<3*i+3;k++)sum+=.5*mass[i]*velocity[k]*velocity[k]
    return sum
  }}
}
const run=(solver,steps,dt=1/180)=>{for(let i=0;i<steps;i++)solver.step(dt)}
const smallest=({elastic,solver})=>Math.min(...elastic.volume.map((_,e)=>elastic.determinant(e,solver.body.position)))

test('forces and the vertex Hessian are the derivatives of the energy',()=>{
  const {position,tetrahedra}=bar(1,.03),elastic=neo_hookean({position,tetrahedra,mu:600,bulk:19200})
  const p=position.map((v,i)=>v+.004*Math.sin(7*i)),system=new Float64Array(9),h=1e-6
  const list=[...elastic.vertices.keys()].sort((a,b)=>elastic.vertices[a]-elastic.vertices[b])
  const gradient=i=>{
    const own=list.filter(k=>elastic.vertices[k]===i)
    system.fill(0)
    elastic.primal(i,own,0,own.length,system,{position:p})
    return [...system]
  }
  for(let i=0;i<8;i++){
    const at=gradient(i)
    for(let k=0;k<3;k++){
      const o=3*i+k,x=p[o]
      p[o]=x+h;const a=elastic.energy(p),g=gradient(i)
      p[o]=x-h;const b=elastic.energy(p),q=gradient(i)
      p[o]=x
      assert.ok(Math.abs((a-b)/(2*h)-at[6+k])<1e-6*(1+Math.abs(at[6+k])))
      for(const [r,c] of [[0,k],[1,k],[2,k]]){
        const m=Math.max(r,c),n=Math.min(r,c)
        assert.ok(Math.abs((g[6+r]-q[6+r])/(2*h)-at[m*(m+1)/2+n])<1e-3)
      }
    }
  }
})

test('rest stays at rest, and a released stretch only loses energy',()=>{
  const still=body()
  run(still.solver,60)
  assert.ok(still.solver.body.position.every((v,i)=>Math.abs(v-still.position[i])<1e-9))
  const b=body()
  for(let i=4;i<20;i++){
    b.solver.body.position[3*i]*=1.3
    b.solver.body.target.set(b.solver.body.position)
  }
  let last=b.energy(),rise=0
  const first=last
  for(let i=0;i<360;i++){
    b.solver.step(1/180)
    const now=b.energy()
    rise=Math.max(rise,now-last);last=now
  }
  // The hard volume row takes part of the energy at once and gives none back.
  assert.ok(rise<.01*first&&last<first,'rise '+rise/first)
})

test('volume holds under load, and an element turned inside out rights itself',t=>{
  const load=body(6,300)
  for(let i=0;i<load.mass.length;i++)load.solver.body.acceleration[3*i+1]=-9.81
  run(load.solver,240)
  const error=Math.abs(load.volume.measure(load.solver.body.position)/load.volume.rest-1)
  const tip=load.solver.body.position[3*24+1]
  const turned=body()
  // Push the free end through the attached one.
  for(let i=8;i<20;i++)turned.solver.body.position[3*i]=-.05*Math.floor(i/4)/4
  const worst=smallest(turned)
  turned.solver.body.drag=6
  run(turned.solver,900)
  t.diagnostic(JSON.stringify({error,tip,worst,after:smallest(turned)}))
  assert.ok(tip<-.005&&error<1e-3)
  assert.ok(worst<0&&smallest(turned)>.9)
  // Loads that squeeze the bar from both sides. Planted: with hardly any
  // resistance to volume change it gives way.
  const squeeze=edit=>{
    const b=body(4,300,edit)
    b.position.forEach((v,k)=>{if(k%3)b.solver.body.acceleration[k]=(.015-v)*4000})
    b.solver.body.drag=20
    run(b.solver,240)
    return 1-b.volume.measure(b.solver.body.position)/b.volume.rest
  }
  const held=squeeze(),planted=squeeze(()=>[neo_hookean({...bar(4,.03),mu:300,bulk:300})])
  t.diagnostic(JSON.stringify({held,planted}))
  assert.ok(Math.abs(held)<1e-3&&Math.abs(planted)>.05)
})

// The hard pulls an editor can give: a stall steps once over a whole second
// and stretches the bar to 13 times its length, a yank throws every vertex.
test('a one-second step or a 10 m/s blow is recovered from, and runs repeat bit for bit',t=>{
  const play=(stall,push)=>{
    const b=body()
    for(let i=0;i<b.mass.length;i++)b.solver.body.acceleration[3*i+1]=-9.81
    run(b.solver,30);b.solver.step(stall)
    b.solver.body.velocity.fill(push,12)
    b.solver.body.drag=6
    run(b.solver,360);run(b.solver,200,1/90)
    return b
  }
  const recovery=(stall,push,top_speed=10)=>{
    const b=body()
    for(let i=0;i<b.mass.length;i++)b.solver.body.acceleration[3*i+1]=-9.81
    b.solver.body.top_speed=top_speed
    run(b.solver,30);b.solver.step(stall)
    b.solver.body.velocity.fill(push,12)
    b.solver.body.drag=6
    let steps=0
    for(let i=1;i<=540;i++){
      b.solver.step(1/180)
      const reach=Math.max(...b.solver.body.position.map(Math.abs))
      if(!(reach<.2&&smallest(b)>.5))steps=i
    }
    return steps/180
  }
  const seconds=[[1,0],[1/180,10],[1,10],[1,30],[1,-20],[1,60],[1/180,60],[1/180,100]].map(([s,p])=>recovery(s,p))
  t.diagnostic('seconds to recover '+seconds.map(v=>v.toFixed(2)).join(' '))
  assert.ok(Math.max(...seconds)<1.5)
  // Planted: without the top speed the same yank runs away.
  assert.equal(recovery(1,60,Infinity),3)
  const a=play(1/180,10),b=play(1/180,10)
  assert.deepEqual(a.solver.state,b.solver.state)
  // A saved state goes on exactly like the original.
  const saved=a.solver.state.map(v=>v.slice())
  run(a.solver,20)
  const c=play(1/180,10)
  run(c.solver,3)
  c.solver.state.forEach((v,i)=>v.set(saved[i]))
  run(c.solver,20)
  assert.deepEqual(c.solver.state,a.solver.state)
  // The reading of every row, for looking into a solve.
  const [row]=a.solver.readings()
  assert.deepEqual(Object.keys(row),['term','row','vertices','idle','error','multiplier','penalty','force'])
  assert.ok(Math.abs(row.error)<1e-6&&row.multiplier===row.force)
})
