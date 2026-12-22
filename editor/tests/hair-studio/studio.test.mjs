// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {mkdtemp,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {cuts,preset,settings,style,children,stride,N,validateGroom} from '../../src/hair-studio/curves.js'
import {simulate,dt,shakeForce} from '../../src/hair-studio/dynamics.js'
import {createService} from '../../services/hair-studio.mjs'
import {decodeAsset,encodeAsset} from '../../src/hair-studio/import.js'
import {example} from '../../src/hair-studio/example.js'

test('every cut has stable guide IDs, finite fibers and pinned roots during movement',()=>{
  for(const cut of Object.keys(cuts)){
    const base=preset(cut),s=settings(cut)
    const roots=base.src.filter((v,i)=>i%stride<3)
    const result=style(base,s,roots),a=children(base,result,s,1000)
    assert.ok(a.out.every(Number.isFinite))
    assert.deepEqual(a.out,children(base,result,s,1000).out)
    const sim=simulate(result,s)
    for(let j=0;j<32;j++)sim.step(dt*j,shakeForce(dt*j))
    assert.notDeepEqual(sim.p,result.out)
    assert.ok(sim.p.every(x=>Number.isFinite(x)&&Math.abs(x)<3))
    assert.deepEqual(sim.p.filter((v,i)=>i%stride<3),roots)
  }
})

test('comb edits are local and reversible and motion respects pinning',()=>{
  const base=preset('waves'),s=settings(),roots=base.src.filter((v,i)=>i%stride<3)
  const original=style(base,s,roots)
  s.edits.push({op:'Comb',t:.8,delta:[.01,0,0],hits:[[1,1]]})
  const combed=style(base,s,roots)
  assert.deepEqual(combed.out.slice(2*stride),original.out.slice(2*stride))
  assert.notDeepEqual(combed.out,original.out)
  s.edits.pop()
  assert.deepEqual(style(base,s,roots),original)
  s.edits.push({op:'Pin',t:.3,delta:[0,0,0],hits:[[0,1]]})
  assert.ok(style(base,s,roots).holds[0]>.95)
})

test('bad archive counts, missing wigs and malformed brush strokes are rejected',()=>{
  const g=settings()
  validateGroom(g,false)
  assert.throws(()=>validateGroom({...g,density:50000000},false))
  assert.throws(()=>validateGroom({...g,cut:'custom'},false))
  assert.throws(()=>validateGroom({...g,edits:[{op:'Comb'}]},false))
})

test('compact wig asset round-trips and invalid triangle references fail',()=>{
  const wig=example()
  assert.deepEqual(decodeAsset(encodeAsset(wig)),wig)
  wig.indices[0]=999999
  assert.throws(()=>decodeAsset(encodeAsset(wig)))
})

const png='data:image/png;base64,d2ln'
// The local image model, stood in for by a recorder. No model runs in these tests.
function recorder(){
  const made=[]
  const local={installed:true,ready:()=>local.installed,generate:async request=>{
    made.push(request)
    if(request.prompt.includes('fail here'))throw Error('The local image model stopped.')
    return {image:png}
  }}
  return {local,made}
}

test('a design is made once: duplicate requests share one job and a later service reads the saved record',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'forma-hair-'))
  try{
    const {local,made}=recorder()
    const service=createService(dir,local)
    assert.deepEqual(service.status,{concept:true,mannequin:'P2-20260801'})
    const payload={requestId:crypto.randomUUID(),variant:1,prompt:'test'}
    const [a,b]=await Promise.all([service.submit('concept',payload),service.submit('concept',payload)])
    assert.deepEqual(a,{image:png})
    assert.deepEqual(a,b)
    assert.equal(made.length,1)
    assert.deepEqual(a,await createService(dir,local).submit('concept',payload))
    assert.equal(made.length,1)
    // A different operation is a different design.
    await service.submit('concept',{...payload,requestId:crypto.randomUUID()})
    assert.equal(made.length,2)
    await assert.rejects(service.submit('concept',{...payload,requestId:'not-an-id'}),/Invalid operation ID/)
    await assert.rejects(service.submit('concept',{...payload,requestId:crypto.randomUUID(),variant:4}),/Invalid design request/)
    await assert.rejects(service.submit('shape',{...payload,requestId:crypto.randomUUID()}),/Unknown hair request/)
    assert.equal(made.length,2)
    // A design that failed is not reported as made when the same operation is sent again.
    const failing={requestId:crypto.randomUUID(),variant:0,prompt:'fail here'}
    await assert.rejects(service.submit('concept',failing),/stopped/)
    await assert.rejects(service.submit('concept',failing),/did not finish/)
    assert.equal(made.length,3)
  }finally{await rm(dir,{recursive:true,force:true})}
})

test('without the local image model a design request says how to get it and makes nothing',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'forma-hair-missing-'))
  try{
    const {local,made}=recorder()
    local.installed=false
    const service=createService(dir,local)
    assert.equal(service.status.concept,false)
    const payload={requestId:crypto.randomUUID(),variant:0,prompt:'waves'}
    await assert.rejects(service.submit('concept',payload),
      {message:'The local image model is not installed. Update Anime Atelier Companion on a computer with an NVIDIA GPU.'})
    assert.equal(made.length,0)
    // Nothing was reserved: the same operation succeeds once the model is there.
    local.installed=true
    assert.deepEqual(await service.submit('concept',payload),{image:png})
    assert.equal(made.length,1)
  }finally{await rm(dir,{recursive:true,force:true})}
})

test('the model receives the reference and prompt together, with the bust as a separate image',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'forma-hair-reference-'))
  try{
    const {local,made}=recorder()
    const service=createService(dir,local)
    const reference='data:image/jpeg;base64,cGhvdG8=',prompt='Keep the fringe but shorten the sides'
    for(const key of ['lime',undefined]){
      await service.submit('concept',{requestId:crypto.randomUUID(),prompt,reference,variant:0,key})
      const request=made.at(-1)
      assert.equal(request.images[0],reference)
      assert.ok(request.prompt.includes(prompt))
      assert.equal(request.images.length,key?2:1)
      assert.deepEqual([request.width,request.height],[1024,1024])
      if(key){
        assert.match(request.images[1],/^data:image\/png;base64,iVBOR/)
        assert.match(request.prompt,/Image 1 is the style reference/)
      }else assert.doesNotMatch(request.prompt,/Image 1 is the style reference/)
    }
    assert.equal(made.length,2)
    await assert.rejects(service.submit('concept',{requestId:crypto.randomUUID(),prompt,reference:'data:text/html;base64,AAAA',variant:0}),/PNG or JPEG/)
    assert.equal(made.length,2)
  }finally{await rm(dir,{recursive:true,force:true})}
})
