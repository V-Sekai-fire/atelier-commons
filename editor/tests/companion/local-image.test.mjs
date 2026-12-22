// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {EventEmitter} from 'node:events'
import {PassThrough} from 'node:stream'
import {mkdtemp,mkdir,readFile,rm,truncate,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {dirname,join} from 'node:path'
import {createLocalImage,sharedLocalImage,downloadLocalImage,localImagePresent,localImageReady,localImageRoot} from '../../services/local-image.mjs'
import {localImageAssets,localImageBytes,localImageSources} from '../../services/local-image-assets.mjs'
import {createService} from '../../services/hair-studio.mjs'

// Synthetic stand-ins only: sparse files of the pinned sizes, an empty
// interpreter path and a fake worker. No model data is read or shipped.
async function fixture(){
  const dir=await mkdtemp(join(tmpdir(),'local-image-'))
  const env={ANIME_ATELIER_PACKAGES_ROOT:join(dir,'packages'),ANIME_ATELIER_LOCAL_IMAGE_HOME:join(dir,'home'),PATH:'/usr/bin',SERVICE_TOKEN:'private'}
  const root=localImageRoot(dir,env)
  const python=join(env.ANIME_ATELIER_LOCAL_IMAGE_HOME,'env/.pixi/envs/image-cuda/bin/python')
  const sparse=async(path,bytes)=>{await mkdir(dirname(path),{recursive:true});await writeFile(path,'');await truncate(path,bytes)}
  return {dir,env,root,python,
    async addFiles(skip){for(const file of localImageAssets)if(file.path!==skip)await sparse(join(root,file.path),file.bytes)},
    async addManifest(){await writeFile(join(root,'manifest.json'),'{"files":[]}')},
    async addPython(){await mkdir(dirname(python),{recursive:true});await writeFile(python,'')}}
}
const png='data:image/png;base64,'+Buffer.from([0x89,0x50,0x4e,0x47,...new Array(120).fill(0)]).toString('base64')

test('every file is pinned at its publisher by revision, size and digest',()=>{
  assert.equal(localImageAssets.length,29)
  assert.equal(localImageAssets.reduce((n,file)=>n+file.bytes,0),localImageBytes)
  const repos=localImageSources.map(source=>source.url+'/resolve/'+source.revision+'/')
  for(const file of localImageAssets){
    assert.match(file.url,/^https:\/\/huggingface\.co\/(Qwen|unsloth|lightx2v)\/[\w.-]+\/resolve\/[0-9a-f]{40}\//)
    assert.ok(repos.some(prefix=>file.url.startsWith(prefix)),file.url)
    assert.match(file.sha256,/^[0-9a-f]{64}$/)
    assert.doesNotMatch(file.sha256,/^0+$/)
    assert.ok(file.bytes>0&&!file.path.includes('..')&&!file.path.startsWith('/'))
  }
  assert.ok(localImageSources.every(source=>source.license==='Apache 2.0'))
  assert.equal(new Set(localImageAssets.map(file=>file.path)).size,localImageAssets.length)
})

test('the package is present only with every file at its size and the manifest written last',async()=>{
  const f=await fixture()
  try{
    assert.equal(localImagePresent(f.dir,f.env),false)
    await f.addFiles(localImageAssets[3].path)
    await f.addManifest()
    assert.equal(localImagePresent(f.dir,f.env),false) // one file missing
    await f.addFiles()
    await rm(join(f.root,'manifest.json'))
    assert.equal(localImagePresent(f.dir,f.env),false) // no manifest: a download that did not finish
    await f.addManifest()
    assert.equal(localImagePresent(f.dir,f.env),true)
    assert.equal(localImageReady(f.dir,f.env),false) // no interpreter yet
    await f.addPython()
    assert.equal(localImageReady(f.dir,f.env),true)
    await truncate(join(f.root,localImageAssets[0].path),localImageAssets[0].bytes+1)
    assert.equal(localImageReady(f.dir,f.env),false) // wrong size
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

test('the download fetches only what is missing, then writes the manifest',async()=>{
  const f=await fixture()
  try{
    await f.addFiles(localImageAssets[5].path)
    const fetched=[],seen=[]
    await downloadLocalImage({home:f.dir,env:f.env,progress:(bytes,total)=>seen.push([bytes,total]),
      download:async(path,file,update)=>{fetched.push(file.path);await writeFile(path,'');await truncate(path,file.bytes);update(file.bytes)}})
    assert.deepEqual(fetched,[localImageAssets[5].path])
    assert.deepEqual(seen.at(-1),[localImageBytes,localImageBytes])
    const manifest=JSON.parse(await readFile(join(f.root,'manifest.json'),'utf8'))
    assert.equal(manifest.files.length,localImageAssets.length)
    assert.equal(localImagePresent(f.dir,f.env),true)
    // A failed download leaves no manifest behind.
    const g=await fixture()
    try{
      await assert.rejects(downloadLocalImage({home:g.dir,env:g.env,download:async()=>{throw Error('offline')}}),/offline/)
      assert.equal(localImagePresent(g.dir,g.env),false)
    }finally{await rm(g.dir,{recursive:true,force:true})}
  }finally{await rm(f.dir,{recursive:true,force:true})}
})

// A worker that speaks the runner's protocol: one JSON line in, one out.
function fakeWorker(reply){
  const calls=[]
  const spawner=(program,args,options)=>{
    const child=new EventEmitter()
    child.stdin=new PassThrough();child.stdout=new PassThrough();child.stderr=new PassThrough()
    child.kill=()=>{child.killed=true;child.stdout.end();child.emit('close',0)}
    calls.push({program,args,options,child,requests:[]})
    const jobs=args[args.indexOf('--jobs')+1]
    let rest=''
    child.stdin.on('data',async chunk=>{
      rest+=chunk
      for(let at;(at=rest.indexOf('\n'))>=0;){
        const request=JSON.parse(rest.slice(0,at));rest=rest.slice(at+1)
        calls.at(-1).requests.push(request)
        child.stdout.write(JSON.stringify(await reply(request,jobs))+'\n')
      }
    })
    setImmediate(()=>child.stdout.write('{"ready":true}\n'))
    return child
  }
  return {spawner,calls}
}

test('requests go to one kept worker with a scrubbed environment, and bad replies are refused',async()=>{
  const f=await fixture()
  await f.addFiles();await f.addManifest();await f.addPython()
  const worker=fakeWorker(async(request,jobs)=>{
    if(request.prompt==='fail')return {id:request.id,error:'Invalid prompt'}
    await writeFile(join(jobs,request.out),request.prompt==='empty'?'':Buffer.from(png.split(',')[1],'base64'))
    return {id:request.id,ok:true,seconds:1}
  })
  const local=createLocalImage({env:f.env,home:f.dir,platform:'linux',spawner:worker.spawner,log:{}})
  try{
    assert.equal(local.ready(),true)
    const first=await local.generate({prompt:'a wig',images:[png,png]})
    assert.equal(first.image,png)
    await local.generate({prompt:'again'})
    assert.equal(worker.calls.length,1) // kept between requests
    const [call]=worker.calls
    assert.equal(call.program,f.python)
    assert.deepEqual(call.args.slice(2,5),['--serve','--root',f.root])
    assert.equal(call.options.env.SERVICE_TOKEN,undefined)
    assert.equal(call.options.env.HF_HUB_OFFLINE,'1')
    const [request]=call.requests
    assert.equal(request.images.length,2)
    assert.ok(request.images.every(name=>!/[\\/]/.test(name)))
    assert.deepEqual([request.width,request.height],[1024,1024])
    await assert.rejects(local.generate({prompt:'fail'}),/Invalid prompt/)
    await assert.rejects(local.generate({prompt:'empty'}),/no usable image/)
    await assert.rejects(local.generate({prompt:'x',images:['data:text/html;base64,AAAA']}),/PNG or JPEG/)
  }finally{local.close();await rm(f.dir,{recursive:true,force:true})}
})

test('hair and lips share one worker, so the model is loaded once',()=>{
  const first=sharedLocalImage({log:{}})
  assert.equal(sharedLocalImage({log:{}}),first)
  assert.equal(sharedLocalImage(),first)
  assert.deepEqual(Object.keys(first),['ready','generate','close'])
  assert.notEqual(createLocalImage({log:{}}),first)
  first.close()
})

test('hair designs are made here when the model is installed, and say how to get it when it is not',async t=>{
  const dir=await mkdtemp(join(tmpdir(),'hair-local-'))
  // Nothing may leave this computer: any network request fails the test.
  const network=t.mock.method(globalThis,'fetch',async()=>{throw Error('network')})
  try{
    const made=[]
    let installed=true
    const local={ready:()=>installed,generate:async request=>{made.push(request);return {image:png}}}
    const service=()=>createService(join(dir,String(Math.random())),local)
    const input=()=>({requestId:crypto.randomUUID(),prompt:'short copper bob',variant:0,portrait:true})
    assert.deepEqual(service().status,{concept:true,mannequin:'P2-20260801'})
    assert.deepEqual(await service().submit('concept',input()),{image:png})
    assert.equal(made.length,1)
    assert.match(made[0].prompt,/short copper bob/)
    assert.deepEqual(made[0].images,[])
    // A mannequin view passes the blank bust as an input image.
    await service().submit('concept',{...input(),portrait:false,key:'lime',view:'front'})
    assert.equal(made[1].images.length,1)
    // Not installed: the message says how to get it, and no local call is made.
    installed=false
    assert.equal(service().status.concept,false)
    await assert.rejects(service().submit('concept',input()),
      {message:'The local image model is not installed. Update Anime Atelier Companion on a computer with an NVIDIA GPU.'})
    assert.equal(made.length,2)
    assert.equal(network.mock.callCount(),0)
  }finally{await rm(dir,{recursive:true,force:true})}
})
