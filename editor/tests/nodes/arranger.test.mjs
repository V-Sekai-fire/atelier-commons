// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {arrangeNodes} from '../../src/nodes/arranger.mjs'

const portY=()=>18
const sizes=ids=>Object.fromEntries(ids.map(id=>[id,{width:220,height:66}]))

test('sources go left of their consumers',()=>{
  const result=arrangeNodes({ids:['a','b','c'],sizes:sizes(['a','b','c']),connections:[{from:'a',to:'c'},{from:'b',to:'c'}],portY})
  assert.ok(result.a.x<result.c.x)
  assert.ok(result.b.x<result.c.x)
  assert.equal(result.a.x,result.b.x)
})
test('no two nodes overlap',()=>{
  const ids=['a','b','c','d','e','f']
  const connections=[{from:'a',to:'d'},{from:'b',to:'d'},{from:'c',to:'e'},{from:'d',to:'f'},{from:'e',to:'f'}]
  const result=arrangeNodes({ids,sizes:sizes(ids),connections,portY,gapV:12,gapH:100})
  for(let i=0;i<ids.length;i++)for(let j=i+1;j<ids.length;j++){
    const A=result[ids[i]],B=result[ids[j]]
    const overlap=Math.abs(A.x-B.x)<220&&Math.abs(A.y-B.y)<66
    assert.equal(overlap,false,`${ids[i]} overlaps ${ids[j]}`)
  }
})
test('a chain places each layer right of the last',()=>{
  const result=arrangeNodes({ids:['a','b','c'],sizes:sizes(['a','b','c']),connections:[{from:'a',to:'b'},{from:'b',to:'c'}],portY})
  assert.ok(result.a.x<result.b.x&&result.b.x<result.c.x)
})
test('disconnected nodes share the first layer',()=>{
  const result=arrangeNodes({ids:['a','b'],sizes:sizes(['a','b']),connections:[],portY})
  assert.equal(result.a.x,result.b.x)
})
