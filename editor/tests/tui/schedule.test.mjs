// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {scheduleValue} from '../../src/tui/schedule.mjs'

test('fixed stays at the start',()=>{
  assert.equal(scheduleValue(10,20,0,0),10)
  assert.equal(scheduleValue(10,20,0,.5),10)
  assert.equal(scheduleValue(10,20,0,1),10)
})
test('linear interpolates',()=>{
  assert.equal(scheduleValue(10,20,1,.5),15)
  assert.equal(scheduleValue(10,20,1,1),20)
})
test('quadratic eases in',()=>{
  assert.equal(scheduleValue(10,20,2,.5),12.5)
  assert.equal(scheduleValue(10,20,2,1),20)
})
test('log grows exponentially',()=>{
  assert.ok(Math.abs(scheduleValue(10,20,3,.5)-Math.sqrt(200))<1e-9)
  assert.equal(scheduleValue(10,20,3,0),10)
  assert.equal(scheduleValue(10,20,3,1),20)
})
test('log with a non-positive end falls back to linear',()=>{
  assert.equal(scheduleValue(10,0,3,.5),5)
})
