// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The recording as a Godot audio resource. MP3 and 16-bit WAV keep their own
// samples. Godot has no reader for the other formats, so they become WAV.
const text=(bytes,at)=>String.fromCharCode(...bytes.subarray(at,at+4))
export function isMp3(bytes){
  let at=0
  if(text(bytes,0).startsWith('ID3'))at=10+(bytes[6]<<21|bytes[7]<<14|bytes[8]<<7|bytes[9])
  // Layer III is the only MPEG layer Godot plays.
  return bytes[at]===0xff&&(bytes[at+1]&0xe6)===0xe2
}
export function readPcm16(bytes){
  if(bytes.length<44||text(bytes,0)!=='RIFF'||text(bytes,8)!=='WAVE')return null
  const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
  let format=null
  for(let at=12;at+8<=bytes.length;){
    const id=text(bytes,at),size=view.getUint32(at+4,true),start=at+8
    if(id==='fmt ')format={code:view.getUint16(start,true),channels:view.getUint16(start+2,true),rate:view.getUint32(start+4,true),bits:view.getUint16(start+14,true)}
    if(id==='data'){
      if(format?.code!==1||format.bits!==16||format.channels>2)return null
      const step=2*format.channels,n=Math.floor(Math.min(size,bytes.length-start)/step)
      return {rate:format.rate,channels:format.channels,frames:n,data:bytes.slice(start,start+n*step)}
    }
    at=start+size+(size&1)
  }
  return null
}
export function pcm16(channels){
  const n=channels[0].length,out=new Int16Array(n*channels.length)
  for(let i=0;i<n;i++)channels.forEach((samples,c)=>{
    const v=Math.max(-1,Math.min(1,samples[i]))
    out[i*channels.length+c]=Math.round(v*32767)
  })
  return new Uint8Array(out.buffer)
}
export async function godotAudio(bytes,decode=decodeAudio){
  if(isMp3(bytes))return {type:'AudioStreamMP3',properties:{data:bytes}}
  const wav=readPcm16(bytes)??await decode(bytes)
  return {type:'AudioStreamWAV',properties:{data:wav.data,format:1,mix_rate:wav.rate,stereo:wav.channels===2}}
}
async function decodeAudio(bytes){
  const rate=48000,recording=await new OfflineAudioContext(2,1,rate).decodeAudioData(bytes.slice().buffer)
  const channels=Array.from({length:Math.min(2,recording.numberOfChannels)},(_,c)=>recording.getChannelData(c))
  return {rate,channels:channels.length,frames:recording.length,data:pcm16(channels)}
}
