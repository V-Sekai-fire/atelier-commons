// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {readFile,mkdtemp,mkdir,rm,truncate,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {nativeRuntime} from '../../companion/native.mjs'
import {packageHandler} from '../../services/package-service.mjs'
import {managed,modelRoute,packageBase} from '../../services/package-catalog.mjs'
import {installLipsyncShapes,lipsyncModelPath,lipsyncShapes} from '../../services/lipsync.mjs'
import {voiceService} from '../../services/speech.mjs'
import {defaultPerformance,isPerformance,performances} from '../../services/performances.mjs'

const item=managed.lipsync
// Synthetic stand-ins only: a sparse file of the catalog size and an empty
// interpreter path. No model data is read or shipped.
async function fixture(){
  const dir=await mkdtemp(join(tmpdir(),'lipsync-'))
  const env={ANIME_ATELIER_PACKAGES_ROOT:join(dir,'packages'),ANIME_ATELIER_VOICE_HOME:join(dir,'voice'),
    PATH:'/usr/bin',SERVICE_TOKEN:'private'}
  await mkdir(env.ANIME_ATELIER_PACKAGES_ROOT,{recursive:true})
  const model=join(env.ANIME_ATELIER_PACKAGES_ROOT,item.path)
  const python=join(env.ANIME_ATELIER_VOICE_HOME,'env/.pixi/envs/voice/bin/python')
  return {dir,env,model,python,
    async addModel(bytes=item.bytes){await writeFile(model,'');await truncate(model,bytes)},
    async addPython(){await mkdir(join(python,'..'),{recursive:true});await writeFile(python,'')}}
}

test('the catalog pins the publisher’s own model with its revision, digest and license',async()=>{
  assert.equal(item.local,true)
  assert.equal(item.license,'NVIDIA Open Model License')
  const notice=await readFile(new URL('../../public/'+item.terms.slice(2),import.meta.url),'utf8')
  assert.match(notice,/^Notice\n\nLicensed by NVIDIA Corporation under the NVIDIA Open Model License\n/)
  assert.ok(notice.includes(item.url.slice(0,item.url.lastIndexOf('/')+1)))
  const script=await readFile(new URL('../../scripts/speech/a2f.py',import.meta.url),'utf8')
  for(const file of [item,...lipsyncShapes])assert.ok(notice.includes(file.bytes+' bytes · SHA256 '+file.sha256),file.path)
  // The runner checks the same shape files, and they come from the network's revision.
  for(const file of lipsyncShapes)assert.ok(script.includes(file.sha256)&&file.url.startsWith(item.url.slice(0,item.url.lastIndexOf('/')+1)))
  assert.match(item.url,/^https:\/\/huggingface\.co\/nvidia\/Audio2Face-3D-v3\.0\/resolve\/[0-9a-f]{40}\//)
  assert.match(item.sha256,/^[0-9a-f]{64}$/)
  assert.ok(item.url.includes(item.revision.slice('audio2face-3d-v3-'.length)))
})

test('missing, wrong-size and installed lip sync packages probe as expected',async()=>{
  const f=await fixture()
  try{
    const calls=[]
    const runtime=()=>nativeRuntime({platform:'linux',env:f.env,home:f.dir,probe:async command=>{
      calls.push(command);return Buffer.from('{"backend":"cpu"}\n')}})
    assert.equal((await runtime().nativeCapabilities('lipsync')).lipsync.available,false)
    await f.addPython()
    await f.addModel(item.bytes-1)
    assert.equal(await lipsyncModelPath(f.dir,f.env),null)
    assert.equal((await runtime().nativeCapabilities('lipsync')).lipsync.available,false)
    assert.equal(calls.length,0)
    await f.addModel()
    assert.deepEqual((await runtime().nativeCapabilities('lipsync')).lipsync,{available:true,backend:'cpu'})
    const [command]=calls
    assert.equal(command.program,f.python)
    assert.deepEqual(command.args.slice(2),['--probe','--model',f.model,'--sha256',item.sha256,'--performance',defaultPerformance])
    assert.equal(command.options.env.SERVICE_TOKEN,undefined)
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('a CUDA voice runtime is preferred when installed, and its GPU probe is accepted',async()=>{
  const f=await fixture()
  try{
    await f.addPython();await f.addModel()
    const cuda=f.python.replace('/envs/voice/','/envs/voice-cuda/')
    assert.notEqual(cuda,f.python)
    const status=async backend=>{
      const calls=[]
      const state=await nativeRuntime({platform:'linux',env:f.env,home:f.dir,probe:async command=>{
        calls.push(command);return Buffer.from(JSON.stringify({backend})+'\n')}}).nativeCapabilities('lipsync')
      return {...state.lipsync,program:calls[0]?.program}
    }
    assert.deepEqual(await status('cpu'),{available:true,backend:'cpu',program:f.python})
    await mkdir(join(cuda,'..'),{recursive:true});await writeFile(cuda,'')
    assert.deepEqual(await status('cuda'),{available:true,backend:'cuda',program:cuda})
    // Control: a backend that is neither is refused.
    assert.equal((await status('metal')).available,false)
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('Settings lists lip sync only with its model and runtime, and never serves the model',async()=>{
  const f=await fixture()
  let ready=false
  const handle=packageHandler({root:f.env.ANIME_ATELIER_PACKAGES_ROOT,runtimeReady:()=>ready})
  const server=http.createServer((req,res)=>handle(req,res,()=>res.writeHead(404).end())).listen(0,'127.0.0.1')
  try{
    await new Promise(r=>server.once('listening',r))
    const base='http://127.0.0.1:'+server.address().port
    const installed=async()=>(await (await fetch(base+packageBase)).json()).installed.includes('lipsync')
    assert.equal(await installed(),false)
    await f.addModel(item.bytes+1)
    ready=true
    assert.equal(await installed(),false)
    await f.addModel()
    ready=false
    assert.equal(await installed(),false)
    ready=true
    assert.equal(await installed(),true)
    assert.equal((await fetch(base+modelRoute('lipsync'))).status,404)
  }finally{server.close();await rm(f.dir,{recursive:true,force:true})}
})

test('the bake script knows exactly the performances the editor offers, and none uses the model’s own names',async()=>{
  const script=await readFile(new URL('../../scripts/speech/a2f.py',import.meta.url),'utf8')
  const table=script.slice(script.indexOf('PERFORMANCES = {'),script.indexOf('}\n',script.indexOf('PERFORMANCES = {')))
  assert.deepEqual([...table.matchAll(/^    "([a-z]+)":/gm)].map(m=>m[1]),performances.map(p=>p.id))
  const own=/claire|james|mark|amazement|anger|cheekiness|disgust|fear|grief|\bjoy\b|pain|sadness/i
  for(const {id,name,hint} of performances)assert.doesNotMatch([id,name,hint].join(' '),own)
  assert.equal(new Set(performances.map(p=>p.name)).size,performances.length)
  assert.equal(isPerformance('neutral'),false)
})

test('the face shapes are fetched beside the network, once',async()=>{
  const f=await fixture()
  try{
    await f.addModel()
    const fetched=[],download=async(path,file)=>{fetched.push(file.path);await writeFile(path,'');await truncate(path,file.bytes)}
    await installLipsyncShapes(f.model,{download})
    assert.deepEqual(fetched,lipsyncShapes.map(s=>s.path))
    await installLipsyncShapes(f.model,{download})
    assert.equal(fetched.length,2)
    // Control: a file of the wrong size is fetched again.
    await truncate(join(f.model,'..',lipsyncShapes[1].path),5)
    await installLipsyncShapes(f.model,{download})
    assert.equal(fetched.length,3)
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('an unknown performance is refused before anything runs',async()=>{
  const routes=new Map()
  voiceService.configureServer({middlewares:{use:(route,handle)=>routes.set(route,handle)}})
  const server=http.createServer((req,res)=>routes.get('/api/voice/lipsync')(req,res)).listen(0,'127.0.0.1')
  try{
    await new Promise(r=>server.once('listening',r))
    const ask=async id=>{
      const r=await fetch('http://127.0.0.1:'+server.address().port,{method:'POST',body:new Uint8Array(4),
        headers:{'Content-Type':'application/octet-stream','X-Atelier':id}})
      return [r.status,await r.text()]
    }
    assert.deepEqual(await ask('neutral'),[400,'Unknown performance.'])
    // Control: a known one gets past that check, to the missing model or the short recording.
    assert.notEqual((await ask(defaultPerformance))[1],'Unknown performance.')
  }finally{server.close()}
})
