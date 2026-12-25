// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../src/physics/avbd.js'
import {neo_hookean} from '../../src/physics/neo_hookean.js'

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
  const {position,tetrahedra}=bar(n,.03),elastic=neo_hookean({position,tetrahedra,mu,bulk:100*mu})
  const mass=new Float64Array(position.length/3)
  tetrahedra.forEach((ids,e)=>{for(const i of ids)mass[i]+=elastic.volume[e]*245})
  const whole=elastic.volume.reduce((a,v)=>a+v)
  const solver=make_solver({position,mass,pinned:[1,1,1,1],terms:edit([elastic]),iterations:10,gamma:.9})
  // What share of its volume the bar has lost.
  const lost=()=>1-elastic.volume.reduce((a,v,e)=>a+v*elastic.determinant(e,solver.body.position),0)/whole
  return {solver,elastic,lost,position,mass,energy(){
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
  // Before its first step a vertex has no inertia in its block: only the term.
  const solver=make_solver({position:position.map((v,i)=>v+.004*Math.sin(7*i)),mass:new Array(position.length/3).fill(1),terms:[elastic]})
  const p=solver.body.position,h=1e-6,gradient=i=>solver.block(i)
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
  assert.ok(rise<.01*first&&last<first,'rise '+rise/first)
})

test('volume holds under load, and an element turned inside out rights itself',t=>{
  const load=body(6,300)
  for(let i=0;i<load.mass.length;i++)load.solver.body.acceleration[3*i+1]=-9.81
  run(load.solver,240)
  const error=Math.abs(load.lost())
  const tip=load.solver.body.position[3*24+1]
  const turned=body()
  // Push the free end through the attached one.
  for(let i=8;i<20;i++)turned.solver.body.position[3*i]=-.05*Math.floor(i/4)/4
  const worst=smallest(turned)
  turned.solver.body.drag=6
  run(turned.solver,900)
  t.diagnostic(JSON.stringify({error,tip,worst,after:smallest(turned)}))
  assert.ok(tip<-.005&&error<.01)
  assert.ok(worst<0&&smallest(turned)>.9)
  // Loads that squeeze the bar from both sides. Planted: with hardly any
  // resistance to volume change it gives way.
  const squeeze=edit=>{
    const b=body(4,300,edit)
    b.position.forEach((v,k)=>{if(k%3)b.solver.body.acceleration[k]=(.015-v)*4000})
    b.solver.body.drag=20
    run(b.solver,240)
    return b.lost()
  }
  const held=squeeze(),planted=squeeze(()=>[neo_hookean({...bar(4,.03),mu:300,bulk:300})])
  t.diagnostic(JSON.stringify({held,planted}))
  assert.ok(Math.abs(held)<.01&&Math.abs(planted)>.05)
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
})

test('an element squeezed for a moment comes back once, and without a density rings for ever',t=>{
  const position=[0,0,0, .02,0,0, 0,.03,0, 0,0,.025],bulk=5e5,density=980
  // Shape gradients of that corner element, and the period of its breathing.
  const g=[[-1/.02,-1/.03,-1/.025],[1/.02,0,0],[0,1/.03,0],[0,0,1/.025]],sum=g.flat().reduce((s,v)=>s+v*v,0)
  const period=2*Math.PI/Math.sqrt(4*bulk*sum/density),steps=400
  const breathe=density_given=>{
    const elastic=neo_hookean({position,tetrahedra:[[0,1,2,3]],mu:0,bulk,density:density_given})
    const solver=make_solver({position:position.map((v,k)=>v+1e-3/sum*g[Math.floor(k/3)][k%3]),mass:new Array(4).fill(elastic.volume[0]*density/4),
      terms:[elastic],iterations:60,quantum:0})
    const swell=[]
    for(let i=0;i<3*steps;i++){solver.step(period/steps);swell.push((elastic.determinant(0,solver.body.position)-1)*1e3)}
    return swell
  }
  const free=breathe(0),damped=breathe(density)
  t.diagnostic(`half a period on: ${free[steps/2-1].toFixed(3)} ringing, ${damped[steps/2-1].toFixed(3)} damped; furthest past rest ${Math.min(...damped).toExponential(1)}`)
  assert.ok(free[steps/2-1]<-.97&&free[3*steps-1]>.9,'the formula gives the period, and it rings on')
  assert.ok(Math.min(...damped)>-.01&&Math.abs(damped[steps-1])<.02,'it comes to rest without swinging')
})
