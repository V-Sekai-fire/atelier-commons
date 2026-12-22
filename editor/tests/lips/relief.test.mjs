// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {randomUUID} from 'node:crypto'
import {crc32,deflateSync} from 'node:zlib'
import {createServer} from 'node:http'
import {createLipService,lipMiddleware} from '../../services/lips.mjs'

function png(h=288){
  function chunk(kind,content){
    const bytes=Buffer.concat([Buffer.from(kind),content]),out=Buffer.alloc(8+bytes.length)
    out.writeUInt32BE(content.length)
    bytes.copy(out,4)
    out.writeUInt32BE(crc32(bytes),4+bytes.length)
    return out
  }
  const header=Buffer.alloc(13)
  header.writeUInt32BE(512);header.writeUInt32BE(h,4);header[8]=8;header[9]=6
  return Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),chunk('IHDR',header),
    chunk('IDAT',deflateSync(Buffer.alloc(h*(1+512*4)))),chunk('IEND',Buffer.alloc(0))]).toString('base64')
}
const chart='data:image/png;base64,'+png(),relief='data:image/png;base64,'+png(64)
const input=()=>({requestId:randomUUID(),chart})
const missing='The local image model is not installed. Update Anime Atelier Companion on a computer with an NVIDIA GPU.'
// The local image model, stood in for by a recorder. No model runs in these tests.
function recorder(reply=async()=>({image:relief})){
  const made=[]
  const local={installed:true,ready:()=>local.installed,generate:(request,signal)=>{made.push({request,signal});return reply(request,signal)}}
  return {local,made}
}

test('lip relief accepts only the editor transport chart and sends one fixed instruction per id',async()=>{
  const {local,made}=recorder()
  const service=createLipService(local)
  assert.deepEqual(service.status,{available:true})
  const item=input()
  for(const bad of ['https://example.org',chart+'x','data:image/png;base64,'+png(256),'data:image/jpeg;base64,'+png()]){
    await assert.rejects(service.height({...item,chart:bad}),/normalized/)
  }
  await assert.rejects(service.height({...item,requestId:'not-an-id'}),/Invalid operation ID/)
  assert.equal(made.length,0)
  assert.deepEqual(await service.height({...item,reference:'other image',prompt:'client text'}),{image:relief})
  await assert.rejects(service.height(item),/already submitted/)
  assert.equal(made.length,1)
  const [{request}]=made
  assert.deepEqual(request.images,[chart])
  assert.match(request.prompt,/grayscale micro-height texture/)
  assert.ok(!JSON.stringify(request).includes('client text')&&!JSON.stringify(request).includes('other image'))
  assert.deepEqual([request.width,request.height],[1024,576])
  assert.ok(Number.isInteger(request.seed)&&request.seed>=0)
  // A new id is a new generation, with the same instruction.
  await service.height(input())
  assert.equal(made.length,2)
  assert.equal(made[1].request.prompt,request.prompt)
})

test('a missing model, a cancelled request, a failed generation and unusable output are each reported',async()=>{
  const off=recorder(()=>assert.fail('Unexpected generation'))
  off.local.installed=false
  const absent=createLipService(off.local)
  assert.deepEqual(absent.status,{available:false,message:missing})
  await assert.rejects(absent.height(input()),{message:missing})
  assert.equal(off.made.length,0)

  const cancelled=new AbortController()
  cancelled.abort()
  const early=recorder(()=>assert.fail('Unexpected generation'))
  await assert.rejects(createLipService(early.local).height(input(),cancelled.signal),{name:'AbortError'})
  assert.equal(early.made.length,0)

  const cancel=new AbortController()
  const late=recorder((request,signal)=>new Promise((resolve,reject)=>
    signal.addEventListener('abort',()=>reject(Error('The local image model stopped.')),{once:true})))
  const waiting=createLipService(late.local).height(input(),cancel.signal)
  await new Promise(resolve=>setImmediate(resolve))
  assert.equal(late.made.length,1)
  assert.equal(late.made[0].signal,cancel.signal)
  cancel.abort()
  await assert.rejects(waiting,{message:'Cancelled.'})

  const failed=recorder(async()=>{throw Error('The local image model could not make this image.')})
  await assert.rejects(createLipService(failed.local).height(input()),{message:'The local image model could not make this image.'})
  for(const image of [undefined,'','data:text/html;base64,AAAA','https://example.org/relief.png']){
    const odd=recorder(async()=>({image}))
    await assert.rejects(createLipService(odd.local).height(input()),/no usable height image/)
    assert.equal(odd.made.length,1)
  }
})

test('lip routes require the local editor and report a missing model',async t=>{
  const {local,made}=recorder()
  const server=createServer(lipMiddleware(createLipService(local)))
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve))
  t.after(()=>server.close())
  const origin='http://127.0.0.1:'+server.address().port
  const headers={'X-Forma':'lips','Content-Type':'application/json',origin}
  const post=(extra,body=JSON.stringify(input()))=>fetch(origin+'/height',{method:'POST',headers:{...headers,...extra},body})
  const access=await fetch(origin+'/status',{headers})
  assert.equal(access.headers.get('cache-control'),'no-store')
  assert.deepEqual(await access.json(),{available:true})
  assert.equal((await fetch(origin+'/status')).status,400)
  assert.equal((await post({origin:'https://example.org'})).status,400)
  assert.equal((await post({'X-Forma':'hair'})).status,400)
  assert.equal((await post({'Content-Type':'text/plain'})).status,400)
  const garbled=await post({},'{')
  assert.equal(garbled.status,400)
  assert.match((await garbled.json()).error,/normalized/)
  assert.equal(made.length,0)
  const out=await post({})
  assert.equal(out.status,200)
  assert.deepEqual(await out.json(),{image:relief})
  assert.equal(made.length,1)
  local.installed=false
  assert.deepEqual(await (await fetch(origin+'/status',{headers})).json(),{available:false,message:missing})
  const refused=await post({})
  assert.equal(refused.status,400)
  assert.deepEqual(await refused.json(),{error:missing})
  assert.equal(made.length,1)
})

if(process.env.LIP_BROWSER==='1')test('browser stretches and restores a full normalized atlas, suppresses canceled and invalid submissions',async()=>{
  const {chromium}=await import('playwright-core')
  const {fileURLToPath}=await import('node:url')
  const browser=await chromium.launch({channel:'chrome'})
  try{
    const page=await browser.newPage()
    // Echo the transport chart: the browser must restore it to the atlas it sent.
    const service=createLipService({ready:()=>true,generate:async request=>({image:request.images[0]})})
    let calls=0
    await page.route('**/*',async route=>{
      const request=route.request(),path=new URL(request.url()).pathname
      if(path==='/')return route.fulfill({contentType:'text/html',body:'<title>Lips</title>'})
      if(path==='/relief.js')return route.fulfill({contentType:'text/javascript',path:fileURLToPath(new URL('../../src/lips/relief.js',import.meta.url))})
      if(['/platform/host.js','/platform/companion.js'].includes(path))
        return route.fulfill({contentType:'text/javascript',path:fileURLToPath(new URL('../../src'+path,import.meta.url))})
      if(path==='/api/forma-lips/status')return route.fulfill({json:service.status})
      if(path==='/api/forma-lips/height'){
        calls++
        assert.equal(request.headers()['x-forma'],'lips')
        return route.fulfill({json:await service.height(request.postDataJSON())})
      }
      return route.abort()
    })
    await page.goto('http://127.0.0.1/')
    const out=await page.evaluate(async()=>{
      const {lipServiceStatus,generateLipHeight}=await import('/relief.js')
      const canvas=document.createElement('canvas')
      canvas.width=512;canvas.height=256
      const g=canvas.getContext('2d')
      g.fillStyle='#555';g.fillRect(0,0,512,128);g.fillStyle='#aaa';g.fillRect(0,128,512,128)
      const src=canvas.toDataURL(),img=new Image()
      img.src=await generateLipHeight(src)
      await img.decode();g.drawImage(img,0,0)
      const colors=[6,248].map(y=>g.getImageData(256,y,1,1).data[0])
      const aborted=await generateLipHeight(src,AbortSignal.abort()).catch(e=>e.name)
      canvas.width=100
      const invalid=await generateLipHeight(canvas.toDataURL()).catch(e=>e.message)
      return {colors,aborted,invalid,status:await lipServiceStatus(),size:[img.naturalWidth,img.naturalHeight]}
    })
    assert.deepEqual(out,{colors:[85,170],aborted:'AbortError',invalid:'Unexpected lip atlas dimensions.',status:{available:true},size:[512,256]})
    assert.equal(calls,1)
  }finally{await browser.close()}
})
