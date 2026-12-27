// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {spawn} from 'node:child_process'
import http from 'node:http'

async function stub(t){
  const fields=[{kind:'freeform',label:'note',value:''},
    {kind:'category',label:'icpCurve',value:'0',options:[['0','Fixed'],['1','Linear']]},
    {kind:'numeric',label:'body:iterations',value:13,min:0,max:100,integer:true}]
  const server=http.createServer((req,res)=>{
    res.setHeader('content-type','application/json')
    if(req.method==='POST'&&req.url==='/v1/native-pair'){
      req.resume()
      res.end(JSON.stringify({token:'t'.repeat(43),protocol:1,service:'atelier-companion'}))
    }else if(req.method==='GET'&&req.url==='/api/intern'){
      res.end(JSON.stringify({fields}))
    }else if(req.method==='POST'&&req.url.startsWith('/api/intern/')){
      let body='';req.on('data',c=>body+=c)
      req.on('end',()=>{
        const parsed=JSON.parse(body)
        res.end(JSON.stringify({kind:req.url.split('/')[3],label:decodeURIComponent(req.url.split('/')[4]),value:parsed.value}))
      })
    }else res.writeHead(404).end('{}')
  })
  server.listen(0,'127.0.0.1')
  await new Promise(resolve=>server.once('listening',resolve))
  t.after(()=>{server.close();server.closeAllConnections()})
  return 'http://127.0.0.1:'+server.address().port
}
async function runTui(base,args){
  const child=spawn(process.execPath,[new URL('../../tui/tui.mjs',import.meta.url).pathname,'--base',base,...args],{stdio:['ignore','pipe','pipe']})
  let stdout='',stderr=''
  child.stdout.on('data',d=>stdout+=d)
  child.stderr.on('data',d=>stderr+=d)
  const code=await new Promise(resolve=>child.on('exit',resolve))
  return {status:code,stdout,stderr}
}
const tui=(base,args)=>runTui(base,args)

test('the TUI lists the intern fields from REST',async t=>{
  const base=await stub(t)
  const run=await tui(base,['--list'])
  assert.equal(run.status,0,run.stderr)
  assert.match(run.stdout,/freeform\tnote/)
  assert.match(run.stdout,/category\ticpCurve/)
  assert.match(run.stdout,/numeric\tbody:iterations\t= 13/)
})
test('the TUI sets a numeric over REST',async t=>{
  const base=await stub(t)
  const run=await tui(base,['--set=numeric:body:iterations=42'])
  assert.equal(run.status,0,run.stderr)
  assert.match(run.stdout,/numeric body:iterations = 42/)
})
