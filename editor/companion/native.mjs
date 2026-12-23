// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {execFile} from 'node:child_process'
import {existsSync} from 'node:fs'
import {homedir} from 'node:os'
import {posix,win32} from 'node:path'
import {fileURLToPath} from 'node:url'
import {clothBakeRoot} from '../services/paths.mjs'
import {lipsyncArgs,lipsyncModelPath,lipsyncPython} from '../services/lipsync.mjs'
import {sceneArgs,sceneProgram,sceneRuntimeReady} from '../services/scene.mjs'
import {separationArgs,separationModelPath,separationPython} from '../services/separation.mjs'
import {condaLibraryPath} from '../services/managed-python.mjs'

const solve=fileURLToPath(new URL('../scripts/cloth-bake/solve.py',import.meta.url))
const garment=fileURLToPath(new URL('../scripts/cloth-bake/garment.py',import.meta.url))

// Pinned llvm-mingw toolchain for the Windows cloth native builds (NeDO's abi3
// accelerator and body.cpp) with clang, never MSVC. windows/setup.mjs downloads
// and verifies it into the cloth-bake root; the version lives here, beside the
// solver env that uses it, so setup.mjs and this module can't drift. The path
// helpers are only called on Windows.
export const mingwVersion='20261215'
export const mingwFolder=`llvm-mingw-${mingwVersion}-ucrt-x86_64`
export const mingwSha256='3a8a99a53ba23f48e8f9c41214e3170a97aeb1b0b7d9dd2eb4e2c514669a2797'
export const mingwBin=clothRoot=>win32.join(clothRoot,'llvm-mingw',mingwFolder,'bin')
export const mingwClang=clothRoot=>win32.join(mingwBin(clothRoot),'x86_64-w64-mingw32-clang.exe')
export const mingwClangxx=clothRoot=>win32.join(mingwBin(clothRoot),'x86_64-w64-mingw32-clang++.exe')

function runProbe({program,args,options},timeout,input){
  return new Promise((resolve,reject)=>{
    const child=execFile(program,args,{...options,timeout,killSignal:'SIGKILL',maxBuffer:256*1024,
      encoding:'buffer'},(error,stdout)=>error?reject(error):resolve(stdout))
    child.stdin.on('error',()=>{}) // Early exit is handled by the callback.
    child.stdin.end(input)
  })
}

function cachedProbe(check,reason){
  let pending,expires=0
  return async()=>{
    if(!pending||Date.now()>=expires){
      // Share a cold kernel build across tabs. Recheck failures promptly after setup.
      expires=Infinity
      pending=check().then(backend=>({available:true,backend}),
        ()=>({available:false,backend:null,reason})).then(status=>{
        expires=Date.now()+(status.available?60000:2000)
        return status
      })
    }
    return pending
  }
}

// The probes and jobs must use identical interpreters, checkpoints and import paths.
// Only pass variables needed by the native libraries, never the editor's API keys.
export function nativeRuntime({platform=process.platform,arch=process.arch,env=process.env,home=homedir(),probe=runProbe}={}){
  const windows=platform==='win32'
  const path=windows?win32:posix
  const root=clothBakeRoot(env,platform)
  // The cloth solver environments are pixi installs of the shared config: the
  // `cloth` env under the root, the `cloth-metal` env beside its source.
  const pyfile=windows?'python.exe':'bin/python'
  const source=path.join(root,'source')
  const base={HOME:home,PYTHONNOUSERSITE:'1',PYTHONUTF8:'1'}
  for(const key of ['PATH','TMPDIR','TEMP','TMP','USERPROFILE','LOCALAPPDATA','APPDATA','SYSTEMROOT',
    'PROGRAMDATA','PROGRAMFILES','SYSTEMDRIVE','COMSPEC','INCLUDE','LIB','LIBPATH','CUDA_PATH',
    'CUDA_VISIBLE_DEVICES','LD_LIBRARY_PATH']){
    if(env[key]!==undefined)base[key]=env[key]
  }
  // On Windows the cloth native pieces (NeDO's accelerator and body.cpp) build
  // with the pinned llvm-mingw clang, never MSVC. Put it on the solver's PATH
  // and name it through CC/CXX so the runtime body.cpp build (body.py) and
  // anything else find clang/clang++ without Visual Studio.
  if(windows){
    base.PATH=mingwBin(root)+path.delimiter+(base.PATH||'')
    base.CC=mingwClang(root)
    base.CXX=mingwClangxx(root)
  }

  function bakeCommand(backend,progress=false,optimizer){
    const metal=backend==='metal'
    const args=backend?['-u','-B',garment]:['-B',solve]
    if(backend&&backend!=='auto')args.push('--backend',backend)
    if(!backend&&optimizer==='metal')args.push('--metal-optimizer')
    if(!backend&&progress)args.push('--progress')
    const imports=backend?[source,path.join(root,'metal/src')]:[source]
    const envRoot=metal?path.join(root,'metal'):root
    const program=path.join(envRoot,'env','.pixi','envs',metal?'cloth-metal':'cloth',pyfile)
    return {program,args,
      options:{windowsHide:true,env:{...base,NEDO_PATH:source,PYTHONPATH:metal?'':imports.join(path.delimiter),
        PATH:condaLibraryPath(program,base.PATH)}}}
  }

  // Voice runs the Audio2Face-3D model on an NVIDIA GPU when its CUDA runtime is installed, otherwise on the CPU.
  async function lipsyncCommand(mode='--pcm',performance){
    const program=lipsyncPython(env,platform),model=await lipsyncModelPath(home,env)
    if(!model||!existsSync(program))throw Error('Lip sync is not installed.')
    return {program,args:lipsyncArgs(mode,model,performance),options:{windowsHide:true,env:{...base,PATH:condaLibraryPath(program,base.PATH)}}}
  }

  // Vocal separation runs Mel-Band RoFormer on the GPU (CUDA) only.
  async function separateCommand(mode='--pcm'){
    const program=separationPython(env,platform),model=await separationModelPath(home,env)
    if(!model||!existsSync(program))throw Error('Vocal separation is not installed.')
    return {program,args:separationArgs(mode,model),options:{windowsHide:true,env:{...base,PATH:condaLibraryPath(program,base.PATH)}}}
  }

  // Godot scenes are built in a RISC-V sandbox, with their textures encoded on the GPU.
  async function sceneCommand(mode='--tape'){
    if(!sceneRuntimeReady(env,platform))throw Error('Godot scene export is not installed.')
    return {program:sceneProgram(env,platform).program,args:sceneArgs(mode,env,platform),options:{windowsHide:true,env:base}}
  }

  async function checkBake(backend,timeout,allowed,optimizer){
    const command=bakeCommand(backend,false,optimizer)
    command.args.push('--probe')
    const result=await probe(command,timeout)
    const report=JSON.parse(result.toString().trim().split('\n').at(-1))
    if(!allowed.includes(report.backend))throw Error('Unexpected cloth backend')
    return report.backend
  }

  const probes={
    cloth:cachedProbe(async()=>{
      if(platform==='darwin'&&arch==='arm64'){
        try{return await checkBake(null,15000,['metal'],'metal')}
        catch{/* A CPU-only install can still fit every tailored cut. */}
      }
      return checkBake(null,15000,['cpu'])
    },'The local NeDO cloth solver is missing or failed its self-test.'),
    garment:cachedProbe(async()=>{
      if(platform==='darwin'){
        try{return await checkBake('metal',12000,['metal'])}
        catch{return checkBake('cpu',23000,['cpu'])}
      }
      // The portable probe tries CUDA first and exercises the CPU if needed.
      return checkBake('auto',35000,['cuda','cpu'])
    },'No working pattern solver was found on this machine.'),
    lipsync:cachedProbe(async()=>{
      // Loads the verified voice model and bakes 200 ms of silence into FAC2.
      const result=await probe(await lipsyncCommand('--probe'),120000)
      const backend=JSON.parse(result.toString().trim().split('\n').at(-1)).backend
      if(!['cuda','cpu'].includes(backend))throw Error('Unexpected voice backend')
      return backend
    },'The local voice (Audio2Face-3D) model or Python environment is missing or failed its self-test.'),
    separation:cachedProbe(async()=>{
      // Runs one silent segment through the verified model and reports its ONNX Runtime provider.
      const result=await probe(await separateCommand('--probe'),60000)
      const backend=JSON.parse(result.toString().trim().split('\n').at(-1)).backend
      if(backend!=='cuda')throw Error('Vocal separation needs an NVIDIA GPU')
      return backend
    },'The local vocal separation (Mel-Band RoFormer) model or Python environment is missing, has no NVIDIA GPU to run on, or failed its self-test.'),
    scene:cachedProbe(async()=>{
      const result=await probe(await sceneCommand('--probe'),30000)
      if(!JSON.parse(result.toString()).gpu)throw Error('Godot scene export needs a Vulkan GPU')
      return 'vulkan'
    },'Godot scene export is not installed, or found no Vulkan GPU. The Companion setup installs it on Windows and Linux.')
  }

  async function nativeCapabilities(key){
    const keys=Object.keys(probes).filter(name=>key===undefined||key===name)
    return Object.fromEntries(await Promise.all(keys.map(async name=>[name,await probes[name]()])))
  }
  return {root,nativeCapabilities,bakeCommand,lipsyncCommand,sceneCommand,separateCommand}
}

export const {nativeCapabilities,bakeCommand,lipsyncCommand,sceneCommand,separateCommand}=nativeRuntime()
