// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The local image model: Qwen-Image-Edit-2511 (4-bit GGUF, 4-step Lightning
// LoRA) plus a private CUDA Python runtime. It makes hair designs, portraits,
// mannequin views and lip relief on this computer. The files and
// the runtime live in the user's data directory, never in the release. It needs
// an NVIDIA GPU: a runtime that can only reach the CPU counts as not installed.
import {spawn} from 'node:child_process'
import {randomUUID} from 'node:crypto'
import {existsSync,statSync} from 'node:fs'
import {mkdir,mkdtemp,readFile,rm,stat,writeFile} from 'node:fs/promises'
import {homedir} from 'node:os'
import {join,resolve,dirname} from 'node:path'
import {createInterface} from 'node:readline'
import {fileURLToPath} from 'node:url'
import {installManagedPython,managedPython,condaLibraryPath} from './managed-python.mjs'
import {localImageAssets} from './local-image-assets.mjs'
import {downloadVerified} from './package-download.mjs'
import {dataHome} from './paths.mjs'
import {companionPaths} from './companion-install.mjs'

const here=dirname(fileURLToPath(import.meta.url))
export const localImageRunner=resolve(here,'../scripts/image/qwen_edit.py')

export function localImageHome(env=process.env,platform=process.platform){
  return env.ANIME_ATELIER_LOCAL_IMAGE_HOME?resolve(env.ANIME_ATELIER_LOCAL_IMAGE_HOME):join(dataHome(env,platform),'local-image')
}
export function localImagePython(env=process.env,platform=process.platform){
  return managedPython(localImageHome(env,platform),platform,'image-cuda')
}
// The model files sit with the other downloaded packages.
export function localImageRoot(home=homedir(),env=process.env){
  return join(env.ANIME_ATELIER_PACKAGES_ROOT||companionPaths(home,env).root,'local-image')
}
const manifest=root=>join(root,'manifest.json')

// Presence is cheap: sizes only. Each file's SHA-256 is checked when it is
// downloaded, and the manifest is written after the last one passes.
export function localImagePresent(home=homedir(),env=process.env){
  const root=localImageRoot(home,env)
  try{
    if(!statSync(manifest(root)).isFile())return false
    return localImageAssets.every(file=>statSync(join(root,file.path)).size===file.bytes)
  }catch{return false}
}
export const localImageRuntimeReady=(env=process.env)=>existsSync(localImagePython(env))
export const localImageReady=(home=homedir(),env=process.env)=>localImageRuntimeReady(env)&&localImagePresent(home,env)

export function localImageProject(){
  return {manifest:join(here,'python','pixi.toml'),lock:join(here,'python','pixi.lock'),
    env:'image-cuda',message:'Installing the image runtime with NVIDIA CUDA'}
}
export const localImageArgs=(mode,root,jobs)=>['-B',localImageRunner,mode,'--root',root,...(jobs?['--jobs',jobs]:[])]

// Download what is missing, each file checked by size and SHA-256, then write
// the manifest the runner reads. `progress(bytes,total)` counts every file.
export async function downloadLocalImage({home=homedir(),env=process.env,progress=()=>{},signal,download=downloadVerified}={}){
  const root=localImageRoot(home,env)
  const total=localImageAssets.reduce((n,file)=>n+file.bytes,0)
  let done=0
  for(const file of localImageAssets){
    const path=join(root,file.path)
    let present=false
    try{present=(await stat(path)).size===file.bytes}catch{}
    if(!present){
      await mkdir(dirname(path),{recursive:true})
      const before=done
      await download(path,file,bytes=>progress(before+bytes,total),signal)
    }
    done+=file.bytes
    progress(done,total)
  }
  await writeFile(manifest(root),JSON.stringify({files:localImageAssets.map(({path,bytes})=>({path,bytes}))}))
  return root
}

// Runs after the download. The self-test makes one small image on the GPU.
export async function installLocalImageRuntime(root,{progress=()=>{},signal,env=process.env}={}){
  const home=localImageHome(env)
  return installManagedPython(home,{progress,signal,project:localImageProject,async check({python,run}){
    const report=JSON.parse((await run(python,localImageArgs('--probe',root),900000)).split('\n').at(-1))
    if(report.backend==='cpu'){
      await rm(join(home,'env'),{recursive:true,force:true,maxRetries:3})
      throw Error('The local image model needs an NVIDIA GPU, and this computer did not offer one. It was not installed.')
    }
    if(report.backend!=='cuda')throw Error('The image runtime failed its self-test.')
    return report.backend
  }})
}

const data=x=>{
  const m=typeof x==='string'&&x.match(/^data:image\/(png|jpeg);base64,([\w+/=]+)$/)
  if(!m||m[2].length>26e6)throw Error('Choose a PNG or JPEG under 19 MB.')
  return Buffer.from(m[2],'base64')
}

// One worker is kept between requests: loading the model takes over a minute.
// It is let go after a quiet spell so the card is free for other work.
export function createLocalImage({env=process.env,home=homedir(),platform=process.platform,spawner=spawn,idle=300000,log=console}={}){
  let worker=null,timer=null,queue=Promise.resolve()
  const ready=()=>localImageReady(home,env)
  function close(){
    clearTimeout(timer)
    const w=worker
    worker=null
    if(!w)return
    for(const [,job] of w.pending)job.reject(Error('The local image model stopped.'))
    w.pending.clear()
    w.child.stdin.end()
    w.child.kill()
  }
  async function start(){
    const program=localImagePython(env,platform)
    const parent=join(localImageHome(env,platform),'jobs')
    await mkdir(parent,{recursive:true,mode:0o700})
    const jobs=await mkdtemp(join(parent,'j-'))
    // Deliberately a short environment: no tokens or keys reach the runner.
    const base={PATH:condaLibraryPath(program,env.PATH||''),HF_HUB_OFFLINE:'1',TRANSFORMERS_OFFLINE:'1',
      ...(env.CUDA_VISIBLE_DEVICES===undefined?{}:{CUDA_VISIBLE_DEVICES:env.CUDA_VISIBLE_DEVICES}),
      ...(platform==='win32'?{SystemRoot:env.SystemRoot||'C:\\Windows',TEMP:jobs,TMP:jobs,USERPROFILE:jobs}:{HOME:jobs,TMPDIR:jobs})}
    const child=spawner(program,localImageArgs('--serve',localImageRoot(home,env),jobs),{env:base,windowsHide:true,stdio:['pipe','pipe','pipe']})
    const w={child,jobs,pending:new Map(),up:null}
    w.up=new Promise((res,rej)=>{w.ready=res;w.fail=rej})
    child.stderr.on('data',buf=>log.warn?.(buf.toString().slice(0,800)))
    child.on('error',()=>w.fail(Error('Unable to start the local image model.')))
    child.on('close',()=>{
      w.fail(Error('The local image model stopped while loading. Check the Companion log.'))
      for(const [,job] of w.pending)job.reject(Error('The local image model stopped.'))
      w.pending.clear()
      if(worker===w)worker=null
      rm(jobs,{recursive:true,force:true}).catch(()=>{})
    })
    child.stdin.on('error',()=>{})
    createInterface({input:child.stdout}).on('line',line=>{
      let event
      try{event=JSON.parse(line)}catch{return}
      if(event.ready)return w.ready()
      const job=w.pending.get(event.id)
      if(!job)return
      w.pending.delete(event.id)
      if(event.ok)job.resolve(event)
      else job.reject(Error(typeof event.error==='string'?event.error:'The local image model could not make this image.'))
    })
    w.up.catch(()=>{})
    return w
  }
  // images: data URLs (PNG or JPEG), at most three. Resolves to a PNG data URL.
  function generate({prompt,images=[],width=1024,height=1024,seed=0},signal){
    const task=queue.then(async()=>{
      signal?.throwIfAborted()
      if(!ready())throw Error('The local image model is not installed.')
      clearTimeout(timer)
      if(!worker)worker=await start()
      const w=worker
      await w.up
      const id=randomUUID(),names=[]
      try{
        for(const [i,image] of images.entries()){
          names.push('in-'+id+'-'+i+'.img')
          await writeFile(join(w.jobs,names[i]),data(image),{mode:0o600})
        }
        const out='out-'+id+'.png'
        const done=new Promise((resolve,reject)=>w.pending.set(id,{resolve,reject}))
        const limit=setTimeout(()=>{if(worker===w)close()},600000)
        const stop=()=>{if(worker===w)close()}
        signal?.addEventListener('abort',stop,{once:true})
        try{
          w.child.stdin.write(JSON.stringify({id,prompt,images:names,width,height,seed,out})+'\n')
          await done
        }finally{
          clearTimeout(limit)
          signal?.removeEventListener('abort',stop)
        }
        const bytes=await readFile(join(w.jobs,out))
        if(bytes.length<100||bytes.toString('latin1',1,4)!=='PNG')throw Error('The local image model returned no usable image.')
        await rm(join(w.jobs,out),{force:true})
        return {image:'data:image/png;base64,'+bytes.toString('base64')}
      }finally{
        for(const name of names)await rm(join(w.jobs,name),{force:true}).catch(()=>{})
        if(worker===w)timer=setTimeout(close,idle)
      }
    })
    queue=task.catch(()=>{})
    return task
  }
  return {ready,generate,close}
}

// Every feature that draws shares one worker: a second one would load the model twice.
let shared=null
export function sharedLocalImage(options){
  return shared??=createLocalImage(options)
}
