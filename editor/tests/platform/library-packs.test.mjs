// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {once} from 'node:events'
import {mkdir,rm,writeFile} from 'node:fs/promises'
import {checkSet} from '../../scripts/build-library.mjs'
import {webServer} from '../../deploy/web.mjs'
import {packRoute} from '../../services/library-local.mjs'
import {adultHeader,adultValue,adultPrefix,libraryPacks,packPath} from '../../services/library-packs.mjs'
import {readPack,sourceLeak} from '../../src/content/library-packs.js'
import {buildOutfit} from '../../src/content/library-check.js'
import {fetchPack,visiblePacks} from '../../src/content/pack-library.js'
import {sliderAngles} from '../../src/content/library-apply.js'
import {matrixOf,quaternionOf} from '../../scripts/gallery-import/pose-fit.mjs'
import {Euler,Quaternion} from 'three'

const name=en=>({en})
const pose=(id,more={})=>({id,state:'ready',name:name('Stand'),tags:['standing'],adult:false,base:'a',
  turns:{upperarm_l:[0,.6,0,.8]},fit:'hand',...more})
const outfit=(id,more={})=>({id,state:'ready',name:name('Knit and skirt'),tags:[],adult:false,
  style:{rendering:'atelier',family:'everyday',palette:['#aa8866']},
  pieces:[{preset:'knitCrew',edits:[{region:'whole',group:'material',property:'color',value:'#aa8866'}]}],...more})
const character=(id,more={})=>({id,state:'ready',name:name('Test'),tags:[],adult:false,
  style:{rendering:'atelier',family:'everyday',palette:[]},height:166,face:{faceWidth:5},outfit:'outfit-0001',pose:'pose-0001',...more})
const pack=(kind,entries,more={})=>({format:'atelier-'+kind+'-1',id:kind,version:1,adult:false,entries,...more})
const file=(name,data)=>({name,bytes:Buffer.from(JSON.stringify(data))})
const good=()=>[file('poses.json',pack('poses',[pose('pose-0001')])),
  file('outfits.json',pack('outfits',[outfit('outfit-0001')])),
  file('characters.json',pack('characters',[character('character-0001')]))]

test('a consistent set of packs passes and its outfits build with the entry colours',()=>{
  const set=checkSet(good())
  assert.deepEqual(set.map(p=>p.kind),['poses','outfits','characters'])
  const wardrobe=buildOutfit(set[1].pack.entries[0])
  assert.equal(wardrobe.items.at(-1).regions.whole.material.color,'#aa8866')
})

test('an 18+ entry cannot enter the open pack, whichever way it is misfiled',()=>{
  const gated=pose('pose-0002',{adult:true})
  assert.throws(()=>checkSet([file('poses.json',pack('poses',[pose('pose-0001'),gated]))]),/does not belong/)
  assert.throws(()=>checkSet([file('poses.json',pack('poses',[gated],{adult:true}))]),/disagree/)
  assert.throws(()=>checkSet([file('poses.adult.json',pack('poses',[pose('pose-0001')]))]),/disagree/)
  assert.equal(checkSet([file('poses.adult.json',pack('poses',[gated],{adult:true}))]).length,1)
  // An open character must not lead to a gated outfit.
  const [poses,,characters]=good()
  const outfits=file('outfits.adult.json',pack('outfits',[outfit('outfit-0001',{adult:true})],{adult:true}))
  assert.throws(()=>checkSet([poses,outfits,characters]),/behind the 18\+ gate/)
})

test('unknown joints, garments, fabrics and sliders are refused',()=>{
  const [poses,outfits]=good()
  assert.throws(()=>checkSet([file('p.json',pack('poses',[pose('pose-0001',{turns:{tail_01:[0,0,0,1]}})]))]),/unknown joint/)
  assert.throws(()=>checkSet([file('o.json',pack('outfits',[outfit('outfit-0001',{pieces:[{preset:'armour'}]})]))]),/unknown garment/)
  assert.throws(()=>checkSet([file('o.json',pack('outfits',[outfit('outfit-0001',{pieces:[{preset:'hoodie',fabric:'chainmail'}]})]))]),/unknown fabric/)
  assert.throws(()=>checkSet([poses,outfits,file('c.json',pack('characters',[character('character-0001',{face:{horns:5}})]))]),/unknown face slider/)
})

test('a blank entry carries no parameters and a ready entry must carry all of them',()=>{
  const blank={id:'pose-0009',state:'blank',name:name('Kneel'),tags:[],adult:false}
  assert.equal(readPack('poses',pack('poses',[blank],{labs:true})).entries[0].state,'blank')
  assert.throws(()=>readPack('poses',pack('poses',[{...blank,turns:{head:[0,0,0,1]}}],{labs:true})))
  assert.throws(()=>readPack('poses',pack('poses',[{...blank,state:'ready'}])))
})

test('finished and unfinished entries never share a pack',()=>{
  const blank={id:'pose-0009',state:'blank',name:name('Kneel'),tags:[],adult:false}
  assert.throws(()=>readPack('poses',pack('poses',[pose('pose-0001'),blank])),/not finished/)
  assert.throws(()=>readPack('poses',pack('poses',[pose('pose-0001'),blank],{labs:true})),/finished and does not belong/)
  assert.throws(()=>readPack('outfits',pack('outfits',[outfit('outfit-0001',{partial:true})])),/lacks pieces/)
  assert.throws(()=>checkSet([file('poses.json',pack('poses',[blank],{labs:true}))]),/Labs flag disagree/)
  assert.equal(checkSet([file('poses.labs.json',pack('poses',[blank],{labs:true}))]).length,1)
  assert.ok(visiblePacks('poses',true).every(p=>!p.labs))
})

test('pair poses name each other',()=>{
  const placement=[0,0,.4,180]
  const a=pose('pose-0001',{partner:'pose-0002',placement}),b=pose('pose-0002',{partner:'pose-0001',placement})
  assert.equal(checkSet([file('p.json',pack('poses',[a,b]))]).length,1)
  assert.throws(()=>checkSet([file('p.json',pack('poses',[a,pose('pose-0002')]))]),/name it back/)
  assert.throws(()=>readPack('poses',pack('poses',[pose('pose-0001',{partner:'pose-0002'})])),/placement/)
})

test('labels never name a source',()=>{
  for(const label of ['CharaDB sailor','ギア coat','SPR-0001','char_001','AI outfit'])
    assert.throws(()=>readPack('outfits',pack('outfits',[outfit('outfit-0001',{name:name(label)})])),/names a source/,label)
  assert.equal(sourceLeak(pack('outfits',[outfit('outfit-0001',{name:name('Plaid skirt, waist tie')})])),null)
})

test('committed pins are well formed and the gated ones have their own path',()=>{
  assert.equal(new Set(libraryPacks.map(p=>p.id)).size,libraryPacks.length)
  for(const p of libraryPacks){
    assert.match(p.sha256,/^[a-f0-9]{64}$/)
    assert.equal(packPath(p).startsWith(adultPrefix),p.adult)
  }
  assert.ok(visiblePacks('poses',false).every(p=>!p.adult))
})

test('the reader neither requests a gated pack nor accepts altered bytes',async()=>{
  const bytes=Buffer.from(JSON.stringify(pack('poses',[pose('pose-0001',{adult:true})],{adult:true})))
  const pin={id:'poses',kind:'poses',version:1,adult:true,bytes:bytes.length,sha256:createHash('sha256').update(bytes).digest('hex')}
  const calls=[]
  const get=async(url,options)=>{calls.push([url,options.headers]);return new Response(bytes)}
  await assert.rejects(fetchPack(pin,{adult:false,get}),/18\+/)
  assert.deepEqual(calls,[])
  assert.equal((await fetchPack(pin,{adult:true,get,base:'/'})).entries.length,1)
  assert.deepEqual(calls,[['/library/adult/'+pin.sha256,{[adultHeader]:adultValue}]])
  await assert.rejects(fetchPack({...pin,sha256:'0'.repeat(64)},{adult:true,get}),/verification/)
})

test('both servers refuse the gated path without the confirmation header',async t=>{
  const path='/'+adultPrefix+'0'.repeat(64)
  const server=webServer().listen(0,'127.0.0.1')
  t.after(()=>server.close())
  await once(server,'listening')
  const origin='http://127.0.0.1:'+server.address().port
  assert.equal((await fetch(origin+path)).status,403)
  const folder=new URL('../../output/web/library/adult/',import.meta.url),file=new URL('0'.repeat(64),folder)
  await mkdir(folder,{recursive:true})
  await writeFile(file,'gated')
  t.after(()=>rm(file,{force:true}))
  const open=await fetch(origin+path,{headers:{[adultHeader]:adultValue}})
  assert.equal(await open.text(),'gated')
  assert.match(open.headers.get('cache-control'),/no-store/)
  // Spellings that decode to the gated path must not slip past it.
  for(const other of ['/library/%61dult/','/library//adult/','/library/x/../adult/','/library/./adult/','/x%2F..%2Flibrary/adult/','/library%2F%2Fadult/'])
    assert.notEqual((await fetch(origin+other+'0'.repeat(64))).status,200,other)
  let status
  await packRoute({url:path,headers:{}},{writeHead(code){status=code;return this},end(){}},()=>{status='next'})
  assert.equal(status,403)
})

test('no picture or pack from the references is tracked',()=>{
  const tracked=execFileSync('git',['ls-files'],{encoding:'utf8'}).split('\n')
  assert.deepEqual(tracked.filter(f=>/(^|\/)(char_\d+|[A-Z]{3}-\d{4}|(full|upper|couple)\w*_P\d{3}\w*)\.(webp|png|jpe?g)$/.test(f)),[])
})

test('joint turns are unit quaternions and survive the slider values, gimbal lock included',()=>{
  for(const bad of [[0,0,0,.5],[0,0,0,0],[0,0,0,-1],[0,0,90]])
    assert.throws(()=>readPack('poses',pack('poses',[pose('pose-0001',{turns:{head:bad}})])),undefined,String(bad))
  const s=Math.SQRT1_2
  const samples=[[0,s,0,s],[.5,.5,.5,.5],[s,0,s,0],[0,-s,0,s],[1,0,0,0],[.1,.7,-.1,.7]]
  for(const sample of samples){
    const n=Math.hypot(...sample),turn=sample.map(v=>v/n)
    const [x,y,z]=sliderAngles({head:turn}).head.map(v=>v*Math.PI/180)
    const back=new Quaternion().setFromEuler(new Euler(x,y,z,'ZYX'))
    assert.ok(Math.abs(back.dot(new Quaternion(...turn)))>1-1e-9,String(sample))
    const again=new Quaternion(...quaternionOf(matrixOf(turn)))
    assert.ok(Math.abs(again.dot(new Quaternion(...turn)))>1-1e-12,String(sample))
  }
})
