// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Read the GLB files this editor writes. Other files belong in a full loader.
const types={5120:Int8Array,5121:Uint8Array,5122:Int16Array,5123:Uint16Array,5125:Uint32Array,5126:Float32Array}
const widths={SCALAR:1,VEC2:2,VEC3:3,VEC4:4,MAT4:16}
const scales={5120:127,5121:255,5122:32767,5123:65535}
export function readGlb(bytes){
  const view=new DataView(bytes.buffer,bytes.byteOffset,bytes.byteLength)
  if(view.getUint32(0,true)!==0x46546c67)throw Error('Not a GLB file.')
  const size=view.getUint32(12,true),json=JSON.parse(new TextDecoder().decode(bytes.subarray(20,20+size)))
  const bin=20+size<bytes.length?bytes.subarray(28+size):new Uint8Array(0)
  const raw=(index,offset,componentType,length)=>{
    const {byteOffset=0,byteStride}=json.bufferViews[index],Type=types[componentType]
    if(byteStride)return {start:byteOffset+offset,byteStride,Type}
    const start=byteOffset+offset
    return new Type(bin.slice(start,start+length*Type.BYTES_PER_ELEMENT).buffer)
  }
  function accessor(index){
    const a=json.accessors[index],width=widths[a.type],length=a.count*width,Type=types[a.componentType]
    let out=new Type(length)
    if(a.bufferView!==undefined){
      const data=raw(a.bufferView,a.byteOffset||0,a.componentType,length)
      if(data instanceof Type)out=data
      else{
        const item=width*Type.BYTES_PER_ELEMENT
        const to=new Uint8Array(out.buffer)
        for(let i=0;i<a.count;i++)to.set(bin.subarray(data.start+i*data.byteStride,data.start+i*data.byteStride+item),i*item)
      }
    }
    if(a.sparse){
      const {count,indices,values}=a.sparse
      const at=raw(indices.bufferView,indices.byteOffset||0,indices.componentType,count)
      const v=raw(values.bufferView,values.byteOffset||0,a.componentType,count*width)
      for(let i=0;i<count;i++)for(let j=0;j<width;j++)out[at[i]*width+j]=v[i*width+j]
    }
    if(a.normalized&&Type!==Float32Array)out=Float32Array.from(out,v=>Math.max(-1,v/scales[a.componentType]))
    return {array:out,count:a.count,width}
  }
  const image=index=>{
    const {bufferView,mimeType}=json.images[json.textures[index].source]
    const {byteOffset=0,byteLength}=json.bufferViews[bufferView]
    return new Blob([bin.subarray(byteOffset,byteOffset+byteLength)],{type:mimeType})
  }
  return {json,accessor,image}
}
