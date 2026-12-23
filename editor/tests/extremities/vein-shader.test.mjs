// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {test} from 'node:test'
import assert from 'node:assert/strict'
import {footVeinGLSL,footVeinPaths,veinSpan} from '../../src/extremities/foot-veins.js'
import {handVeinGLSL,handVeinRoutes} from '../../src/extremities/hand-veins.js'

// A route suppressed by a style must never strand a visible branch.
// The full, unfiltered graph can hide these errors at shared junctions.
function activePaths(anchor,branches){
  return footVeinPaths.filter(path=>path.visibility[anchor]>0&&(!path.fine||branches))
}
test('each vascular variant stays connected with or without its tributaries',()=>{
  for(const pattern of [0,1,2,3])for(const branches of [false,true]){
    const paths=activePaths(pattern,branches),links=new Map()
    const tips=new Set()
    for(const {points} of paths)for(const [i,[p,,strength]] of points.entries()){
      if(!links.has(p))links.set(p,new Set())
      if(!strength)tips.add(p)
      if(i===0)continue
      const from=points[i-1][0]
      links.get(from).add(p)
      links.get(p).add(from)
    }
    for(const [p,neighbors] of links)if(neighbors.size===1)
      assert.ok(tips.has(p),'exposed end should fade at '+p)
    const reached=new Set([paths[0].points[0][0]])
    for(const p of reached)for(const next of links.get(p))reached.add(next)
    assert.equal(reached.size,links.size)
  }
})

test('pattern zero retains the original network and each variant changes a main route',()=>{
  const original=activePaths(0,true)
  assert.equal(original.length,15)
  assert.equal(original.reduce((n,p)=>n+p.points.length-1,0),36)
  assert.ok(original.every(p=>p.visibility[0]===1))
  for(const path of footVeinPaths){
    assert.equal(path.visibility.length,4)
    assert.ok(path.visibility.every(v=>Number.isFinite(v)&&v>=0&&v<=1))
  }
  const signatures=new Set()
  for(const anchor of [0,1,2,3]){
    const main=activePaths(anchor,false)
    assert.ok(activePaths(anchor,true).length>main.length)
    signatures.add(JSON.stringify(main.map(p=>p.points)))
  }
  assert.equal(signatures.size,4)
})

test('swept and outer layouts taper toward the toes without a loop across the instep',()=>{
  for(const pattern of [1,2]){
    const points=new Set()
    let edges=0
    for(const route of activePaths(pattern,true)){
      const path=route.points
      assert.equal(path.at(-1)[2],0)
      assert.ok(path.at(-1)[1]<path[0][1])
      for(let i=0;i<path.length;i++){
        points.add(path[i][0])
        if(i)assert.ok(path[i][0][1]>path[i-1][0][1])
      }
      edges+=path.length-1
    }
    assert.equal(edges,points.size-1)
  }
})

// The shader reads the network from tables, so a wrong range would silently
// drop or repeat a vessel. Read the tables back and compare every segment.
test('the shader tables hold every segment of both networks once and in order',()=>{
  const table=(source,name)=>{
    const [,count,body]=source.match(new RegExp('const \\w+ '+name+'\\[(\\d+)\\]=\\w+\\[\\]\\((.*)\\);'))
    const rows=[...body.matchAll(/vec\d\(([^)]*)\)/g)].map(m=>m[1].split(',').map(Number))
    assert.equal(rows.length,+count)
    assert.ok(rows.flat().every(Number.isFinite),name)
    return rows
  }
  for(const [source,prefix,paths] of [[footVeinGLSL,'vein',footVeinPaths],[handVeinGLSL,'handVein',handVeinRoutes]]){
    const parts=['Basis','Curve','Shape','Rates'].map(part=>table(source,prefix+part))
    const ranges=table(source,prefix+'Range')
    assert.equal(ranges.length,paths.length)
    let next=0
    for(const [k,{points,fine}] of paths.entries()){
      assert.deepEqual(ranges[k],[next,next+points.length-1,fine?1:0])
      for(let i=0;i<points.length-1;i++,next++)veinSpan(points,i).forEach((row,part)=>row.forEach((value,j)=>
        assert.ok(Math.abs(value-parts[part][next][j])<1e-5)))
    }
    assert.ok(parts.every(rows=>rows.length===next))
  }
})
