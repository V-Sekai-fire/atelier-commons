// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Vocal separation for songs: take the voice out of the music on this computer
// before the face is baked. Shared by the lip sync panel (Momentum Human Rig)
// and the voice panel (MetaHuman), so both engines offer the same switch.
import {localFetch} from '../platform/companion.js'
import {packageStatus} from '../platform/packages.js'
import {toggle} from './ui.js'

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

// One per panel owner. `elements()` makes the switch. The package itself is
// installed by the Companion setup, not from the editor, so the switch only
// appears on a computer that has it.
export function separationControls(){
  // On by default where the package is installed: most uploads are songs.
  let installed=null,isolate=true,apply=()=>{}
  async function check(){
    try{installed=(await packageStatus()).installed?.includes('separation')??false}catch{installed=false}
    apply()
  }
  function elements(){
    const box=toggle('Isolate vocals',isolate,on=>{isolate=on},'voice-isolate')
    box.title='For songs: takes the voice out of the music before the bake.'
    // `ready` is false while the panel itself cannot bake yet.
    let ready=true
    apply=()=>{
      box.hidden=!(ready&&installed===true)
      box.querySelector('input').checked=isolate
    }
    apply()
    if(installed===null)check()
    return {nodes:[box],show(on=true){ready=on;apply()}}
  }
  return {elements,get isolate(){return isolate&&installed===true}}
}
