// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {toStereoPcm16,waveformPeaks,amplitudeAt} from '../../src/tui/audio.mjs'

test('toStereoPcm16 resamples and duplicates a mono channel',()=>{
  const silent=new Float32Array(4410)
  const bytes=toStereoPcm16([silent],44100)
  assert.equal(bytes.byteLength,4410*2*2)
  assert.deepEqual([...new Int16Array(bytes)],new Array(8820).fill(0))
})
test('toStereoPcm16 keeps stereo and clamps',()=>{
  const bytes=toStereoPcm16([new Float32Array([1,-1]),new Float32Array([.5,-.5])],44100)
  assert.deepEqual([...new Int16Array(bytes)],[32767,16384,-32767,-16383])
})
test('waveformPeaks takes the peak of each column',()=>{
  const data=new Int16Array([1000,0,0,0,32000,0,0,0])
  const peaks=waveformPeaks(data.buffer,2)
  assert.equal(peaks[0],1000/32768)
  assert.equal(peaks[1],32000/32768)
})
test('amplitudeAt reads one frame and refuses past the end',()=>{
  const bytes=new Int16Array([16384,0]).buffer
  assert.equal(amplitudeAt(bytes,0),.5)
  assert.equal(amplitudeAt(bytes,1),0)
})
