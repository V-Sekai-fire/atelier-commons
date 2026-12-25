// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The rotation solver of sinew-mocap/solve (core/rotation-star), compiled from its
// C by rotation-star.sh. Rotations are row-major 3x3 matrices throughout.
//   node scripts/gallery-import/rotation-star.mjs <rotation-star.wasm> <oracle.txt>
// checks the build against that repository's Lean oracle, with planted errors.
import {readFile} from 'node:fs/promises'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'

export async function rotationStar(file){
  const {instance}=await WebAssembly.instantiate(await readFile(file),{env:{sin:Math.sin,cos:Math.cos,atan2:Math.atan2}})
  const {memory,__heap_base,...api}=instance.exports
  const base=__heap_base.value+7&~7
  const need=base+8*4096-memory.buffer.byteLength
  if(need>0)memory.grow(Math.ceil(need/65536))
  const heap=()=>new Float64Array(memory.buffer,base,4096)
  const at=n=>base+8*n
  const read=(from,count)=>Array.from(heap().subarray(from,from+count))
  return {
    starKabsch(target,source){
      heap().set(target,0);heap().set(source,21)
      api.rs_star_kabsch(at(0),at(21),at(42))
      return read(42,9)
    },
    swingTwist(r,axis,control=false){
      heap().set(r,0)
      api[control?'rs_swing_twist_any':'rs_swing_twist'](at(0),axis,at(9),at(18),at(27))
      return {swing:read(9,9),twist:read(18,9),angle:read(27,1)[0]}
    },
    align(target,source){
      heap().set(target,0);heap().set(source,1024)
      api.rs_align(at(0),at(1024),target.length/3,at(2048))
      return read(2048,9)
    },
    // The rotation that best carries weighted source directions onto target directions.
    // Each direction enters as a pair of opposite points, like the axes of a star, so
    // one direction alone is completed with the shortest arc and adds no twist.
    match(pairs){
      const target=[],source=[]
      for(const {to,from,weight=1} of pairs)for(const s of [weight,-weight]){
        target.push(...to.map(v=>v*s));source.push(...from.map(v=>v*s))
      }
      if(pairs.length>64)throw Error('Too many directions.')
      heap().set(target,0);heap().set(source,1024)
      api.rs_cov(at(0),at(1024),pairs.length*2,at(2048))
      api.rs_kabsch(at(2048),at(2057))
      return read(2057,9)
    }
  }
}

export function oracleCheck(star,text){
  const number=token=>{const v=new DataView(new ArrayBuffer(8));v.setBigUint64(0,BigInt('0x'+token));return v.getFloat64(0)}
  const worst={star:0,split:0,align:0},caught={star:0,split:0,align:0},cases={star:0,split:0,align:0}
  const gap=(a,b)=>a.reduce((m,v,i)=>Math.max(m,Number.isFinite(v)?Math.abs(v-b[i]):Infinity),0)
  const see=(kind,got,want,control)=>{
    cases[kind]++
    worst[kind]=Math.max(worst[kind],gap(got,want))
    if(gap(control,want)>1e-12)caught[kind]++
  }
  for(const line of text.split('\n').filter(Boolean)){
    const [tag,...tokens]=line.trim().split(/\s+/)
    if(tag==='K'){
      const v=tokens.map(number),target=v.slice(0,21),moved=target.slice()
      moved[4]+=.05;moved[5]+=.03
      see('star',star.starKabsch(target,v.slice(21,42)),v.slice(42),star.starKabsch(moved,v.slice(21,42)))
    }else if(tag==='S'){
      const r=tokens.slice(0,9).map(number),axis=Number(tokens[9]),want=tokens.slice(10).map(number)
      const flat=({swing,twist,angle})=>[...swing,...twist,angle]
      see('split',flat(star.swingTwist(r,axis)),want,flat(star.swingTwist(r,axis,true)))
    }else if(tag==='A'){
      const n=Number(tokens[0]),v=tokens.slice(1).map(number),target=v.slice(0,3*n),source=v.slice(3*n,6*n)
      const c=Math.cos(1e-3),s=Math.sin(1e-3)
      const turned=source.map((_,i)=>i%3===0?c*source[i]-s*source[i+1]:i%3===1?s*source[i-1]+c*source[i]:source[i])
      see('align',star.align(target,source),v.slice(6*n),star.align(target,turned))
    }else throw Error('Unexpected oracle line '+tag)
  }
  return {worst,caught,cases,pass:Object.keys(cases).every(k=>cases[k]>0&&worst[k]<=1e-12&&caught[k]>0)}
}

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const result=oracleCheck(await rotationStar(process.argv[2]),await readFile(process.argv[3],'utf8'))
  console.log(result,result.pass?'PASS':'FAIL')
  process.exitCode=result.pass?0:1
}
