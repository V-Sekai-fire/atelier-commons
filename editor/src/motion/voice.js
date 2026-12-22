// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// One content-addressed attachment contains the UHV1 solve and the original
// audio bytes. Channel names keep the clip independent of the current face.
import {unifiedExpressions} from './unified-expressions.js'
export const voiceRate=16000,voiceFps=50,maxVoiceSeconds=600,maxVoiceBytes=64*1024*1024
export const voiceSlot=key=>/^voice_[0-9a-f]{64}$/.test(key)
// Lip sync takes (FAC1, Unified Expressions) live beside MetaHuman takes (UHV1).
export const lipsyncSlot=k=>/^lipsync_[0-9a-f]{64}$/.test(k)
export function checkVoice(slot,item){
  if(slot!==(lipsyncSlot(slot)?'lipsync_':'voice_')+item.id||typeof item.name!=='string'||!item.name.trim()||item.name.length>144||
     !Number.isFinite(item.duration)||item.duration<.02||item.duration>maxVoiceSeconds||
     typeof item.mime!=='string'||!/^audio\/[a-z0-9.+_-]{1,64}$/i.test(item.mime)||
     !Array.isArray(item.peaks)||item.peaks.length!==96||item.peaks.some(p=>!Number.isInteger(p)||p<0||p>100))
    throw Error('Invalid voice recording.')
}
export function waveform(samples){
  const peaks=new Array(96).fill(0)
  let top=0
  for(let i=0;i<samples.length;i++){
    const j=Math.floor(i*peaks.length/samples.length)
    peaks[j]=Math.max(peaks[j],Math.abs(samples[i]))
    top=Math.max(top,peaks[j])
  }
  if(!Number.isFinite(top)||top===0)throw Error('The recording is silent. Choose a file with speech.')
  return peaks.map(v=>Math.round(100*Math.sqrt(v/top)))
}
// UHV1 carries MetaHuman rig controls. FAC1 carries Unified Expressions face
// shapes. Both: magic, samples, header size and width, a JSON list of the
// active channels, 50 fps u16 frames and, in a stored clip, the audio.
function decode(bytes,magic,names,meta,size){
  const check=ok=>{if(!ok)throw Error('The voice bake is incomplete or incompatible. Import the recording again.')}
  check(bytes.length>=16)
  const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
  const samples=view.getUint32(4,true),header=view.getUint32(8,true),width=view.getUint32(12,true)
  const frames=Math.floor(samples/320),length=samples/voiceRate
  const start=16+header,end=start+2*frames*width
  check(view.getUint32(0)===magic&&header<=16384&&frames>=1&&length<=maxVoiceSeconds&&width<=names.length)
  check(meta?length===meta.duration&&bytes.length>end&&bytes.length-end<=maxVoiceBytes:bytes.length===end)
  const channels=JSON.parse(new TextDecoder().decode(bytes.subarray(16,start)))
  check(Array.isArray(channels)&&channels.length===width&&new Set(channels).size===width)
  const ids=channels.map(k=>names.indexOf(k))
  check(ids.every(i=>i>=0&&i<size))
  const face={frames,fps:voiceFps,length}
  return {...face,face,id:'Voice',channels,audioBytes:bytes.subarray(end),sampler(){
    const raw=new Float32Array(size)
    return t=>{
      const pos=Math.max(0,Math.min(frames-1,t*voiceFps)),i=Math.floor(pos),f=pos-i
      const a=start+i*width*2,b=Math.min(a+width*2,end-width*2)
      for(let j=0;j<width;j++){
        const u=view.getUint16(a+2*j,true),v=view.getUint16(b+2*j,true)
        raw[ids[j]]=(u+(v-u)*f)/65535
      }
      return {raw}
    }
  }}
}
export function readVoice(bytes,names,meta=null){
  return decode(bytes,0x55485631,names,meta,263)
}
// LAM-A2E drives the lip shapes but emits a near-zero JawOpen channel (measured:
// mean ~0.007, peaks ~0.12 on sung vocals, while MouthLowerDown ~0.68), so the
// baked jaw never opens and the teeth stay shut. It encodes mouth opening in the
// lip channels, not the ARKit jaw, so we TRANSLATE a jaw-open curve from the
// lower-lip depression it does produce, suppressed by mouth closure (bilabials
// read loud but shut) and floored by the model's own JawOpen. Perceptual, not
// ground truth. Raise jawFromLip to open the jaw more; 0 restores raw LAM.
export const jawFromLip=1.1
const jawIndex=unifiedExpressions.indexOf('JawOpen')
const lowerLipLeft=unifiedExpressions.indexOf('MouthLowerDownLeft')
const lowerLipRight=unifiedExpressions.indexOf('MouthLowerDownRight')
const mouthClosedIndex=unifiedExpressions.indexOf('MouthClosed')
const jawDrive=raw=>jawFromLip*Math.max(raw[lowerLipLeft],raw[lowerLipRight])*(1-raw[mouthClosedIndex])
// `gain` is the take's own scale (see jawGain): 1 when the translated jaw never
// passes fully open. The cap is only a guard for a frame used on its own.
export function translateJaw(raw,gain=1){
  raw[jawIndex]=Math.min(1,Math.max(raw[jawIndex],gain*jawDrive(raw)))
  return raw
}
// A strong take drives the translated jaw past fully open. Capping each frame
// at 1 would hold the jaw flat through the loudest syllables, so the whole take
// is scaled down instead until its widest frame is exactly open.
export function jawGain(sample,frames){
  let peak=0
  for(let i=0;i<frames;i++)peak=Math.max(peak,jawDrive(sample(i/voiceFps).raw))
  return peak>1?1/peak:1
}
// Shape weights come back indexed like unifiedExpressions, with the jaw translated
// from the lip channels at sample time (see translateJaw) so both the MetaHuman
// and MHR retargets, and already-baked clips, get an opening jaw.
export function readVoiceFacs(bytes,meta=null){
  const clip=decode(bytes,0x46414331,unifiedExpressions,meta,unifiedExpressions.length)
  const make=clip.sampler
  let gain
  clip.sampler=()=>{
    const sample=make()
    gain??=jawGain(make(),clip.frames)
    return t=>{const frame=sample(t);translateJaw(frame.raw,gain);return frame}
  }
  return clip
}

// How much of the baked motion to play, named for the performance a user hears
// rather than a technical gain. LAM over-drives the mouth for sung vocals, and
// over-driving blendshapes deforms the face past a real one, so the only useful
// direction is to hold motion back toward a calmer delivery: `amount` is clamped
// to [0,1] (1 = Natural, the model's own, anatomically bounded output) and never
// scales up. Stored per recording and applied at playback by the voice panels.
// The stops are spaced in DECIBELS, not linear fractions: amplitude is perceived
// logarithmically, so equal dB steps feel evenly spaced, where linear fractions
// bunch up at the quiet end. Natural is 0 dB (the model's own output) and each
// step down is -4 dB; the stored amount is the linear gain 10^(dB/20), clamped
// to <=1 (never above Natural). dampExpression just multiplies by it.
const motionDecibels=[[-12,'Still'],[-8,'Gentle'],[-4,'Relaxed'],[0,'Natural']]
export const motionAmounts=Object.freeze(motionDecibels.map(([db,name])=>[Math.min(1,10**(db/20)),name]))
export const defaultMotion=1
export function dampExpression(raw,amount=defaultMotion){
  const k=amount<0?0:amount>1?1:amount
  if(k!==1)for(let i=0;i<raw.length;i++)raw[i]*=k
  return raw
}
