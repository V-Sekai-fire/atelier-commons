// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFile,readdir} from 'node:fs/promises'

const folder=new URL('../../src/physics/',import.meta.url)
const code=text=>text.replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm,'')

// A solver with modes is several solvers. Callers of the physics folder pass
// numbers, arrays and terms: never a name, a yes or no, or a choice of method.
export function modes(text){
  const s=code(text),found=[]
  for(const [,list] of s.matchAll(/(?:function\s*\w*\s*|=>?\s*)\(([^()]*(?:\([^()]*\)[^()]*)*)\)\s*(?:\{|=>)/g)){
    for(const m of list.matchAll(/(\w+)\s*=\s*(true|false|'[^']*'|"[^"]*"|`[^`]*`)/g))found.push(m[0])
    for(const m of list.matchAll(/\b(\w*(?:mode|option|variant|flag|method|kind|side|order|legacy|fallback)\w*)\b/gi))found.push(m[0])
  }
  for(const m of s.matchAll(/[!=]==?\s*(['"`])(?!number\1)\w+\1/g))found.push(m[0])
  return found
}
// Engines may round these differently, so equal input could part ways.
export function inexact(text){
  return [...code(text).matchAll(/Math\.(random|exp|expm1|log\w*|pow|cbrt|hypot|sin|cos|tan|a?sinh?|a?cosh?|a?tanh?2?)\b|\*\*|\bDate\b|performance\./g)].map(m=>m[0])
}

test('the physics folder has one path: no mode, and only arithmetic that every engine rounds alike',async()=>{
  const files=(await readdir(folder)).filter(f=>f.endsWith('.js'))
  assert.ok(files.length>=5)
  for(const file of files){
    const text=await readFile(new URL(file,folder),'utf8')
    assert.deepEqual(modes(text),[],file)
    assert.deepEqual(inexact(text),[],file)
  }
  // Planted: each of these must be seen.
  assert.equal(modes("export function stretch({ends,side='both',ramp=1}){}").length,2)
  assert.equal(modes("export function make({terms,exact=false}){}").length,1)
  assert.equal(modes("if(method==='fast')run()").length,1)
  assert.equal(inexact('const keep=Math.exp(-dt)+x**2 // Math.sin').length,2)
})
