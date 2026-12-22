// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Vocal separation for songs: take the voice out of the music on this computer
// before the face is baked. Shared by the lip sync panel (Momentum Human Rig)
// and the voice panel (MetaHuman), so both engines offer the same switch.
import {ensureCompanion,localFetch} from '../platform/companion.js'
import {packageStatus} from '../platform/packages.js'
import {managed,modelRoute} from '../../services/package-catalog.mjs'
import {packageSize,terms,transferPackage} from './package-install.js'
import {button,h,info,toggle} from './ui.js'

// The separation model takes interleaved stereo at its own rate.
const mixRate=44100
async function decodeMix(bytes){
  const recording=await new OfflineAudioContext(2,1,mixRate).decodeAudioData(bytes.slice(0))
    .catch(()=>{throw Error('Cannot read this audio. Try WAV or MP3.')})
  const left=recording.getChannelData(0),right=recording.getChannelData(Math.min(1,recording.numberOfChannels-1))
  const mix=new Float32Array(recording.length*2)
  for(let i=0;i<recording.length;i++){mix[2*i]=left[i];mix[2*i+1]=right[i]}
  return mix
}
// The vocals of an uploaded recording, mono at the lip sync rate.
export async function isolateVocals(ctx,bytes){
  ctx.dom.busy.textContent='Isolating the vocals on this computer…'
  const response=await localFetch('lipsync','/api/voice/separate',{
    method:'POST',headers:{'Content-Type':'application/octet-stream'},body:await decodeMix(bytes)
  },{interactive:false})
  if(!response.ok||response.headers.get('Content-Type')!=='application/octet-stream'){
    const reason=response.headers.get('Content-Type')==='text/plain'&&await response.text()
    throw Error(reason||'Check that Companion is running and try again.')
  }
  const vocals=await response.arrayBuffer()
  if(!vocals.byteLength||vocals.byteLength%4)throw Error('The isolated vocals do not match the recording.')
  return new Float32Array(vocals)
}

// One per panel owner. `elements()` makes the switch, and the download with its
// license line for a computer that does not have the package yet.
export function separationControls(ctx){
  let installed=null,isolate=false,apply=()=>{}
  async function check(){
    try{installed=(await packageStatus()).installed?.includes('separation')??false}catch{installed=false}
    if(!installed)isolate=false
    apply()
  }
  async function install(){
    if(!await ensureCompanion('packages'))return
    const item=managed.separation
    await ctx.task('Installing vocal separation…',()=>transferPackage(item,modelRoute('separation'),undefined,(bytes,message)=>{
      ctx.dom.busy.textContent=message||'Downloading vocal separation · '+packageSize(bytes)+' / '+packageSize(item.bytes)
    }))
    await check()
  }
  function elements(){
    const item=managed.separation
    const box=toggle('Isolate vocals',isolate,on=>{isolate=on},'voice-isolate')
    const download=button('Download vocal separation',()=>install().catch(e=>ctx.error(e)),'Download','fill')
    const licence=info(h('span','',['For songs: takes the voice out of the music before the bake. Mel-Band RoFormer model and runtime · ',
      packageSize(item.bytes),' · ',terms(item),'. Runs on this computer; needs an NVIDIA GPU.']))
    // `ready` is false while the panel itself cannot bake yet.
    let ready=true
    apply=()=>{
      box.hidden=!(ready&&installed===true)
      box.querySelector('input').checked=isolate
      download.hidden=licence.hidden=!(ready&&installed===false)
    }
    apply()
    if(installed===null)check()
    return {nodes:[box,download,licence],show(on=true){ready=on;apply()}}
  }
  return {elements,get isolate(){return isolate}}
}
