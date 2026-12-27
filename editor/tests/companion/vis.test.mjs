// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import http from 'node:http'
import {visService} from '../../services/vis.mjs'

async function fixture(t){
  const layers=[]
  visService.configureServer({middlewares:{use:(path,handler)=>layers.push({path,handler})}})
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
  return (path,method='GET',headers={},body)=>fetch(base+path,{method,headers,body})
}
const png=Buffer.from([137,80,78,71,13,10,26,10,1,2,3])

test('a picked image is stored and returned byte for byte',async t=>{
  const call=await fixture(t)
  assert.equal((await call('/api/vis/picked-image')).status,404)
  const posted=await call('/api/vis/picked-image','POST',{'content-type':'image/png','x-vis-name':'photo.png'},png)
  assert.equal(posted.status,200)
  const got=await call('/api/vis/picked-image')
  assert.equal(got.status,200)
  assert.equal(got.headers.get('content-type'),'image/png')
  assert.deepEqual(Buffer.from(await got.arrayBuffer()),png)
})
test('only PNG, JPEG and WebP are picked',async t=>{
  const call=await fixture(t)
  assert.equal((await call('/api/vis/picked-image','POST',{'content-type':'image/gif'},png)).status,400)
  assert.equal((await call('/api/vis/picked-image','POST',{'content-type':'image/jpeg'},png)).status,200)
})
test('status reports the pick without the bytes',async t=>{
  const call=await fixture(t)
  assert.deepEqual(await (await call('/api/vis')).json(),{picked:false,name:null,bytes:0})
  await call('/api/vis/picked-image','POST',{'content-type':'image/png','x-vis-name':'a.png'},png)
  assert.deepEqual(await (await call('/api/vis/status')).json(),{picked:true,name:'a.png',bytes:png.length})
})
