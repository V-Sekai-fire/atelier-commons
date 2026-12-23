// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {originalFile,performerName,sourceOf,versionOf} from '../../src/app/voice-takes.js'
import {checkVoice} from '../../src/motion/voice.js'
import {performances} from '../../services/performances.mjs'

const a='a'.repeat(64),b='b'.repeat(64),c='c'.repeat(64)
const [first,second,third]=performances.map(p=>p.id)

test('versions of one song are found again, and other songs are not',()=>{
  const old={id:a},song={id:a,performance:first},version={id:b,performance:second,source:a},other={id:c,performance:third}
  const takes=[['x',song],['y',version],['z',other]]
  // From either version, the other one is one click away.
  assert.equal(versionOf(takes,song,second),'y')
  assert.equal(versionOf(takes,version,first),'x')
  // Control: the third performer has only sung the other song.
  assert.equal(versionOf(takes,song,third),undefined)
  assert.equal(sourceOf(version),sourceOf(song))
  // A take from before performers has no performer to match, and can still be the source.
  assert.equal(versionOf([['o',old]],old,first),undefined)
  assert.equal(sourceOf(old),a)
  assert.equal(performerName(undefined),'')
})

test('the upload comes back unchanged from a take',async()=>{
  const audioBytes=new Uint8Array(new Uint8Array([9,9,1,2,3]).buffer,2)
  const file=originalFile({audioBytes},{name:'Song.mp3',mime:'audio/mpeg'})
  assert.deepEqual([file.name,file.type],['Song.mp3','audio/mpeg'])
  assert.deepEqual([...new Uint8Array(await file.arrayBuffer())],[1,2,3])
})

test('a saved project accepts takes with and without a performer, and refuses damaged ones',()=>{
  const item={id:a,name:'Song',duration:2,mime:'audio/mpeg',peaks:new Array(96).fill(1)}
  const check=extra=>()=>checkVoice('voice_'+a,{...item,...extra})
  assert.doesNotThrow(check({}))
  assert.doesNotThrow(check({performance:first,source:b}))
  for(const bad of [{performance:'<b>'},{performance:5},{source:'nope'}])assert.throws(check(bad))
})
