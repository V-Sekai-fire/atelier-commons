// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {readFileSync} from 'node:fs'
import {actionRank,layoutNodes} from '../../src/nodes/layout.mjs'

const domain=JSON.parse(readFileSync(new URL('../../src/nodes/domain.json',import.meta.url),'utf8'))

test('ranks follow requires',()=>{
  assert.equal(actionRank(domain,'rotate-frame'),0)
  assert.equal(actionRank(domain,'draw-line'),0)
  assert.equal(actionRank(domain,'offset-entity'),1)
  assert.equal(actionRank(domain,'export-character'),1)
})
test('layout places ranks left to right and tabs top to bottom',()=>{
  const placed=layoutNodes(domain,[
    {id:1,action:'export-character',kind:'field',tab:'Body'},
    {id:2,action:'set-numeric',kind:'field',tab:'Face'},
    {id:3,action:'set-numeric',kind:'field',tab:'Body'},
    {id:4,action:'offset-entity',kind:'fabric',tab:'Clothing'}
  ])
  const byId=Object.fromEntries(placed.map(p=>[p.id,p]))
  assert.equal(byId[2].x,byId[3].x)
  assert.ok(byId[3].y<byId[2].y)
  assert.ok(byId[1].x>byId[3].x)
  assert.ok(byId[4].x>byId[3].x)
})
