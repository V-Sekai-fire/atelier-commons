// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {test} from 'node:test'
import assert from 'node:assert/strict'
import * as T from 'three'
import {exportGeometry} from '../../src/studio/bake.js'
import {skinSurface} from '../../src/studio/rig-export.js'

// Two triangles share an edge that the texture layout cuts, so the welded
// points 1 and 2 each appear twice in the exported vertices.
const points=[[0,0,0],[1,0,0],[0,1,0],[1,1,0]],baseIndex=Uint32Array.of(2,1,0,3,1,2)
const indices=Uint32Array.of(2,1,0,4,3,5),expected=[...baseIndex].flatMap(i=>points[i])
const rows=list=>Float32Array.from(list.flat())
function figure(welded){
  const stored=welded?points:[...baseIndex].map(i=>points[i])
  const geometry=new T.BufferGeometry()
  for(const key of ['position','normal'])geometry.setAttribute(key,new T.BufferAttribute(rows(stored),3))
  const joints=welded?[0,1,2,3]:[...baseIndex]
  const body={baseIndex,indices,uv:new Float32Array(12),vertexCount:stored.length,triangles:welded?Uint32Array.from(indices,i=>baseIndex[i]):indices,
    skinIndices:Uint16Array.from(joints.flatMap(i=>[i,0,0,0])),skinWeights:rows(joints.map(()=>[1,0,0,0]))}
  return {body,geometry,exportNormals:()=>geometry.attributes.normal}
}
for(const welded of [true,false])test('exported vertices and weights keep their place on '+(welded?'welded':'expanded')+' bodies',()=>{
  const f=figure(welded),g=exportGeometry(f)
  assert.deepEqual([...g.attributes.position.array],expected)
  assert.deepEqual([...g.attributes.normal.array],expected)
  skinSurface(g,f.body,{})
  assert.deepEqual([...g.attributes.skinIndex.array].filter((_,i)=>i%4===0),[...baseIndex])
})
