// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Vocal separation: the Mel-Band RoFormer model from the package catalog plus a
// private GPU Python runtime (NumPy, SciPy and the CUDA ONNX Runtime). It needs
// an NVIDIA GPU: a runtime that can only reach the CPU counts as not installed. The model and the runtime live in the user's data directory,
// never in the release. Mirrors services/lipsync.mjs; its 16 kHz mono output
// feeds straight into the lip-sync bake.
import {existsSync} from 'node:fs'
import {rm,stat} from 'node:fs/promises'
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {installManagedPython,managedPython} from './managed-python.mjs'
import {managed} from './package-catalog.mjs'
import {dataHome} from './paths.mjs'
import {companionPaths} from './companion-install.mjs'
import {modelRoot} from './epic-paths.mjs'

const here=dirname(fileURLToPath(import.meta.url))
export const separationRunner=resolve(here,'../scripts/audio/roformer.py')
export const separationModel=managed.separation

export function separationRoot(env=process.env,platform=process.platform){
  return env.ANIME_ATELIER_SEPARATION_HOME?resolve(env.ANIME_ATELIER_SEPARATION_HOME):join(dataHome(env,platform),'separation')
}
export function separationPython(env=process.env,platform=process.platform){
  return managedPython(separationRoot(env,platform),platform,'separation-cuda')
}
// Companion and the source editor install packages into different stores.
export function separationModelCandidates(home,env=process.env){
  const roots=[companionPaths(home,env).root,env.ANIME_ATELIER_PACKAGES_ROOT||modelRoot]
  return [...new Set(roots)].map(root=>join(root,separationModel.path))
}
// Presence is cheap: size only. The runner checks SHA-256 before every load.
export async function separationModelPath(home,env=process.env){
  for(const path of separationModelCandidates(home,env)){
    try{if((await stat(path)).size===separationModel.bytes)return path}catch{}
  }
  return null
}
export const separationArgs=(mode,model)=>['-B',separationRunner,mode,'--model',model,'--sha256',separationModel.sha256]

export function separationProject(){
  return {manifest:join(here,'python','pixi.toml'),lock:join(here,'python','pixi.lock'),
    env:'separation-cuda',message:'Installing the separation runtime'}
}
// Runs after the model download in the same Download action.
export async function installSeparationRuntime(model,{progress=()=>{},signal,env=process.env}={}){
  const home=separationRoot(env)
  return installManagedPython(home,{progress,signal,project:separationProject,async check({python,run}){
    const report=JSON.parse((await run(python,separationArgs('--probe',model),180000)).split('\n').at(-1))
    if(report.backend==='cpu'){
      await rm(join(home,'env'),{recursive:true,force:true,maxRetries:3})
      throw Error('Vocal separation needs an NVIDIA GPU, and this computer did not offer one. It was not installed.')
    }
    if(report.backend!=='cuda')throw Error('The separation runtime failed its self-test.')
    return report.backend
  }})
}
export const separationRuntimeReady=(env=process.env)=>existsSync(separationPython(env))
