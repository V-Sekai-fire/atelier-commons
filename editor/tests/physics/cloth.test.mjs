// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {make_solver} from '../../src/physics/avbd.js'
import {membrane} from '../../src/physics/membrane.js'
import {bend,hinges_of} from '../../src/physics/bend.js'
import {make_cloth,moving_surface} from '../../src/clothing/cloth-solve.js'

// The force a term gives each vertex against the slope of its own energy.
function gradient_error(term,position){
  const count=position.length/3
  const body={position:Float64Array.from(position),mass:new Float64Array(count).fill(1),pinned:[],implicit_dt:.01,alpha:.9,gamma:.999,dt:.01}
  const energy=()=>{
    term.begin(body)
    return term.rows.error.reduce((sum,error,r)=>sum+term.stiffness[r]*error*error/2,0)
  }
  let worst=0,largest=0
  for(let i=0;i<count;i++){
    const list=[...term.vertices.keys()].filter(k=>term.vertices[k]===i),system=new Float64Array(9)
    term.begin(body);term.primal(i,list,0,list.length,system,body)
    for(let k=0;k<3;k++){
      const o=3*i+k,at=body.position[o],step=1e-6
      body.position[o]=at+step;const up=energy()
      body.position[o]=at-step;const down=energy()
      body.position[o]=at
      worst=Math.max(worst,Math.abs((up-down)/(2*step)-system[6+k]));largest=Math.max(largest,Math.abs(system[6+k]))
    }
  }
  return worst/largest
}
const crumpled=[.1,-.05,.2,.95,.12,-.1,.31,1.1,.15,.38,-.9,.34]

test('cloth rows push along the slope of their energy',()=>{
  for(const rest of [-1.2,0,7]) // tangents of half -100, 0 and 164 degrees
    assert.ok(gradient_error(bend({hinges:[0,1,2,3],rest,stiffness:2}),crumpled)<1e-8)
  const sheet={triangles:[0,1,2],material:[0,0,1,.1,.1,.9],warp:3,weft:2,shear:1}
  assert.ok(gradient_error(membrane(sheet),crumpled.slice(0,9))<1e-8)
  // Control: the same rows, judged by twice their energy.
  const right=membrane(sheet),wrong={...right,stiffness:right.stiffness.map(k=>2*k)}
  assert.ok(gradient_error(wrong,crumpled.slice(0,9))>1e-2)
})

test('shearing and bending cloth resists its own speed',()=>{
  // Over a step the loss is one more spring, from where the step began, of
  // loss / dt times the stiffness.
  const dt=.001,after=crumpled.map((x,k)=>x+.01*Math.sin(5*k))
  const push=(term,from,to,vertex)=>{
    const position=Float64Array.from(from),system=new Float64Array(9)
    const body={position,mass:new Float64Array(4).fill(1),pinned:[],implicit_dt:dt,alpha:.9,gamma:.999,dt}
    const list=[...term.vertices.keys()].filter(k=>term.vertices[k]===vertex)
    term.begin(body);position.set(to);term.primal(vertex,list,0,list.length,system,body)
    return system.slice(6)
  }
  const fold=loss=>bend({hinges:[0,1,2,3],rest:.3,stiffness:2,loss})
  const angle=loss=>membrane({triangles:[0,1,2],material:[0,0,1,.1,.1,.9],warp:0,weft:0,shear:2,loss})
  for(const [make,size] of [[fold,12],[angle,9]])for(let vertex=0;vertex<3;vertex++){
    const from=crumpled.slice(0,size),to=after.slice(0,size),row=make===fold?0:2
    const error=p=>{const term=make(0);term.begin({position:p,mass:[1,1,1,1],pinned:[],implicit_dt:dt,alpha:.9,gamma:.999,dt});return term.rows.error[row]}
    const plain=push(make(0),from,to,vertex),lossy=push(make(.01),from,to,vertex)
    const share=1+.01/dt*(1-error(from)/error(to))
    for(let k=0;k<3;k++)assert.ok(Math.abs(lossy[k]-plain[k]*share)<1e-9*(1+Math.abs(lossy[k])))
    // Control: a loss that is not there is seen.
    assert.ok(Math.hypot(...plain.map((x,k)=>x-lossy[k]))>1e-3*Math.hypot(...lossy))
    // At rest it does not push.
    push(make(0),to,to,vertex).forEach((x,k)=>assert.ok(Math.abs(x-push(make(.01),to,to,vertex)[k])<1e-9*(1+Math.abs(x))))
  }
})

// A lattice of equal triangles, as pattern-mesh.js makes, `length` along x.
function strip(length,width,h){
  const dy=h*Math.sqrt(.75),columns=Math.round(length/h)+2,rows=Math.round(width/dy),flat=[],triangles=[]
  for(let j=0;j<=rows;j++)for(let i=0;i<=columns;i++)flat.push((i-1)*h+(j%2?h/2:0),j*dy)
  const keep=(...t)=>{if(t.every(i=>flat[2*i]<length+1e-9))triangles.push(...t)}
  for(let j=0;j<rows;j++)for(let i=0;i<columns;i++){
    const a=j*(columns+1)+i,b=a+1,c=a+columns+1,d=c+1
    if(j%2){keep(a,b,d);keep(a,d,c)}else{keep(a,b,c);keep(b,d,c)}
  }
  const used=[...new Set(triangles)].sort((a,b)=>a-b),at=new Map(used.map((i,k)=>[i,k]))
  const corners=triangles.map(i=>at.get(i)),place=used.map(i=>[flat[2*i],flat[2*i+1]])
  return {triangles:corners,material:corners.flatMap(i=>place[i]),place,position:place.flatMap(([x,z])=>[x,0,z]),
    pinned:place.map(([x])=>x<1e-9),tip:place.flatMap(([x],i)=>x>length-1e-9?[i]:[])}
}
// Where the end of a heavy strip clamped level comes to rest: the exact curve.
function elastica(weight,rigidity,length){
  const run=start=>{
    let angle=0,turn=start,x=0,y=0
    const n=4000,h=length/n
    for(let i=0;i<n;i++){
      turn+=h*weight/rigidity*(length-(i+.5)*h)*Math.cos(angle)
      angle+=h*turn;x+=h*Math.cos(angle);y+=h*Math.sin(angle)
    }
    return {turn,x,y}
  }
  let low=-3*weight*length*length/rigidity,high=0
  for(let i=0;i<80;i++){const middle=(low+high)/2;if(run(middle).turn>0)high=middle;else low=middle}
  return run((low+high)/2)
}

test('a hanging strip takes the shape of the exact elastic curve',()=>{
  const wool=7e-6,length=.05
  const droop=rigidity=>{
    const s=strip(length,.02,.005)
    const fabric={density:.1876,warp:1500,weft:1500,shear:37,bend_warp:rigidity,bend_weft:rigidity,bend_bias:rigidity}
    const {body,step}=make_cloth({...s,fabric,drag:8,iterations:12})
    for(let k=0;k<1500;k++)step(1/500)
    const mean=k=>s.tip.reduce((sum,i)=>sum+body.position[3*i+k],0)/s.tip.length
    const exact=elastica(.1876*9.81,wool,length)
    return Math.hypot(mean(0)-exact.x,mean(1)-exact.y)
  }
  // The converged answer of this mesh is itself 1.1 mm from the curve.
  assert.ok(droop(wool)<.002)
  assert.ok(droop(wool*2)>.002,'control: twice the bending rigidity must be seen')
})

test('a sheet stays where it rests, at few sweeps',()=>{
  const s=strip(.09,.06,.015)
  const fabric={density:.1876,warp:1500,weft:1500,shear:37,bend_warp:7e-6,bend_weft:7e-6,bend_bias:7e-6}
  const long=make_cloth({...s,fabric,drag:8,iterations:20})
  for(let k=0;k<4000;k++)long.step(1/960)
  const rest=long.body.position.slice()
  const drift=quantum=>{
    const {body,step}=make_cloth({...s,position:rest,fabric,drag:4,iterations:2,quantum})
    for(let k=0;k<480;k++)step(1/960)
    return Math.max(...body.position.map((x,k)=>Math.abs(x-rest[k])))
  }
  assert.ok(drift(1e-12)<2e-4)
  // Control: sweeps that stop early leave an error in every step, and it adds up.
  assert.ok(drift(1e-7)>2e-4)
})

test('cloth lies on a moving skin and never under it',()=>{
  const s=strip(.09,.09,.015),triangles=Uint32Array.from([0,2,1,1,2,3])
  const floor=y=>Float32Array.from([-.3,y,-.3,.3,y,-.3,-.3,y,.3,.3,y,.3])
  const run=touch=>{
    const surface=moving_surface({positions:floor(-.02),triangles})
    const fabric={density:.14,warp:1500,weft:1500,shear:45.8,bend_warp:5e-6,bend_weft:4e-6,bend_bias:3.5e-6}
    const {body,step}=make_cloth({...s,pinned:s.pinned.map(()=>0),fabric,surface:touch&&surface,drag:2})
    let y=-.02,deepest=Infinity
    for(let k=0;k<480;k++){
      if(k>240)y+=.3/960
      surface.move(floor(y),1/960);step(1/960)
      if(k>120)for(let i=1;i<body.position.length;i+=3)deepest=Math.min(deepest,body.position[i]-y)
    }
    return deepest
  }
  assert.ok(run(true)>.0018)
  assert.ok(run(false)<0,'control: without the contact it falls through')
})

test('hinges are the shared edges, each once',()=>{
  assert.equal(hinges_of([0,1,2,2,1,3]).length,4)
  assert.equal(hinges_of([0,1,2]).length,0)
})
