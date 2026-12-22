// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {checkVoice,jawGain,lipsyncSlot,readVoice,readVoiceFacs,translateJaw,voiceSlot,waveform,dampExpression,motionAmounts} from '../../src/motion/voice.js'
import {unifiedExpressions} from '../../src/motion/unified-expressions.js'

function pack(names=['jawOpen','blink'],magic='UHV1'){
  const channels=Buffer.from(JSON.stringify(names))
  const header=Buffer.alloc(16)
  header.write(magic)
  header.writeUInt32LE(800,4) // two frames plus a 10 ms tail
  header.writeUInt32LE(channels.length,8)
  header.writeUInt32LE(2,12)
  return Buffer.concat([header,channels,Buffer.from([0,0,255,255,255,255,0,0])])
}
const controls=['blink','smile','jawOpen']
test('baked channels map by name, interpolate and hold through the audio tail',()=>{
  const audio=Buffer.from([1,3,5])
  const clip=readVoice(Buffer.concat([pack(),audio]),controls,{duration:.05})
  assert.equal(clip.frames,2)
  assert.deepEqual(clip.audioBytes,audio)
  const sample=clip.sampler()
  const pose=t=>Array.from(sample(t).raw.slice(0,3))
  assert.deepEqual(pose(-1),[1,0,0])
  assert.deepEqual(pose(.01),[.5,0,.5])
  assert.deepEqual(pose(.049),[0,0,1])
})
test('invalid curves, missing recordings and duration mismatches are rejected',()=>{
  for(const data of [pack().subarray(0,12),pack().subarray(0,-1),pack(['blink','blink']),pack(['unknown','blink'])])
    assert.throws(()=>readVoice(data,controls))
  assert.throws(()=>readVoice(pack(),controls,{duration:.05}))
  assert.throws(()=>readVoice(Buffer.concat([pack(),Buffer.of(1)]),controls,{duration:.04}))
})
test('voice metadata binds the waveform and recording to its project slot',()=>{
  const id='a'.repeat(64),slot='voice_'+id
  const item={id,name:'example.wav',mime:'audio/wav',duration:.05,peaks:waveform([-.25,1])}
  assert.equal(voiceSlot(slot),true)
  assert.equal(voiceSlot('voice_abc'),false)
  assert.equal(item.peaks[0],50)
  assert.equal(Math.max(...item.peaks),100)
  checkVoice(slot,item)
  for(const change of [{id:'b'.repeat(64)},{duration:601},{mime:'text/html'},{peaks:[1]}])
    assert.throws(()=>checkVoice(slot,{...item,...change}))
  assert.throws(()=>waveform([0,0]),/silent/)
})

test('FAC1 shapes map by Unified Expressions name and interpolate',()=>{
  const audio=Buffer.from([7,9])
  const clip=readVoiceFacs(Buffer.concat([pack(['JawOpen','EyeClosedLeft'],'FAC1'),audio]),{duration:.05})
  assert.equal(clip.frames,2)
  assert.deepEqual(clip.channels,['JawOpen','EyeClosedLeft'])
  assert.deepEqual(clip.audioBytes,audio)
  const sample=clip.sampler()
  const jaw=unifiedExpressions.indexOf('JawOpen'),lid=unifiedExpressions.indexOf('EyeClosedLeft')
  const at=t=>{const {raw}=sample(t);return [raw[jaw],raw[lid]]}
  assert.equal(sample(0).raw.length,unifiedExpressions.length)
  assert.deepEqual(at(0),[0,1])
  assert.deepEqual(at(.01),[.5,.5])
  assert.deepEqual(at(.049),[1,0])
})
test('the jaw is translated from lower-lip depression, suppressed by closure and floored by the model',()=>{
  // LAM-A2E emits a near-zero JawOpen (upstream reference: max~0.30, mean~0.085,
  // dwarfed by mouthLowerDown ~0.91), so readVoiceFacs synthesizes the jaw.
  const at=n=>unifiedExpressions.indexOf(n)
  const build=vals=>{const raw=new Float32Array(unifiedExpressions.length);for(const [k,v] of Object.entries(vals))raw[at(k)]=v;return raw}
  const open=build({MouthLowerDownLeft:.6,MouthLowerDownRight:.6})
  translateJaw(open)
  assert.ok(open[at('JawOpen')]>.5,'lower-lip depression opens the jaw')
  // Same lip depression but a closed mouth (bilabial) keeps the jaw shut.
  const shut=build({MouthLowerDownLeft:.6,MouthLowerDownRight:.6,MouthClosed:1})
  translateJaw(shut)
  assert.equal(shut[at('JawOpen')],0)
  // No lip signal: the model's own jaw is preserved, never reduced.
  const floor=build({JawOpen:.3})
  translateJaw(floor)
  assert.ok(Math.abs(floor[at('JawOpen')]-.3)<1e-6)
  // Clamped to 1.
  const big=build({MouthLowerDownLeft:1,MouthLowerDownRight:1})
  translateJaw(big)
  assert.ok(big[at('JawOpen')]>.9&&big[at('JawOpen')]<=1)
})
test('a take that overdrives the jaw is scaled as a whole, not cut flat',()=>{
  const at=n=>unifiedExpressions.indexOf(n)
  const lips=[.5,1,.95]
  const frame=v=>{const raw=new Float32Array(unifiedExpressions.length);raw[at('MouthLowerDownLeft')]=raw[at('MouthLowerDownRight')]=v;return raw}
  const sample=t=>({raw:frame(lips[Math.round(t*50)])})
  const gain=jawGain(sample,lips.length)
  assert.ok(gain<1)
  const jaws=lips.map(v=>translateJaw(frame(v),gain)[at('JawOpen')])
  // The widest frame is exactly open, and the others keep their proportion to it.
  assert.ok(Math.abs(jaws[1]-1)<1e-6)
  assert.ok(Math.abs(jaws[0]-.5)<1e-6&&Math.abs(jaws[2]-.95)<1e-6)
  // Control: without the take's gain the two loud frames are both held at 1.
  const cut=lips.map(v=>translateJaw(frame(v))[at('JawOpen')])
  assert.equal(cut[1],1);assert.equal(cut[2],1)
  // A take that never passes fully open is left alone.
  assert.equal(jawGain(t=>({raw:frame(.6)}),3),1)
})
test('face motion damps toward a calmer delivery and never amplifies',()=>{
  const base=Float32Array.from({length:unifiedExpressions.length},(_,i)=>i%2?0.8:0.4)
  // Natural (1) is a no-op; Gentle (0.6) scales every channel down by 0.6.
  assert.deepEqual(dampExpression(base.slice(),1),base)
  const g=dampExpression(base.slice(),0.6)
  for(let i=0;i<base.length;i++)assert.ok(Math.abs(g[i]-base[i]*0.6)<1e-6)
  // Clamped: amount>1 never amplifies (treated as 1); amount<0 floors at 0.
  assert.deepEqual(dampExpression(base.slice(),2),base)
  assert.ok(dampExpression(base.slice(),-1).every(v=>v===0))
  // Named amounts stay within (0,1] and top out at Natural = 1 (no exaggerate).
  assert.ok(motionAmounts.every(([v])=>v>0&&v<=1))
  assert.equal(motionAmounts.at(-1)[0],1)
  // Stops are spaced evenly in decibels (perceptual), not linear fractions.
  const db=motionAmounts.map(([v])=>20*Math.log10(v)),step=db[1]-db[0]
  assert.ok(step>0&&db.slice(1).every((d,i)=>Math.abs(d-db[i]-step)<1e-6))
})
test('FAC1 and UHV1 records cannot be read as each other, and unknown shapes are rejected',()=>{
  assert.throws(()=>readVoiceFacs(pack(['JawOpen','EyeClosedLeft'])))
  assert.throws(()=>readVoice(pack(['jawOpen','blink'],'FAC1'),controls))
  assert.throws(()=>readVoiceFacs(pack(['jawOpen','EyeClosedLeft'],'FAC1')))
  assert.throws(()=>readVoiceFacs(pack(['JawOpen','JawOpen'],'FAC1')))
  assert.doesNotThrow(()=>readVoiceFacs(pack(['JawOpen','EyeClosedLeft'],'FAC1')))
})
test('the Unified Expressions list is unique and has no tracking-vendor names',()=>{
  assert.equal(new Set(unifiedExpressions).size,unifiedExpressions.length)
  assert.ok(unifiedExpressions.every(n=>/^[A-Z][A-Za-z]+$/.test(n)))
  assert.ok(unifiedExpressions.includes('EyeClosedRight')&&unifiedExpressions.includes('JawOpen'))
})
test('lip sync takes use their own slot family and the same checks',()=>{
  const item={id:'c'.repeat(64),name:'Line',duration:1,mime:'audio/wav',peaks:new Array(96).fill(10)}
  assert.ok(lipsyncSlot('lipsync_'+item.id))
  assert.ok(!lipsyncSlot('voice_'+item.id)&&!voiceSlot('lipsync_'+item.id))
  checkVoice('lipsync_'+item.id,item)
  checkVoice('voice_'+item.id,item)
  assert.throws(()=>checkVoice('lipsync_'+'d'.repeat(64),item))
  assert.throws(()=>checkVoice('lipsync_'+item.id,{...item,duration:601}))
})
