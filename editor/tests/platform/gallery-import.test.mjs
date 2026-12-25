// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {dress,garments,pieces,readPiece} from '../../scripts/gallery-import/clothing-terms.mjs'
import {exp,log,outline} from '../../scripts/gallery-import/mhr-fit.mjs'
import {effort,nearness} from '../../scripts/gallery-import/fuse-views.mjs'
import {matrixOf,quaternionOf} from '../../scripts/gallery-import/pose-fit.mjs'
import {restKind} from '../../scripts/gallery-import/settle.mjs'
import {garmentPresets} from '../../src/clothing/atelier.js'
import {fabrics} from '../../src/clothing/wardrobe.js'
import {buildOutfit} from '../../src/content/library-check.js'

test('the clothing table names only garments, fabrics and values the editor has',()=>{
  const known=new Set(garmentPresets.map(p=>p.id))
  for(const p of pieces){
    if(p.preset)assert.ok(known.has(p.preset),p.preset)
    if(p.fabric)assert.ok(Object.hasOwn(fabrics,p.fabric),p.fabric)
  }
})

test('a costume line becomes pieces with their colour, fabric and length',()=>{
  const read=dress('Burgundy turtleneck・brown leather midi skirt・black tights・suede boots・mini bag・gold necklace'.split('・'))
  assert.deepEqual(read.pieces.map(p=>p.preset),['tights','pleats','sweater','boots','pendant'])
  const [,skirt]=read.pieces
  assert.deepEqual([skirt.colour,skirt.fabric,skirt.length],['#6b4a35','leather',180])
  assert.equal(read.covered,true)
  const wardrobe=buildOutfit({pieces:garments(read.pieces)})
  assert.equal(wardrobe.items.filter(i=>i.visible).length,5)
})

test('an outfit without its main pieces is not covered, and says what is missing',()=>{
  const read=dress(['White bikini','straw hat','sandals'])
  assert.equal(read.covered,false)
  assert.deepEqual(read.missing,['bodysuit','hat','sandals'])
  assert.equal(dress(['Ivory cardigan','jeans']).covered,false)
  assert.equal(readPiece('denim shorts').preset,'cutoff')
  assert.equal(readPiece('black mini shirt dress').kind,'dress')
})

test('steps on SO(3) come back through the logarithm, up to a half turn',()=>{
  for(const w of [[0,0,0],[.3,-.2,.1],[2,1,-1],[0,3.1,0],[1e-7,0,0]]){
    const back=log(exp(w))
    assert.ok(Math.hypot(...back.map((v,i)=>v-w[i]))<1e-5,String(w))
    const R=exp(w),again=matrixOf(quaternionOf(R))
    assert.ok(R.every((v,i)=>Math.abs(v-again[i])<1e-9),String(w))
  }
})

test('leaning over the feet is easier to hold than hanging behind them',()=>{
  const stand=Array.from({length:33},()=>[0,0,0])
  const put=(i,p)=>{stand[i]=p}
  for(const [s,x] of [[0,.1],[1,-.1]]){put(11+s,[x*1.8,1.4,0]);put(13+s,[x*2,1.1,0]);put(15+s,[x*2,.85,0]);put(23+s,[x,.9,0]);put(25+s,[x,.5,0]);put(27+s,[x,.08,0]);put(7+s,[x*.6,1.6,0])}
  const back=stand.map(p=>p.slice())
  for(const i of [7,8,11,12,13,14,15,16])back[i][2]-=(back[i][1]-.9)*.9
  assert.ok(effort(stand)<effort(back))
})

test('an outline measures distance outside the figure and ignores the picture border',()=>{
  // A 4 by 4 block in a 12 by 10 grid.
  const cells=Array.from({length:120},(_,i)=>{const x=i%12,y=(i-x)/12;return x>=4&&x<8&&y>=3&&y<7?1:0}),runs=[]
  let last=0,n=0
  for(const v of cells){if(v===last)n++;else{runs.push(n);last=v;n=1}}
  runs.push(n)
  const o=outline({w:12,h:10,runs})
  assert.equal(o.distance(.5,-.5),0)
  assert.ok(o.distance(.1,-.5)>.2)
  assert.equal(o.rim.length,12)
  const near=nearness({w:2,h:2,data:Buffer.from([0,255,0,255]).toString('base64')})
  assert.equal(near(.75,.25),near(.75,.75))
})

test('the name of a pose says what it rests on',()=>{
  assert.equal(restKind('站姿','站立・双手扶腰'),'stand')
  assert.equal(restKind('跪立','单膝跪・手扶膝'),'half')
  assert.equal(restKind('趴卧','侧卧・托腮'),'lie')
  assert.equal(restKind('蹲姿','蹲姿・托腮'),'squat')
  assert.equal(restKind('扭身','扭身・坐姿上体扭转'),'sit')
})

test('socks are an opaque knit with their own top edge, and stockings end on the thigh',()=>{
  const build=text=>buildOutfit({pieces:garments(dress([text]).pieces)}).items[0]
  const socks=build('white knee-high socks'),stockings=build('black stockings'),tights=build('black tights')
  assert.equal(socks.regions.whole.fabric,'rib')
  assert.equal(socks.regions.whole.material.opacity,1)
  assert.deepEqual([socks.regions.band.fit.highTop,socks.regions.band.fit.height],[false,0])
  assert.deepEqual([stockings.regions.band.fit.highTop,stockings.regions.band.fit.height],[false,130])
  assert.ok(stockings.regions.whole.material.opacity<1)
  assert.equal(tights.regions.band.fit.highTop,true)
  assert.equal(dress(['white socks']).near,true)
})
