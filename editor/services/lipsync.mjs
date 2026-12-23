// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Lip sync: the Audio2Face-3D voice model from the package catalog plus a small
// private Python runtime (NumPy and ONNX Runtime). The model and the
// runtime live in the user's data directory, never in the release.
import {existsSync} from 'node:fs'
import {stat} from 'node:fs/promises'
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {installManagedPython,managedPython} from './managed-python.mjs'
import {cudaHost} from './safe-hair-python.mjs'
import {managed} from './package-catalog.mjs'
import {downloadVerified} from './package-download.mjs'
import {defaultPerformance} from './performances.mjs'
import {dataHome} from './paths.mjs'
import {companionPaths} from './companion-install.mjs'
import {modelRoot} from './epic-paths.mjs'

const here=dirname(fileURLToPath(import.meta.url))
export const lipsyncRunner=resolve(here,'../scripts/speech/a2f.py')
export const lipsyncModel=managed.lipsync
// The performers' face shapes from the same release, kept beside the network. The
// runner checks their SHA-256 again before every bake.
export const lipsyncShapes=[
  {path:'audio2face_3d_v3_claire.npz',bytes:15297809,
    url:'https://huggingface.co/nvidia/Audio2Face-3D-v3.0/resolve/b74132732fd9a9d29b237bec193ded64c9745e91/bs_skin_Claire.npz',
    sha256:'bcb1fde2c7384fe9ec3cf9932b0fdeeda01fe4a1e42bba3817bba14e7f1716d3'},
  {path:'audio2face_3d_v3_mark.npz',bytes:15297809,
    url:'https://huggingface.co/nvidia/Audio2Face-3D-v3.0/resolve/b74132732fd9a9d29b237bec193ded64c9745e91/bs_skin_Mark.npz',
    sha256:'a13234c0fa07e5c3bea3b2f4ad1d5c17fcec5482285607a2c3cd79099ed81297'}
].map(Object.freeze)

export function lipsyncRoot(env=process.env,platform=process.platform){
  return env.ANIME_ATELIER_VOICE_HOME?resolve(env.ANIME_ATELIER_VOICE_HOME):join(dataHome(env,platform),'voice')
}
// A CUDA host installs the `voice-cuda` environment, everything else `voice`,
// as the hair runtime does. Resolve to the GPU one when it is there.
export function lipsyncPython(env=process.env,platform=process.platform){
  const root=lipsyncRoot(env,platform),cuda=managedPython(root,platform,'voice-cuda')
  return existsSync(cuda)?cuda:managedPython(root,platform,'voice')
}
// Companion and the source editor install packages into different stores.
export function lipsyncModelCandidates(home,env=process.env){
  const roots=[companionPaths(home,env).root,env.ANIME_ATELIER_PACKAGES_ROOT||modelRoot]
  return [...new Set(roots)].map(root=>join(root,lipsyncModel.path))
}
// Presence is cheap: sizes only. The runner checks SHA-256 before every load.
const sized=async(path,bytes)=>(await stat(path).catch(()=>null))?.size===bytes
export async function lipsyncModelPath(home,env=process.env){
  for(const path of lipsyncModelCandidates(home,env)){
    if(await sized(path,lipsyncModel.bytes))return path
  }
  return null
}
export const lipsyncArgs=(mode,model,performance=defaultPerformance)=>
  ['-B',lipsyncRunner,mode,'--model',model,'--sha256',lipsyncModel.sha256,'--performance',performance]

export function lipsyncProject(cuda=false){
  return {manifest:join(here,'python','pixi.toml'),lock:join(here,'python','pixi.lock'),
    env:cuda?'voice-cuda':'voice',message:cuda?'Installing the voice runtime with NVIDIA CUDA':'Installing the voice runtime'}
}
export async function installLipsyncShapes(model,{signal,download=downloadVerified}={}){
  for(const file of lipsyncShapes){
    const path=join(dirname(model),file.path)
    if(!await sized(path,file.bytes))await download(path,file,()=>{},signal)
  }
}
// Runs after the model download in the same Download action.
export async function installLipsyncRuntime(model,{progress=()=>{},signal,env=process.env}={}){
  await installLipsyncShapes(model,{signal})
  const home=lipsyncRoot(env)
  return installManagedPython(home,{progress,signal,project:async(target,system)=>lipsyncProject(await cudaHost(system)),async check({python,run}){
    const report=JSON.parse((await run(python,lipsyncArgs('--probe',model),120000)).split('\n').at(-1))
    // The CUDA runtime still bakes on the CPU when the GPU cannot start.
    if(!['cuda','cpu'].includes(report.backend))throw Error('The voice runtime failed its self-test.')
    return report.backend
  }})
}
export const lipsyncRuntimeReady=(env=process.env)=>existsSync(lipsyncPython(env))
