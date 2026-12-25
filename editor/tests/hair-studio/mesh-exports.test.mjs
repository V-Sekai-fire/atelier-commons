// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {unzipSync} from 'fflate'
import {scalpGrid,xgenZip} from '../../src/hair-studio/mesh-exports.js'
import {encodeCardsAtlasPng,exportCardsGlb} from '../../src/hair-studio/cardsGltfExport.ts'

const radius=()=>100
test('the scalp for XGen carries the root coordinates of the strands and faces outward',()=>{
  const {scalpPositions:p,scalpUv:uv,scalpIndices:f}=scalpGrid(radius)
  for(let i=0;i<p.length/3;i++){
    const x=p[3*i],y=p[3*i+2]-1.61,z=-p[3*i+1]-.01
    assert(Math.abs(Math.hypot(x,y,z)-.1)<1e-6)
    // The same map that names the root of a strand in bake.js.
    const u=.5+Math.atan2(x,z)/(2*Math.PI),v=.5+Math.atan2(y,Math.hypot(x,z))/Math.PI
    assert(Math.min(Math.abs(u-uv[2*i]),1-Math.abs(u-uv[2*i]))<1e-5&&Math.abs(v-uv[2*i+1])<1e-5)
  }
  for(let i=0;i<f.length;i+=3){
    const [a,b,c]=[0,1,2].map(k=>Array.from(p.subarray(3*f[i+k],3*f[i+k]+3)))
    const e=b.map((x,d)=>x-a[d]),g=c.map((x,d)=>x-a[d])
    const n=[e[1]*g[2]-e[2]*g[1],e[2]*g[0]-e[0]*g[2],e[0]*g[1]-e[1]*g[0]]
    assert(n[0]*a[0]+n[1]*(a[1]+.01)+n[2]*(a[2]-1.61)>0)
  }
})
test('an XGen package holds curves, the scalp and the Maya script',async()=>{
  const data={},N=24
  for(const [name,n] of [['guide',5],['render',20]]){
    const P=new Float32Array(n*N*3)
    for(let i=0;i<n;i++)for(let j=0;j<N;j++)P.set([.1*Math.sin(i),-.1*Math.cos(i),1.6-.01*j],3*(i*N+j))
    Object.assign(data,{[name+'Positions']:P,[name+'Offsets']:Int32Array.from({length:n+1},(_,i)=>i*N),[name+'Count']:n,
      [name+'Color']:new Float32Array(n*N*4).fill(.5),[name+'Radius']:new Float32Array(n*N).fill(.00004),
      [name+'RootUv']:Float32Array.from({length:2*n},(_,i)=>i/(2*n)),[name+'LockId']:new Int32Array(n)})
  }
  for(const interactive of [false,true]){
    const files=unzipSync(await xgenZip(data,radius,'my-hair',interactive)),names=Object.keys(files)
    assert.equal(names.length,4)
    for(const name of names.filter(name=>name.endsWith('.abc')))
      assert.equal(Buffer.from(files[name].subarray(0,5)).toString(),'Ogawa')
    assert(names.some(name=>name.endsWith('_scalp.abc'))&&names.some(name=>name.endsWith('_maya_xgen.py')))
  }
})
test('a card file is a complete GLB with its texture inside',async()=>{
  const plane={semantic:0x201,width:2,height:2,rowOrder:0,rgba8:Uint8Array.from({length:16},(_,i)=>i*16)}
  assert.deepEqual([...encodeCardsAtlasPng(plane).subarray(0,8)],[137,80,78,71,13,10,26,10])
  const cards={positions:new Float32Array([0,0,0,1,0,0,0,0,1]),normals:new Float32Array([0,-1,0,0,-1,0,0,-1,0]),
    tangents:new Float32Array([1,0,0,1,1,0,0,1,1,0,0,1]),uvs:new Float32Array(6),colors:new Float32Array(12).fill(1),
    indices:new Uint32Array([0,1,2]),atlasPlanes:[plane],stats:{vertexCount:3,materialMode:2}}
  const buffer=await exportCardsGlb(cards,{alphaMode:'mask',alphaCutoff:.36,roughness:.5,normalStrength:1}).arrayBuffer()
  const view=new DataView(buffer)
  assert.equal(view.getUint32(8,true),buffer.byteLength)
  const json=JSON.parse(Buffer.from(buffer,20,view.getUint32(12,true)))
  // Z up becomes Y up.
  assert.deepEqual(json.accessors[0].max,[1,1,0])
  assert.equal(json.images.length,1)
  cards.indices[0]=9
  assert.throws(()=>exportCardsGlb(cards,{alphaMode:'mask',alphaCutoff:.36,roughness:.5,normalStrength:1}),/Invalid Cards geometry/)
})
