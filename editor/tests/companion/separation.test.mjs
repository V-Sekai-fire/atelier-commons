// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {mkdtemp,mkdir,rm,truncate,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {nativeRuntime} from '../../companion/native.mjs'
import {packageHandler} from '../../services/package-service.mjs'
import {managed,modelRoute,packageBase} from '../../services/package-catalog.mjs'
import {separationModelPath} from '../../services/separation.mjs'

const item=managed.separation
// Synthetic stand-ins only: a sparse file of the catalog size and an empty
// interpreter path. No model data is read or shipped.
async function fixture(){
  const dir=await mkdtemp(join(tmpdir(),'separation-'))
  const env={ANIME_ATELIER_PACKAGES_ROOT:join(dir,'packages'),ANIME_ATELIER_SEPARATION_HOME:join(dir,'separation'),
    PATH:'/usr/bin',GEMINI_API_KEY:'private'}
  await mkdir(env.ANIME_ATELIER_PACKAGES_ROOT,{recursive:true})
  const model=join(env.ANIME_ATELIER_PACKAGES_ROOT,item.path)
  const python=join(env.ANIME_ATELIER_SEPARATION_HOME,'env/.pixi/envs/separation-cuda/bin/python')
  return {dir,env,model,python,
    async addModel(bytes=item.bytes){await writeFile(model,'');await truncate(model,bytes)},
    async addPython(){await mkdir(join(python,'..'),{recursive:true});await writeFile(python,'')}}
}

test('the catalog pins a local-only MIT model with its revision and digest',()=>{
  assert.equal(item.local,true)
  assert.equal(item.runtime,'separation-cuda')
  assert.equal(item.license,'MIT')
  assert.equal(item.terms,'./licenses/Mel-Band-RoFormer.txt')
  assert.match(item.url,/^https:\/\/huggingface\.co\/chibifire\/mel-band-roformer-onnx\/resolve\/[0-9a-f]{40}\//)
  assert.match(item.sha256,/^[0-9a-f]{64}$/)
  assert.doesNotMatch(item.sha256,/^0+$/)
  assert.ok(item.url.includes(item.revision.slice('mel-band-roformer-'.length)))
  assert.ok(item.url.endsWith('/'+item.path))
  assert.ok(item.bytes>1e8)
})

test('missing and installed separation packages probe as expected, with env scrubbed',async()=>{
  const f=await fixture()
  try{
    const calls=[]
    const runtime=()=>nativeRuntime({platform:'linux',env:f.env,home:f.dir,probe:async command=>{
      calls.push(command);return Buffer.from('{"backend":"cuda"}\n')}})
    assert.equal((await runtime().nativeCapabilities('separation')).separation.available,false)
    await f.addModel(item.bytes+1) // wrong size: not recognised as installed
    assert.equal(await separationModelPath(f.dir,f.env),null)
    assert.equal((await runtime().nativeCapabilities('separation')).separation.available,false)
    assert.equal(calls.length,0)
    await f.addPython()
    await f.addModel()
    assert.deepEqual((await runtime().nativeCapabilities('separation')).separation,{available:true,backend:'cuda'})
    const [command]=calls
    assert.equal(command.program,f.python)
    assert.deepEqual(command.args.slice(2),['--probe','--model',f.model,'--sha256',item.sha256])
    assert.equal(command.options.env.GEMINI_API_KEY,undefined)
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('a runtime that only reaches the CPU counts as not installed',async()=>{
  const f=await fixture()
  try{
    await f.addPython();await f.addModel()
    const status=backend=>nativeRuntime({platform:'linux',env:f.env,home:f.dir,
      probe:async()=>Buffer.from(JSON.stringify({backend})+'\n')}).nativeCapabilities('separation')
    assert.equal((await status('cpu')).separation.available,false)
    assert.equal((await status('cuda')).separation.available,true)
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('Settings never serves the separation model over the package route',async()=>{
  const f=await fixture()
  const handle=packageHandler({root:f.env.ANIME_ATELIER_PACKAGES_ROOT,runtimeReady:()=>true})
  const server=http.createServer((req,res)=>handle(req,res,()=>res.writeHead(404).end())).listen(0,'127.0.0.1')
  try{
    await new Promise(r=>server.once('listening',r))
    const base='http://127.0.0.1:'+server.address().port
    assert.equal((await fetch(base+modelRoute('separation'))).status,404)
  }finally{server.close();await rm(f.dir,{recursive:true,force:true})}
})
