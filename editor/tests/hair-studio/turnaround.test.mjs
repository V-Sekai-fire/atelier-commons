// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {cascade,turnaround} from '../../scripts/hair-studio/turnaround.mjs'

test('the front prompt places the style on the keyed blank bust',()=>{
  const plan=turnaround({views:['front']})
  assert.deepEqual(Object.keys(plan),['revision','key','prompts'])
  assert.equal(plan.revision,'mannequin-v1')
  assert.equal(plan.key,'lime')
  assert.equal(plan.prompts.length,1)
  assert.deepEqual(plan.prompts[0].references,['blank-front'])
  assert.ok(plan.prompts[0].prompt.includes(cascade))
  assert.match(plan.prompts[0].prompt,/saturated lime green/)
  assert.match(plan.prompts[0].prompt,/opaque uniform light gray/)
})

test('turnaround holds the front fixed and references it for each additional camera',()=>{
  const plan=turnaround()
  const base=turnaround({views:['front']})
  assert.deepEqual(plan.prompts.map(p=>p.view),['front','wearerLeft','back'])
  assert.deepEqual(plan.prompts[0],base.prompts[0])
  assert.deepEqual(plan.prompts.slice(1).map(p=>p.references),[['approved-front','blank-wearerLeft'],['approved-front','blank-back']])
  assert.match(plan.prompts[1].prompt,/LEFT ear.*screen left/)
  assert.match(plan.prompts[2].prompt,/Straight rear/)
  assert.doesNotMatch(plan.prompts[0].prompt,/approved front/)
})

test('view labels are explicit and unique, and the style and key color reach every prompt',()=>{
  assert.throws(()=>turnaround({style:' '}),/Describe/)
  assert.throws(()=>turnaround({key:'blue'}),/contrasting/)
  assert.throws(()=>turnaround({views:['back']}),/front/)
  assert.throws(()=>turnaround({views:['front','front']}),/distinct/)
  assert.throws(()=>turnaround({views:['front','other']}),/distinct/)
  const plan=turnaround({views:['front','wearerLeft','back','wearerRight'],key:'magenta',style:'Emerald bob'})
  assert.match(plan.prompts[3].prompt,/RIGHT ear.*screen right/)
  assert.ok(plan.prompts.every(p=>p.prompt.includes('Emerald bob')&&p.prompt.includes('magenta')&&!p.prompt.includes('Soft black')))
})
