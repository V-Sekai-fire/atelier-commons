// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Audio for the VIS: PCM in and out of the companion's voice routes, and
// waveform peaks for the picture. Pure: no DOM, no AudioContext.
export function toStereoPcm16(channels, sampleRate){
  // Resample any channel count and rate to 44100 Hz stereo, 16-bit little-endian.
  const out=new Int16Array(Math.floor(channels[0].length*44100/sampleRate)*2)
  for(let i=0;i<out.length/2;i++){
    const at=i*sampleRate/44100
    const lo=Math.floor(at), frac=at-lo
    const take=ch=>lo>=ch.length?0:ch[lo]*(1-frac)+(ch[lo+1]??ch[lo])*frac
    out[i*2]=Math.round(Math.max(-1,Math.min(1,take(channels[0])))*32767)
    out[i*2+1]=Math.round(Math.max(-1,Math.min(1,take(channels[1]??channels[0])))*32767)
  }
  return out.buffer
}
export function waveformPeaks(bytes, columns){
  const data=new Int16Array(bytes)
  const per=Math.max(1,Math.floor(data.length/2/columns))
  const peaks=new Float32Array(columns)
  for(let c=0;c<columns;c++){
    let peak=0
    for(let i=c*per;i<Math.min(data.length/2,(c+1)*per);i++)peak=Math.max(peak,Math.abs(data[i*2])/32768)
    peaks[c]=peak
  }
  return peaks
}
export function amplitudeAt(bytes, frame){
  const data=new Int16Array(bytes)
  return frame<data.length/2?Math.abs(data[frame*2])/32768:0
}
