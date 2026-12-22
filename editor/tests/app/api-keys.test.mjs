// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import {mkdtemp,readFile,readdir,rm,stat,writeFile} from 'node:fs/promises'
import {createServer} from 'node:http'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {test} from 'node:test'
import {keyStore,keysMiddleware} from '../../services/api-keys.mjs'

async function fixture(t){
  const root=await mkdtemp(join(tmpdir(),'atelier-keys-'))
  t.after(()=>rm(root,{recursive:true,force:true}))
  const dir=join(root,'settings')
  return {root,dir,store:keyStore(dir),file:join(dir,'api-keys.json')}
}

test('API settings keep unchanged keys, survive restart and refuse to overwrite damaged files',async t=>{
  const {dir,file,store}=await fixture(t)
  assert.deepEqual(store.status(),{gemini:false,tripo:false})
  store.save({gemini:'test-gemini',tripo:'test-tripo'})
  const reopened=keyStore(dir)
  assert.deepEqual(reopened.read(),{gemini:'test-gemini',tripo:'test-tripo'})
  reopened.save({gemini:'new-test'})
  assert.deepEqual(store.read(),{gemini:'new-test',tripo:'test-tripo'})
  store.save({tripo:null})
  assert.deepEqual(reopened.read(),{gemini:'new-test'})
  assert.deepEqual(await readdir(dir),['api-keys.json'])
  if(process.platform!=='win32'){
    assert.equal((await stat(dir)).mode&0o777,0o700)
    assert.equal((await stat(file)).mode&0o777,0o600)
  }
  await writeFile(file,'{incomplete')
  assert.throws(()=>store.save({tripo:'test'}),/Could not read/)
  assert.equal(await readFile(file,'utf8'),'{incomplete')
})

test('settings route requires local same-origin writes and returns only booleans',async t=>{
  const {store}=await fixture(t)
  const server=createServer(keysMiddleware(store))
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  const url='http://127.0.0.1:'+server.address().port
  const headers={'X-Atelier':'settings','Content-Type':'application/json',Origin:url}
  const post=(changes,overrides={})=>fetch(url,{method:'POST',headers:{...headers,...overrides},body:JSON.stringify(changes)})
  const valid={gemini:'gemini-fixture',tripo:'tripo-fixture'}
  assert.equal((await fetch(url)).status,403)
  for(const Origin of ['https://example.com','null','',url+'1']){
    assert.equal((await post(valid,{Origin})).status,403)
  }
  for(const bad of [{},null,[],{other:'test'},{gemini:'two words'},{tripo:42},{gemini:''}]){
    assert.equal((await post(bad)).status,400)
  }
  assert.equal((await post({gemini:'X'.repeat(5000)})).status,413)
  assert.deepEqual(store.read(),{})
  const status={gemini:true,tripo:true}
  assert.deepEqual(await (await post(valid)).json(),status)
  const read=await fetch(url,{headers:{'X-Atelier':'settings'}})
  assert.equal(read.headers.get('cache-control'),'no-store')
  assert.deepEqual(await read.json(),status)
  assert.deepEqual(await (await post({gemini:null})).json(),{gemini:false,tripo:true})
})
