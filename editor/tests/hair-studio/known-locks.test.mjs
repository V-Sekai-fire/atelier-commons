// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// HAIR_BROWSER=1 node --test tests/hair-studio/known-locks.test.mjs
// Set HAIR_BROWSER_CHANNEL=msedge on a computer without Chrome.
import test from 'node:test'
import assert from 'node:assert/strict'
import {weld} from '../../src/hair-studio/import.js'
import {knownLocks,fittedLines,recovery,samples,objText,strays,tidy} from './truth/locks.mjs'

const good=({distance,angle,covered})=>distance[0]<7&&distance[1]<12&&angle[0]<10&&covered>.9

test('the measure accepts the known strands and rejects moved ones',()=>{
  const {positions,locks}=knownLocks(),lines=fittedLines(positions,locks)
  const exact=new Float32Array(locks*72)
  for(let i=0;i<locks;i++)for(let j=0;j<24;j++)for(let d=0;d<3;d++)
    exact[72*i+3*j+d]=lines[3*(samples*i+Math.round(j*(samples-1)/23))+d]
  assert(good(recovery(exact,lines,72,1)))
  // A planted fault: the same strands a centimetre and a half out from the head.
  const moved=exact.map((x,i)=>i%3===1?x:x+.015*Math.sign(x))
  assert(!good(recovery(moved,lines,72,1)))
})

test('vertices at one place are joined, and nothing else is',()=>{
  const {positions,indices}=knownLocks(),loose=new Float32Array(3*indices.length)
  indices.forEach((i,k)=>loose.set(positions.subarray(3*i,3*i+3),3*k))
  const mesh=weld(loose,Uint32Array.from(indices,(_,k)=>k)),places=new Set()
  for(let i=0;i<mesh.positions.length;i+=3)places.add(mesh.positions.subarray(i,i+3).join())
  assert.equal(places.size,mesh.positions.length/3)
  assert.equal(mesh.indices.length,indices.length)
  mesh.indices.forEach((i,k)=>{for(let d=0;d<3;d++)assert(mesh.positions[3*i+d]===loose[3*k+d])})
  // A mesh with nothing to join keeps its order. Both zeros are one place.
  assert.deepEqual(weld(mesh.positions,mesh.indices),mesh)
  assert.equal(weld(new Float32Array([0,0,0,-0,0,-0]),[0,1]).positions.length,3)
})
test('hair on the face and fragments are noticed',()=>{
  const strand=(y,z,step)=>Array.from({length:72},(_,k)=>[.03,y-step*Math.floor(k/3),z][k%3])
  const good=Array.from({length:40},()=>strand(1.7,.05,.01)).flat()
  assert(tidy(strays(good)))
  assert(!tidy(strays(good.concat(strand(1.55,.1,.01)))))
  assert(!tidy(strays(good.concat(...Array.from({length:8},()=>strand(1.7,.05,.001))))))
})

if(process.env.HAIR_BROWSER==='1')test('converting a mesh of known locks recovers the locks',{timeout:900000},async t=>{
  const {chromium}=await import('playwright-core')
  const {start}=await import('./page/serve.mjs')
  const server=await start()
  t.after(()=>server.close())
  const browser=await chromium.launch({channel:process.env.HAIR_BROWSER_CHANNEL||'chrome',headless:true})
  t.after(()=>browser.close())
  const page=await browser.newPage()
  await page.goto(server.url)
  await page.waitForSelector('html[data-ready=true]',{timeout:120000})
  const result=await page.evaluate(async()=>{
    const {solve,fitDefaults,fittedGeometry}=await import('/src/hair-studio/import.js')
    const {knownLocks,fittedLines,recovery}=await import('/tests/hair-studio/truth/locks.mjs')
    const mesh=knownLocks(),geometry=fittedGeometry(mesh,fitDefaults)
    const hair=await solve(geometry,fitDefaults,()=>{},new AbortController().signal)
    const lines=fittedLines(geometry.attributes.position.array,mesh.locks)
    return {guides:recovery(hair.src,lines,72,1),fibers:recovery(hair.fibers,lines)}
  })
  t.diagnostic(JSON.stringify(result))
  assert(good(result.guides),JSON.stringify(result.guides))
  assert(good(result.fibers),JSON.stringify(result.fibers))
  // The same mesh opened as a file, and as a control its loose triangles.
  const {file,loose}=await page.evaluate(async text=>{
    const {readWig,solve,solverMesh,fitDefaults,fittedGeometry}=await import('/src/hair-studio/import.js')
    const {meshSolve}=await import('/src/hair-studio/mesh-solve.js'),{compressSolve}=await import('/src/hair-studio/curves.js')
    const {fittedLines,recovery,strays,knownLocks}=await import('/tests/hair-studio/truth/locks.mjs')
    const signal=new AbortController().signal,geometry=fittedGeometry(await readWig(new File([text],'locks.obj')),fitDefaults)
    const known=knownLocks(),lines=fittedLines(fittedGeometry(known,fitDefaults).attributes.position.array,known.locks)
    const hair=await solve(geometry,fitDefaults,()=>{},signal),mesh=solverMesh(geometry)
    const p=geometry.attributes.position.array,positions=new Float32Array(p.length)
    for(let i=0;i<p.length;i+=3){positions[i]=p[i];positions[i+1]=-p[i+2];positions[i+2]=p[i+1]-1.61}
    const torn=await meshSolve({...mesh,positions,indices:new Int32Array(geometry.index.array),vertexCount:p.length/3},
      {frontAxis:4,partingMode:0,seed:317,strandCount:20000,pointsPerCurve:24,flowPrecision:2,
        rootRadiusMm:.108,tipRadiusMm:.028,volumeLoft:1,headClearanceMm:1.5,threadMode:'half'},()=>{},signal)
    return {file:{...recovery(hair.fibers,lines),...strays(hair.fibers)},loose:strays(compressSolve(torn).fibers)}
  },objText())
  t.diagnostic(JSON.stringify({file,loose}))
  assert(good(file)&&tidy(file),JSON.stringify(file))
  assert(!tidy(loose),JSON.stringify(loose))
})
