// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// HAIR_BROWSER=1 node --test tests/hair-studio/known-locks.test.mjs
// Set HAIR_BROWSER_CHANNEL=msedge on a computer without Chrome.
import test from 'node:test'
import assert from 'node:assert/strict'
import {knownLocks,fittedLines,recovery,samples} from './truth/locks.mjs'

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
})
