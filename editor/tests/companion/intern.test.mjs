// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {internService} from '../../services/intern.mjs'

async function fixture(t){
  const layers=[]
  internService.configureServer({middlewares:{use:(path,handler)=>layers.push({path,handler})}})
  const server=http.createServer((req,res)=>{
    const entry=layers.find(({path})=>req.url===path||req.url.startsWith(path+'/'))
    if(!entry)return res.writeHead(404).end()
    req.url=req.url.slice(entry.path.length)||'/'
    return entry.handler(req,res)
  })
  server.listen(0,'127.0.0.1')
  await new Promise(resolve=>server.once('listening',resolve))
  t.after(()=>{server.close();server.closeAllConnections()})
  const base='http://127.0.0.1:'+server.address().port
  const call=(path,method='GET',body)=>fetch(base+path,{method,headers:{'content-type':'application/json'},body:body===undefined?undefined:JSON.stringify(body)})
  return {call}
}

test('lists the intern fields by kind',async t=>{
  const {call}=await fixture(t)
  const res=await call('/api/intern')
  assert.equal(res.status,200)
  const {fields}=await res.json()
  assert.ok(fields.some(f=>f.kind==='freeform'&&f.label==='note'))
  assert.ok(fields.some(f=>f.kind==='category'&&f.label==='icpCurve'))
  assert.ok(fields.some(f=>f.kind==='numeric'&&f.label==='body:iterations'))
  assert.ok(fields.every(f=>typeof f.value!=='undefined'))
})

test('sets a numeric only inside its bounds',async t=>{
  const {call}=await fixture(t)
  const bad=await call('/api/intern/numeric/body:iterations','POST',{value:101})
  assert.equal(bad.status,400)
  const good=await call('/api/intern/numeric/body:iterations','POST',{value:42})
  assert.equal(good.status,200)
  assert.equal((await good.json()).value,42)
  assert.equal((await (await call('/api/intern/numeric/body:iterations')).json()).value,42)
})
test('loads a project detail into numeric fields',async t=>{
  const {call}=await fixture(t)
  const res=await call('/api/intern/project','POST',{detail:{length:-57,breasts:{left:{roundness:20}},survey:{neckLift:0.6}}})
  assert.equal(res.status,200)
  assert.deepEqual((await res.json()).loaded,['length','breasts:left:roundness','survey:neckLift'])
  assert.equal((await (await call('/api/intern/numeric/breasts:left:roundness')).json()).value,20)
  assert.equal((await (await call('/api/intern/numeric/length')).json()).value,-57)
})

test('refuses a fraction for an integer numeric and an unknown category',async t=>{
  const {call}=await fixture(t)
  assert.equal((await call('/api/intern/numeric/body:iterations','POST',{value:4.5})).status,400)
  assert.equal((await call('/api/intern/category/icpCurve','POST',{value:'9'})).status,400)
  assert.equal((await call('/api/intern/category/icpCurve','POST',{value:'2'})).status,200)
  assert.equal((await call('/api/intern/category/nope','POST',{value:'1'})).status,404)
})

test('freeform strings pass through as text',async t=>{
  const {call}=await fixture(t)
  const res=await call('/api/intern/freeform/note','POST',{value:'keep this fit'})
  assert.equal(res.status,200)
  assert.equal((await res.json()).value,'keep this fit')
  assert.equal((await call('/api/intern/freeform/note','POST',{value:7})).status,400)
})
