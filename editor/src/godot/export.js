// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Export a Godot 4.8 scene. The browser turns the finished GLB into Godot calls
// and Companion runs them, encoding the textures on this computer's GPU.
import {ensureCompanion,localFetch} from '../platform/companion.js'
import {godotAudio} from './audio.js'
import {texturePixels} from './pixels.js'
import {godotCalls} from './scene.js'

// Ask before the long bake, so a missing Companion costs nothing.
export const sceneReady=()=>ensureCompanion('scene')
// `voice` is a baked take: its audio bytes and length in seconds.
export async function godotScene(ctx,glb,{voice=null,notice=''}={}){
  const progress=label=>{ctx.dom.busy.textContent=label;return new Promise(requestAnimationFrame)}
  const audio=voice&&{...await godotAudio(voice.audioBytes),duration:voice.length}
  const calls=await godotCalls(glb,{pixels:texturePixels,audio,notice,progress})
  await progress('Building the Godot scene on this computer…')
  const response=await localFetch('scene','/api/godot/scene',{
    method:'POST',headers:{'Content-Type':'application/octet-stream'},body:calls
  },{interactive:false})
  if(!response.ok||response.headers.get('Content-Type')!=='application/octet-stream'){
    const reason=response.headers.get('Content-Type')==='text/plain'&&await response.text()
    throw Error(reason||'Check that Companion is running and try again.')
  }
  return new Uint8Array(await response.arrayBuffer())
}
