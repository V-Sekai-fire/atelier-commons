// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The reference bytes are var_to_bytes() of the same values in stock Godot 4.8.
import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import * as g from '../../src/godot/variant.js'

const reference=JSON.parse(readFileSync(new URL('variants.json',import.meta.url),'utf8'))
const f32=(...a)=>Float32Array.from(a)
const values={nil:null,true:true,int:7,negative:-3,long:5000000000,half:g.float(.5),tenth:g.float(.1),string:'héllo',empty:'',
  name:g.name('rest'),path:g.path('../Skeleton/Body:JawOpen'),root:g.path('/root/A'),vector2:g.vector2(1,2),vector3:g.vector3(1,2,3),
  quaternion:g.quaternion(0,0,0,1),color:g.color(.5,.25,1,1),transform:g.transform([1,2,3,0,4,5,6,0,7,8,9,0,10,11,12,1]),
  array:[1,'a',null],dictionary:{a:1,b:[2]},bytes:Uint8Array.of(1,2,3,4,5),ints:Int32Array.of(1,-2),floats:f32(.5,1),
  strings:g.strings(['JawOpen','abc','']),vectors2:g.vectors2(f32(1,2)),vectors3:g.vectors3(f32(1,2,3,4,5,6)),
  colors:g.colors(f32(.5,.25,1,1,0,1,0,.5))}
const encode=v=>Buffer.from(g.variantBytes(v)).toString('base64')

test('every value has the bytes Godot writes',()=>{
  assert.deepEqual(Object.keys(values).sort(),Object.keys(reference).sort())
  for(const [key,v] of Object.entries(values))assert.equal(encode(v),reference[key],key)
  assert.notEqual(encode(g.float(.25)),reference.half,'control: another value has other bytes')
})
test('an unmarked fraction is refused, because Godot keeps ints and floats apart',()=>{
  assert.throws(()=>g.variantBytes(.5),/float/)
})

test('bytes written across pieces are the bytes written at once',()=>{
  const small=new g.Bytes(4),large=new g.Bytes(1<<16)
  const long=Uint8Array.from({length:1001},(_,i)=>i%251)
  for(const out of [small,large])for(let i=0;i<20;i++){
    out.u32(i);out.text('né'+i);out.f64(i/3);out.i64(-i);out.raw(long);out.pad();out.f32(i)
  }
  assert.equal(large.pieces().length,1)
  assert.ok(small.pieces().length>1,'the small one had to grow')
  assert.equal(small.length,large.length)
  assert.equal(small.pieces().reduce((n,p)=>n+p.length,0),small.length)
  assert.deepEqual(Buffer.from(small.done()),Buffer.from(large.done()))
  assert.deepEqual(Buffer.concat(small.pieces()),Buffer.from(large.done()))
})
