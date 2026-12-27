// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {freeform,category,numeric,isNumericValue,clampNumeric,isCategoryValue,tabOf,TABS} from '../../src/app/custom-intern.js'

test('freeform strings pass through as data',()=>{
  assert.deepEqual(freeform('Note','hello'),{kind:'freeform',label:'Note',value:'hello'})
})
test('numerics accept in-range values and refuse the rest',()=>{
  const f=numeric('Damping',1,{min:0,max:100})
  assert.equal(isNumericValue(f,50),true)
  assert.equal(isNumericValue(f,100),true)
  assert.equal(isNumericValue(f,-.1),false)
  assert.equal(isNumericValue(f,101),false)
  assert.equal(isNumericValue(f,NaN),false)
  assert.equal(clampNumeric(f,50),50)
  assert.equal(clampNumeric(f,101),1)
})
test('integer numerics refuse fractions',()=>{
  const f=numeric('Iterations',4,{min:0,max:100,integer:true})
  assert.equal(isNumericValue(f,5),true)
  assert.equal(isNumericValue(f,5.5),false)
  assert.equal(clampNumeric(f,5.5),4)
})
test('categories accept only their options, by string form',()=>{
  const f=category('Curve',[['0','Fixed'],['1','Linear']],'1')
  assert.equal(isCategoryValue(f,'0'),true)
  assert.equal(isCategoryValue(f,1),true)
  assert.equal(isCategoryValue(f,'2'),false)
  assert.equal(isCategoryValue(f,''),false)
})
test('tabs follow the editor tab order',()=>{
  assert.deepEqual(TABS,['Body','Face','Eyes','Hair','Hands','Feet','Style','Clothing','Pose','Dynamics','Animation'])
  assert.equal(tabOf('body:icp'),'Body')
  assert.equal(tabOf('face:lmDamping'),'Face')
  assert.equal(tabOf('refinement:bending'),'Pose')
  assert.equal(tabOf('icpCurve'),'Body')
  assert.equal(tabOf('note'),'Body')
})
