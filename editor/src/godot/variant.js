// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Godot values in the bytes of Godot's own var_to_bytes (core/io/marshalls.cpp).
const utf8=new TextEncoder()
// A list of calls can pass 2 GB, so it grows by pieces and is never copied whole.
const piece=1<<24
export class Bytes{
  constructor(size=1<<16){this.parts=[];this.length=0;this.#open(size)}
  #open(size){this.data=new Uint8Array(size);this.view=new DataView(this.data.buffer);this.at=0}
  #close(){if(this.at)this.parts.push(this.data.subarray(0,this.at))}
  room(n){if(this.at+n>this.data.length){this.#close();this.#open(Math.max(n,Math.min(piece,this.data.length*2)))}}
  #took(n){this.at+=n;this.length+=n}
  u32(v){this.room(4);this.view.setUint32(this.at,v,true);this.#took(4)}
  f32(v){this.room(4);this.view.setFloat32(this.at,v,true);this.#took(4)}
  f64(v){this.room(8);this.view.setFloat64(this.at,v,true);this.#took(8)}
  i64(v){this.room(8);this.view.setBigInt64(this.at,BigInt(v),true);this.#took(8)}
  raw(bytes){
    this.room(bytes.byteLength)
    this.data.set(new Uint8Array(bytes.buffer,bytes.byteOffset,bytes.byteLength),this.at)
    this.#took(bytes.byteLength)
  }
  pad(){while(this.length%4){this.room(1);this.data[this.at]=0;this.#took(1)}}
  text(s){const b=utf8.encode(s);this.u32(b.length);this.raw(b);this.pad()}
  pieces(){return [...this.parts,this.data.subarray(0,this.at)]}
  done(){
    if(!this.parts.length)return this.data.subarray(0,this.at)
    const all=new Uint8Array(this.length)
    let at=0
    for(const part of this.pieces()){all.set(part,at);at+=part.length}
    return all
  }
}
class Value{constructor(type,value){this.type=type;this.value=value}}
const typed=type=>value=>new Value(type,value)
const make=type=>(...value)=>new Value(type,value)
// Plain numbers are ambiguous in JavaScript, so floats are always marked.
export const float=typed('float'),name=typed('StringName'),path=typed('NodePath')
export const vector2=make('Vector2'),vector3=make('Vector3'),quaternion=make('Quaternion'),color=make('Color')
// Columns of a 4x4 matrix, as glTF and three.js store them.
export const transform=typed('Transform3D')
export const strings=typed('PackedStringArray')
export const vectors2=typed('PackedVector2Array'),vectors3=typed('PackedVector3Array')
export const colors=typed('PackedColorArray') // four floats each
const ids={Vector2:5,Vector3:9,Quaternion:15,Color:20}
export function put(out,v){
  if(v===null||v===undefined)return out.u32(0)
  if(typeof v==='boolean'){out.u32(1);return out.u32(+v)}
  if(typeof v==='string'){out.u32(4);return out.text(v)}
  if(typeof v==='number'){
    if(!Number.isInteger(v))throw Error('Mark this number as a float: '+v)
    if(v===(v|0)){out.u32(2);return out.u32(v)}
    out.u32(2|1<<16);return out.i64(v)
  }
  if(v instanceof Uint8Array){out.u32(29);out.u32(v.length);out.raw(v);return out.pad()}
  if(v instanceof Int32Array){out.u32(30);out.u32(v.length);return out.raw(v)}
  if(v instanceof Float32Array){out.u32(32);out.u32(v.length);return out.raw(v)}
  if(Array.isArray(v)){out.u32(28);out.u32(v.length);for(const x of v)put(out,x);return}
  if(!(v instanceof Value)){
    const rows=Object.entries(v)
    out.u32(27);out.u32(rows.length)
    for(const [k,x] of rows){put(out,k);put(out,x)}
    return
  }
  const {type,value}=v
  if(ids[type]){out.u32(ids[type]);for(const x of value)out.f32(x);return}
  switch(type){
    case 'float':
      if(Math.fround(value)===value){out.u32(3);return out.f32(value)}
      out.u32(3|1<<16);return out.f64(value)
    case 'StringName':out.u32(21);return out.text(value)
    case 'NodePath':{
      const [nodes,...sub]=value.split(':'),absolute=nodes.startsWith('/')
      const names=nodes.split('/').filter(Boolean)
      out.u32(22);out.u32((names.length|0x80000000)>>>0);out.u32(sub.length);out.u32(+absolute)
      for(const x of [...names,...sub])out.text(x)
      return
    }
    case 'Transform3D':
      out.u32(18)
      for(let row=0;row<3;row++)for(let column=0;column<3;column++)out.f32(value[column*4+row])
      for(let k=12;k<15;k++)out.f32(value[k])
      return
    case 'PackedStringArray':
      out.u32(34);out.u32(value.length)
      for(const s of value){const b=utf8.encode(s);out.u32(b.length+1);out.raw(b);out.raw(new Uint8Array(1));out.pad()}
      return
    case 'PackedVector2Array':out.u32(35);out.u32(value.length/2);return out.raw(value)
    case 'PackedColorArray':out.u32(37);out.u32(value.length/4);return out.raw(value)
    case 'PackedVector3Array':out.u32(36);out.u32(value.length/3);return out.raw(value)
  }
  throw Error('Unsupported Godot value '+type)
}
export function variantBytes(v){const out=new Bytes(256);put(out,v);return out.done()}
