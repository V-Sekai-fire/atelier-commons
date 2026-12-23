// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {mkdtemp,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {nativeRuntime} from '../../companion/native.mjs'

const apple={platform:'darwin',home:'/Users/Test Person',env:{PATH:'/usr/bin',SERVICE_TOKEN:'private'}}
const windows={platform:'win32',home:'C:/Users/Test Person',env:{
  LOCALAPPDATA:'C:/Users/Test Person/AppData/Local',SYSTEMROOT:'C:/Windows',
  PATH:'C:/Windows/System32',PYTHONPATH:'unsafe',SERVICE_TOKEN:'private'
}}
const backend=name=>Buffer.from(JSON.stringify({backend:name}))

test('Windows probes the same isolated environment and dispatches only the working device',async()=>{
  const calls=[]
  const {nativeCapabilities,bakeCommand}=nativeRuntime({...windows,probe:async(command,timeout)=>{
    calls.push({command,timeout})
    return backend('cuda')
  }})
  const [first,other]=await Promise.all([nativeCapabilities('garment'),nativeCapabilities('garment')])
  assert.deepEqual(first,{garment:{available:true,backend:'cuda'}})
  assert.deepEqual(first,other)
  assert.deepEqual(await nativeCapabilities('garment'),first)
  assert.equal(calls.length,1)
  const [{command,timeout}]=calls
  assert.ok(timeout>0&&timeout<=35000)
  assert.equal(command.args.at(-1),'--probe')
  assert.ok(!command.args.includes('metal'))
  const job=bakeCommand(first.garment.backend)
  assert.deepEqual(job.args.slice(-2),['--backend','cuda'])
  assert.equal(job.program,command.program)
  const root='C:\\Users\\Test Person\\AppData\\Local\\anime-atelier\\cloth-bake'
  assert.equal(job.program,root+'\\env\\.pixi\\envs\\cloth\\python.exe')
  assert.deepEqual(job.options,command.options)
  assert.equal(job.options.env.PYTHONPATH,root+'\\source;'+root+'\\metal\\src')
  assert.equal(job.options.env.SYSTEMROOT,'C:/Windows')
  assert.equal(job.options.env.SERVICE_TOKEN,undefined)
  assert.equal(job.options.windowsHide,true)
  assert.equal(bakeCommand(null,true).args.at(-1),'--progress')
})

test('Mac uses Metal only after a successful solve, falls back to a separately tested CPU',async()=>{
  for(const metal of [true,false]){
    const calls=[]
    const runtime=nativeRuntime({...apple,probe:async command=>{
      calls.push(command)
      if(command.args.includes('metal')){
        if(metal)return backend('metal')
        throw Error('MLX unavailable')
      }
      return backend('cpu')
    }})
    const {garment}=await runtime.nativeCapabilities('garment')
    assert.equal(garment.backend,metal?'metal':'cpu')
    assert.equal(calls.length,metal?1:2)
    assert.match(calls[0].program,/metal\/env\/\.pixi\/envs\/cloth-metal\/bin\/python$/)
    assert.equal(calls[0].options.env.PYTHONPATH,'')
    const job=runtime.bakeCommand(garment.backend)
    assert.equal(job.program,calls.at(-1).program)
    assert.deepEqual(job.args.slice(-2),['--backend',garment.backend])
    assert.equal(job.options.env.SERVICE_TOKEN,undefined)
  }
})

test('task-specific checks do not start other solvers and reject unsupported reports',async()=>{
  let calls=0
  const {nativeCapabilities}=nativeRuntime({...windows,probe:async()=>{calls++;return backend('metal')}})
  for(const name of ['hair','keys','mcp','lips','__proto__'])assert.deepEqual(await nativeCapabilities(name),{})
  assert.equal(calls,0)
  for(const name of ['cloth','lipsync','garment']){
    const result=await nativeCapabilities(name)
    assert.deepEqual(Object.keys(result),[name])
    assert.equal(result[name].available,false)
    assert.equal(result[name].backend,null)
    assert.ok(result[name].reason)
  }
  // Cloth and garment reach the injected probe; lip sync fails earlier because
  // the model and environment are absent, so it never starts a probe.
  assert.equal(calls,2)
})

test('lip sync refuses to run and reports unavailable when the voice model and runtime are absent',async t=>{
  const home=await mkdtemp(join(tmpdir(),'Anime Atelier lipsync test '))
  t.after(()=>rm(home,{recursive:true,force:true}))
  const env={PATH:'/usr/bin',ANIME_ATELIER_PACKAGES_ROOT:join(home,'Packages')}
  const {nativeCapabilities,lipsyncCommand}=nativeRuntime({platform:'darwin',home,env})
  await assert.rejects(lipsyncCommand(),/not installed/)
  const {lipsync}=await nativeCapabilities('lipsync')
  assert.equal(lipsync.available,false)
  assert.equal(lipsync.backend,null)
  assert.match(lipsync.reason,/Audio2Face-3D/)
  assert.ok(!lipsync.reason.includes(home))
})

test('missing native installations are isolated and do not expose local paths',async t=>{
  const home=await mkdtemp(join(tmpdir(),'Anime Atelier native test '))
  t.after(()=>rm(home,{recursive:true,force:true}))
  const {nativeCapabilities,root}=nativeRuntime({home,env:{FORMA_NEDO_HOME:join(home,'custom root')}})
  assert.equal(root,join(home,'custom root'))
  const all=await nativeCapabilities()
  assert.deepEqual(Object.keys(all),['cloth','garment','lipsync','separation','scene'])
  for(const status of Object.values(all)){
    assert.equal(status.available,false)
    assert.equal(status.backend,null)
    assert.ok(status.reason&&!status.reason.includes(home))
  }
})

test('Apple Silicon validates the pullover optimizer independently of pattern Metal',async()=>{
  for(const mode of ['metal','missing','mismatch','unavailable']){
    const calls=[]
    const runtime=nativeRuntime({...apple,arch:'arm64',probe:async command=>{
      calls.push(command)
      if(command.args.includes('--metal-optimizer')){
        if(mode==='metal')return backend('metal')
        if(mode==='mismatch')return backend('cpu')
        throw Error('MLX unavailable')
      }
      if(mode==='unavailable')throw Error('Native unavailable')
      return backend('cpu')
    }})
    const {cloth}=await runtime.nativeCapabilities('cloth')
    assert.equal(cloth.backend,mode==='metal'?'metal':mode==='unavailable'?null:'cpu')
    assert.equal(cloth.available,mode!=='unavailable')
    assert.equal(calls.length,mode==='metal'?1:2)
    assert.deepEqual(calls[0].args.slice(-2),['--metal-optimizer','--probe'])
    assert.equal(calls[0].options.env.SERVICE_TOKEN,undefined)
    assert.match(calls[0].program,/cloth-bake\/env\/\.pixi\/envs\/cloth\/bin\/python$/)
    if(!cloth.available)continue
    const job=runtime.bakeCommand(null,true,cloth.backend)
    assert.equal(job.program,calls.at(-1).program)
    assert.deepEqual(job.options,calls.at(-1).options)
    assert.deepEqual(job.args.slice(0,-1),calls.at(-1).args.slice(0,-1))
    assert.equal(job.args.at(-1),'--progress')
    assert.ok(!runtime.bakeCommand('metal').args.includes('--metal-optimizer'))
  }
})

test('Intel and Windows run the CPU tailored probe without the Apple module',async()=>{
  for(const platform of [apple,windows]){
    const runtime=nativeRuntime({...platform,arch:'x64',probe:async command=>{
      assert.equal(command.args.includes('--metal-optimizer'),false)
      return backend('cpu')
    }})
    assert.equal((await runtime.nativeCapabilities('cloth')).cloth.backend,'cpu')
  }
})
