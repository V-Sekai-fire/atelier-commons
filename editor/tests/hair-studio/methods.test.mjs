// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {hairMethods,defaultHairMethod} from '../../src/hair-studio/methods.js'
import {project} from '../../src/app/models.js'
import {normalizeProject,bundle,readProject} from '../../src/app/storage.js'
import {settings} from '../../src/hair-studio/curves.js'
import {restoreTab} from '../../src/app/reset.js'

const reopened=async s=>normalizeProject(await readProject(await bundle(s)))

test('a new character starts on the first way to make hair',()=>{
  assert.deepEqual(Object.keys(hairMethods),['mesh','library','generate'])
  assert.equal(Object.keys(hairMethods)[0],defaultHairMethod)
  assert.equal(project('neutral','epic').look.hairMethod,'mesh')
  // The other body has no strand editor.
  assert.equal('hairMethod' in project('neutral','momentum').look,false)
})
test('the choice is saved with the project',async()=>{
  for(const method of Object.keys(hairMethods)){
    const s=project('neutral','epic')
    s.look.hairMethod=method
    assert.equal((await reopened(s)).look.hairMethod,method)
  }
})
test('a project from before the choice keeps its hair and opens as it did',async()=>{
  const s=project('neutral','epic'),groom={...settings('waves'),title:'Mine',length:92}
  delete s.look.hairMethod
  Object.assign(s.look,{hair:'studio',groom,showHair:true})
  const old=await reopened(s)
  assert.equal('hairMethod' in old.look,false)
  assert.deepEqual(old.look.groom,groom)
  assert.equal(old.look.hair,'studio')
  // The planted fault: a file with no look at all must not pick up the new default either.
  const {look,...bare}=s
  assert.equal('hairMethod' in normalizeProject(bare).look,false)
  s.look.hairMethod='toString'
  assert.equal('hairMethod' in normalizeProject(s).look,false)
})
test('resetting hair also restores the way it is made',()=>{
  const base=project('neutral','epic'),s=structuredClone(base)
  s.look.hairMethod='generate'
  assert.equal(restoreTab(s,base,'Hair','Hairstyle').look.hairMethod,'mesh')
})
