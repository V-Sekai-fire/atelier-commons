// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// One file of named arrays and settings: how a hairstyle, or the memory of a
// solver, goes from the editor to a program of ours. client/avbd_hair/
// array_file.gd reads it.
//
//   8 bytes  "ATELIER1"
//   uint32   length of the header, little endian like everything else
//   header   JSON: {settings, arrays: {name: [type, from, count]}}
//   arrays   each beginning a multiple of 16 bytes into the file
const types={f64:Float64Array,f32:Float32Array,i32:Int32Array,u16:Uint16Array,u8:Uint8Array}
const mark='ATELIER1',round=n=>n+15&~15
export function write_arrays(settings,arrays){
  const type=a=>Object.keys(types).find(k=>a instanceof types[k])
  // Where the arrays begin depends on how long the text of those places is.
  let header,from=0
  for(let start=0;;start=from){
    let at=start
    const table={}
    for(const name in arrays){table[name]=[type(arrays[name]),at,arrays[name].length];at=round(at+arrays[name].byteLength)}
    header=new TextEncoder().encode(JSON.stringify({settings,arrays:table}))
    from=round(12+header.length)
    if(from===start){
      const out=new Uint8Array(at)
      out.set(new TextEncoder().encode(mark));new DataView(out.buffer).setUint32(8,header.length,true);out.set(header,12)
      for(const name in arrays){const a=arrays[name];out.set(new Uint8Array(a.buffer,a.byteOffset,a.byteLength),table[name][1])}
      return out
    }
  }
}
export function read_arrays(bytes){
  const data=bytes.slice(),text=(a,b)=>new TextDecoder().decode(data.subarray(a,b))
  if(text(0,8)!==mark)throw Error('Not a file of arrays')
  const {settings,arrays}=JSON.parse(text(12,12+new DataView(data.buffer).getUint32(8,true)))
  return {settings,arrays:Object.fromEntries(Object.entries(arrays).map(([k,[t,from,n]])=>[k,new types[t](data.buffer,from,n)]))}
}
