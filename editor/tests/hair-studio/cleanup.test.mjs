// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import {join} from 'node:path'
import assert from 'node:assert/strict'
import * as T from 'three'
import {mkdtemp,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {sampleBust,isolateHair} from '../../src/hair-studio/key.js'
import {createService} from '../../services/hair-studio.mjs'

test('separated locks survive keying across transformed meshes and green hair works on magenta',()=>{
  const group=new T.Group()
  for(const [x,color] of [[0,0xff00ff],[2,0x14dd20],[-2,0x14dd20]]){
    const mesh=new T.Mesh(new T.BoxGeometry(),new T.MeshBasicMaterial({color}))
    mesh.position.x=x;group.add(mesh)
  }
  const samples=sampleBust(group),result=isolateHair(samples,'magenta')
  assert.equal(result.ratio,1/3)
  assert.ok(result.positions.every((x,i)=>i%3!==0||Math.abs(x)>1))
  assert.ok(result.indices.every(i=>i<result.positions.length/3))
  assert.equal(result.error,'')
})

test('mixed vertex color triangle is clipped, empty and missing key fail closed',()=>{
  const geo=new T.BufferGeometry()
  geo.setAttribute('position',new T.Float32BufferAttribute([0,0,0,1,0,0,0,1,0],3))
  geo.setAttribute('color',new T.Float32BufferAttribute([0,1,0,1,1,1,1,1,1],3))
  const object=new T.Mesh(geo,new T.MeshBasicMaterial({vertexColors:true}))
  const result=isolateHair(sampleBust(object),'lime')
  assert.ok(result.ratio>0&&result.ratio<1&&!result.error)
  object.material.vertexColors=false
  assert.match(isolateHair(sampleBust(object),'lime').error,/No clear/)
  object.material.color.set(0x00ff00)
  assert.match(isolateHair(sampleBust(object),'lime').error,/No usable/)
})

test('a matched camera is drawn from the approved front and the blank bust for that camera',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'hair-camera-'))
  const image='data:image/jpeg;base64,YQ=='
  const made=[]
  const local={ready:()=>true,generate:async request=>{made.push(request);return {image:'data:image/png;base64,Yg=='}}}
  try{
    const service=createService(dir,local)
    const request=view=>({key:'lime',prompt:'waves',reference:image,view,variant:0,requestId:crypto.randomUUID()})
    const back=await service.submit('concept',request('back'))
    assert.equal(back.image,'data:image/png;base64,Yg==')
    assert.equal(made[0].images.length,2)
    assert.equal(made[0].images[0],image)
    assert.match(made[0].images[1],/^data:image\/png;base64,iVBOR/)
    assert.match(made[0].prompt,/Straight rear/)
    assert.match(made[0].prompt,/Image 1 is the approved front/)
    await service.submit('concept',request('wearerLeft'))
    assert.match(made[1].prompt,/LEFT ear/)
    assert.notEqual(made[1].images[1],made[0].images[1])
    // A camera other than the front has nothing to match without an approved front.
    await assert.rejects(service.submit('concept',{...request('back'),reference:undefined}),/Choose a front first/)
    await assert.rejects(service.submit('concept',request('above')),/distinct views/)
    assert.equal(made.length,2)
  }finally{await rm(dir,{recursive:true,force:true})}
})
