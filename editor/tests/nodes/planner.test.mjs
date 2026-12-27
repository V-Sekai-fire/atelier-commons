// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {readFileSync} from 'node:fs'
import {plan} from '../../src/nodes/planner.mjs'

const domain=JSON.parse(readFileSync(new URL('../../src/nodes/domain.json',import.meta.url),'utf8'))

test('plans a chain in dependency order',()=>{
  const result=plan(domain,['export-character','set-numeric'],['field-exists'])
  assert.equal(result.reached,true)
  assert.deepEqual(result.steps.map(s=>s.action),['set-numeric','export-character'])
})
test('refuses when a require is never met',()=>{
  const result=plan(domain,['offset-entity'],[])
  assert.equal(result.reached,false)
  assert.equal(result.refusal,'unreachable')
  assert.deepEqual(result.pending,['offset-entity'])
})
test('rotates without prerequisites',()=>{
  const result=plan(domain,['rotate-frame'],[])
  assert.equal(result.reached,true)
  assert.deepEqual(result.steps.map(s=>s.action),['rotate-frame'])
})
test('an empty pending set is already reached',()=>{
  assert.deepEqual(plan(domain,[],[]),{reached:true,steps:[]})
})
