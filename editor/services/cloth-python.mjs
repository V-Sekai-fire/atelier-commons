// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Explicit cloth setup only. Builds the private pixi environments for the NeDO
// solver (NumPy, SciPy and Warp) and, on Apple silicon, the Metal packages.
// The native accelerator and the solver probes are built afterwards by the
// platform setup script, in the user's environment where the compiler lives.
import {join,resolve,dirname} from 'node:path'
import {fileURLToPath} from 'node:url'
import {installManagedPython,managedPython} from './managed-python.mjs'

// The shared multi-environment pixi config; the cloth and metal environments
// are selected from it. The Metal environment is Apple-silicon only and keeps
// its own install root beside the NeDO-Metal source checkout.
const sharedDir=resolve(dirname(fileURLToPath(import.meta.url)),'python')

export function clothProject(){
  return {manifest:join(sharedDir,'pixi.toml'),lock:join(sharedDir,'pixi.lock'),
    env:'cloth',message:'Installing Python with NumPy, SciPy and Warp'}
}
export function clothMetalProject(){
  return {manifest:join(sharedDir,'pixi.toml'),lock:join(sharedDir,'pixi.lock'),
    env:'cloth-metal',message:'Installing the Metal cloth packages'}
}

// The solver interpreter is the main environment; the Metal interpreter lives
// inside the NeDO-Metal checkout, beside its source.
export const clothPython=(root,platform)=>managedPython(root,platform,'cloth')
export const clothMetalPython=(root,platform)=>managedPython(join(root,'metal'),platform,'cloth-metal')

export function installClothBase(root,options={}){
  // Warp has no Intel-Mac wheel, so the tailored solver there is CPU only.
  const intelMac=process.platform==='darwin'&&process.arch==='x64'
  return installManagedPython(root,{...options,project:clothProject,
    check:async({python,run})=>{
      await run(python,['-IBu','-c',intelMac?'import numpy, scipy':'import numpy, scipy, warp'])
      return managedPython(root,process.platform,'cloth')
    }})
}
export function installClothMetal(root,options={}){
  return installManagedPython(join(root,'metal'),{...options,project:clothMetalProject,
    check:async({python,run})=>{
      await run(python,['-IBu','-c','import mlx.core, warp'])
      return managedPython(join(root,'metal'),process.platform,'cloth-metal')
    }})
}

// Called by the platform setup scripts: `cloth-python.mjs base|metal <root>`.
if(process.argv[1]===fileURLToPath(import.meta.url)){
  const [command,root]=process.argv.slice(2)
  const install=command==='metal'?installClothMetal:command==='base'?installClothBase:null
  if(!install||!root){
    console.error('Usage: cloth-python.mjs base|metal <root>')
    process.exitCode=1
  }else{
    install(resolve(root),{progress:({message})=>console.log(message)})
      .then(python=>console.log('Ready: '+python))
      .catch(error=>{console.error(error.message);process.exitCode=1})
  }
}
