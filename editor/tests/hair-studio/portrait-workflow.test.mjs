// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {mkdtemp,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {createService} from '../../services/hair-studio.mjs'
import {cutBounds,cutSource} from '../../src/hair-studio/trim.js'
import {N,stride} from '../../src/hair-studio/curves.js'

test('portrait design requests a visible face and complete haircut, with only the optional reference',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'portrait-workflow-'))
  const made=[]
  let installed=true
  const local={ready:()=>installed,generate:async request=>{made.push(request);return {image:'data:image/png;base64,aGFpcg=='}}}
  try{
    const service=createService(dir,local)
    for(const reference of [undefined,'data:image/png;base64,Ym9i']){
      const input={requestId:crypto.randomUUID(),portrait:true,prompt:'Bob with a middle part',variant:1,reference}
      const count=made.length
      const result=await service.submit('concept',input)
      assert.equal(result.image,'data:image/png;base64,aGFpcg==')
      assert.equal(made.length,count+1)
      // The same operation again returns the saved portrait and makes no new one.
      assert.deepEqual(await service.submit('concept',input),result)
      assert.equal(made.length,count+1)
      const request=made.at(-1)
      assert.deepEqual(request.images,reference?[reference]:[])
      assert.deepEqual([request.width,request.height],[1024,1024])
      const text=request.prompt
      assert.match(text,/Bob with a middle part/)
      assert.match(text,/eyes, nose, mouth and chin clearly visible/)
      assert.match(text,/crown to every tip/)
      assert.equal(/Use the reference for the hairstyle only/.test(text),!!reference)
      assert.doesNotMatch(text,/blank bust|isolated wig only|invisible head form/i)
    }
    assert.equal(made.length,2)
    installed=false
    await assert.rejects(service.submit('concept',{requestId:crypto.randomUUID(),portrait:true,prompt:'Bob',variant:0}),
      /local image model is not installed/)
    assert.equal(made.length,2)
  }finally{await rm(dir,{recursive:true,force:true})}
})

test('source trim stops at first crossing, preserves knots, and resets without changing the original',()=>{
  const fibers=new Float32Array(2*stride)
  for(let j=0;j<N;j++){
    fibers.set([j*.001,1.63-j*.014,.04],3*j)
    fibers.set([.02,1.64-j*.003,.03],stride+3*j)
  }
  fibers[stride-2]=1.6
  const original=fibers.slice()
  const asset={fibers,src:fibers.slice(0,stride),links:new Uint16Array([0,0]),follicleIds:new Uint32Array([745,38])}
  const result=cutSource(asset,{endHeight:1500})
  assert(cutBounds(asset).max<1630)
  assert.deepEqual(result.fibers.slice(0,3),fibers.slice(0,3))
  assert.deepEqual(result.fibers.slice(stride),fibers.slice(stride))
  assert.deepEqual(result.src,result.fibers.slice(0,stride))
  assert.equal(result.src[stride-2],1.5)
  for(let j=0;j<10;j++)assert(result.src.includes(fibers[j*3+1]))
  const options={endHeight:1500,tipVariation:8}
  const varied=cutSource(asset,options)
  assert.notEqual(varied.src[stride-2],1.5)
  assert(Math.abs(varied.src[stride-2]-1.5)<=.008)
  assert.deepEqual(cutSource(asset,options),varied)
  assert.deepEqual(cutSource(asset,{}).fibers,original)
  assert.deepEqual(asset.fibers,original)
})
