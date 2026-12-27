// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {fabricService} from '../../services/fabric.mjs'

async function fixture(t){
  const layers=[]
  fabricService.configureServer({middlewares:{use:(path,handler)=>layers.push({path,handler})}})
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

test('fabric starts empty and adds entities',async t=>{
  const {call}=await fixture(t)
  assert.deepEqual(await (await call('/api/fabric')).json(),{entities:[]})
  const res=await call('/api/fabric','POST',{action:'add',entity:{type:'line',p1:{x:0,y:0},p2:{x:4,y:0}}})
  assert.equal(res.status,200)
  assert.equal((await res.json()).entities.length,1)
})
test('fabric rejects bad actions and bad entities',async t=>{
  const {call}=await fixture(t)
  assert.equal((await call('/api/fabric','POST',{action:'add',entity:{type:'blob'}})).status,400)
  assert.equal((await call('/api/fabric','POST',{action:'warp'})).status,400)
  await call('/api/fabric','POST',{action:'add',entity:{type:'circle',center:{x:0,y:0},r:2}})
  assert.deepEqual(await (await call('/api/fabric','POST',{action:'clear'})).json(),{entities:[]})
})
