// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Godot scenes: a cut-down Godot 4.8 in a RISC-V sandbox plays the editor's
// list of calls and saves a .scn. Its textures are encoded on the GPU, and a
// computer without a Vulkan GPU does not get this feature. The program comes
// from V-Sekai-fire/interactor-scene-bake-guest as a pinned conda package.
import {existsSync} from 'node:fs'
import {rm} from 'node:fs/promises'
import {dirname,join,resolve} from 'node:path'
import {fileURLToPath} from 'node:url'
import {installManagedPython} from './managed-python.mjs'
import {dataHome} from './paths.mjs'

const here=dirname(fileURLToPath(import.meta.url))
export const scenePlatforms=Object.freeze(['win32-x64','linux-x64'])

export function sceneRoot(env=process.env,platform=process.platform){
  return env.ANIME_ATELIER_SCENE_HOME?resolve(env.ANIME_ATELIER_SCENE_HOME):join(dataHome(env,platform),'scene')
}
export function sceneProgram(env=process.env,platform=process.platform){
  const prefix=join(sceneRoot(env,platform),'env','.pixi','envs','scene')
  return {program:platform==='win32'?join(prefix,'Library','bin','scene-bake.exe'):join(prefix,'bin','scene-bake'),
    guest:join(prefix,'share','scene-bake','scene-guest.elf')}
}
export function sceneRuntimeReady(env=process.env,platform=process.platform){
  const {program,guest}=sceneProgram(env,platform)
  return existsSync(program)&&existsSync(guest)
}
// The cache holds the compiled GPU program, which takes seconds to build.
export function sceneArgs(mode='--tape',env=process.env,platform=process.platform){
  return mode==='--probe'?['--probe']:['--cache',join(sceneRoot(env,platform),'gpu-cache.bin'),sceneProgram(env,platform).guest]
}
export function sceneProject(){
  return {manifest:join(here,'python','pixi.toml'),lock:join(here,'python','pixi.lock'),
    env:'scene',message:'Installing the Godot scene exporter'}
}
export async function installSceneRuntime({progress=()=>{},signal,env=process.env}={}){
  const home=sceneRoot(env)
  return installManagedPython(home,{progress,signal,project:sceneProject,async check({run}){
    try{return JSON.parse(await run(sceneProgram(env).program,sceneArgs('--probe'),60000)).gpu}
    catch(cause){
      await rm(join(home,'env'),{recursive:true,force:true,maxRetries:3})
      throw Error('Godot scene export needs a GPU with Vulkan, and this computer did not offer one. It was not installed.',{cause})
    }
  }})
}
