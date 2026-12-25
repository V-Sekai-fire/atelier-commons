// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {starter,starters} from '../../src/hair-studio/starter.js'
import {fitDefaults,fittedGeometry} from '../../src/hair-studio/import.js'
import {settings,validateGroom} from '../../src/hair-studio/curves.js'
import {scalpRadius} from '../../src/portrait/scalp.js'
import {seat} from '../../src/hair-studio/seat.js'
import {madeHead} from './truth/head.mjs'

const head=madeHead(),scalp=scalpRadius(head)

for(const name of Object.keys(starters))test('the '+name+' shape is sound and lands on the head',()=>{
  const data=starter(name,scalp,seat(head,head,starters[name].facial)),{positions,indices}=data
  // Every edge of a closed surface is walked once in each direction.
  const edges=new Set()
  for(let i=0;i<indices.length;i+=3)for(let k=0;k<3;k++){
    const edge=indices[i+k]+':'+indices[i+(k+1)%3]
    assert(!edges.has(edge))
    edges.add(edge)
  }
  // A beard is one open sheet over the skin.
  if(!starters[name].facial)for(const edge of edges)assert(edges.has(edge.split(':').reverse().join(':')))
  let volume=0
  for(let i=0;i<indices.length;i+=3){
    const [a,b,c]=[0,1,2].map(k=>positions.subarray(3*indices[i+k],3*indices[i+k]+3))
    volume+=a[0]*(b[1]*c[2]-b[2]*c[1])+a[1]*(b[2]*c[0]-b[0]*c[2])+a[2]*(b[0]*c[1]-b[1]*c[0])
  }
  if(!starters[name].facial)assert(volume>0,'triangles face outward')
  const fit={...fitDefaults,...data.fit}
  validateGroom({...settings('custom'),pending:true,fit},true)
  const fitted=fittedGeometry(data,fit).attributes.position.array
  let largest=0
  for(let i=0;i<fitted.length;i+=3)largest=Math.max(largest,
    Math.hypot(fitted[i]-positions[i],fitted[i+1]-positions[i+1]-1.61,fitted[i+2]-positions[i+2]-.01))
  assert(largest<.004,'the fit moves a starter by '+largest)
})
