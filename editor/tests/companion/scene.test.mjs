// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {chmod,mkdtemp,mkdir,rm,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {dirname,join} from 'node:path'
import {nativeRuntime} from '../../companion/native.mjs'
import {sceneArgs,sceneProgram,sceneRuntimeReady} from '../../services/scene.mjs'

// Synthetic stand-ins only: a script in place of the program.
async function fixture(){
  const dir=await mkdtemp(join(tmpdir(),'scene-'))
  const env={ANIME_ATELIER_SCENE_HOME:join(dir,'scene'),PATH:'/usr/bin:/bin',SERVICE_TOKEN:'private'}
  const {program,guest}=sceneProgram(env,'linux')
  return {dir,env,program,guest,async install(script='#!/bin/sh\ncat\n'){
    for(const file of [program,guest])await mkdir(dirname(file),{recursive:true})
    await writeFile(program,script);await chmod(program,0o755);await writeFile(guest,'')
  }}
}

test('the scene exporter needs both of its files, and probes with a scrubbed environment',async()=>{
  const f=await fixture()
  try{
    const calls=[]
    const status=async gpu=>(await nativeRuntime({platform:'linux',env:f.env,home:f.dir,probe:async command=>{
      calls.push(command);return Buffer.from(JSON.stringify({gpu})+'\n')}}).nativeCapabilities('scene')).scene
    assert.equal((await status('A GPU')).available,false)
    assert.equal(calls.length,0)
    await f.install()
    await rm(f.guest)
    assert.equal(sceneRuntimeReady(f.env,'linux'),false)
    await f.install()
    assert.deepEqual(await status('A GPU'),{available:true,backend:'vulkan'})
    assert.equal(calls[0].program,f.program)
    assert.deepEqual(calls[0].args,['--probe'])
    assert.equal(calls[0].options.env.SERVICE_TOKEN,undefined)
    assert.equal((await status('')).available,false,'no GPU counts as not installed')
  }finally{await rm(f.dir,{recursive:true,force:true})}
})
test('the program gets its guest and a cache beside the environment',()=>{
  const env={ANIME_ATELIER_SCENE_HOME:'/data/scene'}
  assert.deepEqual(sceneArgs('calls',env,'linux'),['--cache','/data/scene/gpu-cache.bin','/data/scene/env/.pixi/envs/scene/share/scene-bake/scene-guest.elf'])
  assert.match(sceneProgram(env,'win32').program,/scene-bake\.exe$/)
})
test('the scene route streams the calls in and the scene out',{skip:process.platform==='win32'},async()=>{
  const f=await fixture()
  const before=process.env.ANIME_ATELIER_SCENE_HOME
  process.env.ANIME_ATELIER_SCENE_HOME=f.env.ANIME_ATELIER_SCENE_HOME
  const {voiceService}=await import('../../services/speech.mjs')
  const layers=[]
  voiceService.configureServer({middlewares:{use:(path,layer)=>layers.push((req,res,next)=>req.url===path?layer(req,res,next):next())}})
  const server=http.createServer((req,res)=>{let i=0;const next=()=>layers[i]?layers[i++](req,res,next):res.writeHead(404).end();next()}).listen(0,'127.0.0.1')
  try{
    await new Promise(r=>server.once('listening',r))
    const url='http://127.0.0.1:'+server.address().port+'/api/godot/scene'
    const headers={'Content-Type':'application/octet-stream','X-Forma':'1','X-Atelier':'1'}
    const body=Uint8Array.from({length:4096},(_,i)=>i),post=(options={})=>fetch(url,{method:'POST',headers,body,...options})
    const missing=await post()
    assert.ok(missing.status>=400);assert.match(await missing.text(),/not installed/)
    await f.install()
    const done=await post()
    assert.equal(done.status,200)
    assert.deepEqual(new Uint8Array(await done.arrayBuffer()),body)
    assert.equal((await post({headers:{...headers,Origin:'https://example.com'}})).status,403)
    assert.equal((await post({headers:{...headers,'Content-Type':'text/plain'}})).status,400)
    await f.install('#!/bin/sh\ncat >/dev/null\necho loading >&2\necho cannot read the calls >&2\nexit 3\n')
    const failed=await post()
    assert.equal(failed.status,500);assert.equal(await failed.text(),'The Godot scene could not be built: cannot read the calls')
    await f.install('#!/bin/sh\ncat >/dev/null\nexit 3\n')
    assert.match(await (await post()).text(),/Godot scene could not be built\. Check the Companion log\./,'a silent failure still points at the log')
  }finally{
    server.close();server.closeAllConnections()
    if(before===undefined)delete process.env.ANIME_ATELIER_SCENE_HOME;else process.env.ANIME_ATELIER_SCENE_HOME=before
    await rm(f.dir,{recursive:true,force:true})
  }
})
test('a failed bake is explained by the last line its program wrote',async()=>{
  const {lastLine}=await import('../../services/speech.mjs')
  assert.equal(lastLine('loading\r\ncannot read the calls\n\n'),'cannot read the calls')
  assert.equal(lastLine(' \n'),'')
  assert.equal(lastLine('x'.repeat(900)).length,300,'a long line is cut')
})
