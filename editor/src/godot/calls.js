// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A list of Godot calls: create, set and call. The Companion's guest plays it
// on Godot's own object core and saves the scene.
import {Bytes,variantBytes} from './variant.js'
const CREATE_VALUE=17,CREATE_OBJECT=32,CALL=1,SET=46,MAKER=0xffffffff
export class Register{constructor(id){this.id=id}}
export class CallList{
  constructor(){
    this.out=new Bytes(1<<20);this.count=0;this.registers=1
    for(const v of [0x50415447,1,0,0])this.out.u32(v)
  }
  #next(){return new Register(this.registers++)}
  value(v){
    const r=this.#next(),bytes=variantBytes(v)
    this.count++
    this.out.u32(CREATE_VALUE);this.out.u32(r.id);this.out.u32(bytes.length);this.out.raw(bytes);this.out.pad()
    return r
  }
  #register(v){return v instanceof Register?v:this.value(v)}
  #create(kind,type,properties,r=this.#next()){
    this.count++
    this.out.u32(CREATE_OBJECT);this.out.u32(r.id);this.out.u32(kind);this.out.text(type)
    for(const [key,v] of Object.entries(properties))this.set(r,key,v)
    return r
  }
  resource(type,properties={}){return this.#create(1,type,properties)}
  node(type,name,properties={}){return this.#create(0,type,{name,...properties})}
  set(object,key,v){
    const r=this.#register(v)
    this.count++
    this.out.u32(SET);this.out.u32(object.id);this.out.text(key);this.out.u32(r.id)
  }
  #invoke(target,method,args){
    const list=args.map(v=>this.#register(v)),r=this.#next()
    this.count++
    this.out.u32(CALL);this.out.u32(r.id);this.out.u32(target);this.out.text(method);this.out.u32(list.length)
    for(const a of list)this.out.u32(a.id)
    return r
  }
  call(object,method,...args){return this.#invoke(object.id,method,args)}
  // Makers run Godot's own packing on the Companion side.
  maker(method,...args){return this.#invoke(MAKER,method,args)}
  // Containers that hold objects are filled by calls, one item at a time.
  array(items){const r=this.value([]);for(const v of items)this.call(r,'push_back',v);return r}
  dictionary(rows){const r=this.value({});for(const [k,v] of rows)this.call(r,'set',k,v);return r}
  add(parent,node,owner){
    this.call(parent,'add_child',node)
    this.set(node,'owner',owner)
    return node
  }
  finish(root){
    const scene=this.#create(1,'PackedScene',{},new Register(0))
    this.call(scene,'pack',root)
    const pieces=this.out.pieces(),head=new DataView(pieces[0].buffer)
    head.setUint32(8,this.count,true)
    head.setUint32(12,this.registers,true)
    return new Blob(pieces)
  }
}
