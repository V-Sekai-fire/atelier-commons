// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {sharedLocalImage} from './local-image.mjs'

// Hair Studio's concept service keeps its designs and adds wig instructions.
// This endpoint deliberately keeps no image or job files.
const instructions=`Convert this unwrapped lip material atlas into one registered grayscale micro-height texture.
The top half goes from the upper rim down to contact. The bottom half goes from contact down to the lower rim.
Keep every feature in its exact position, with both bands edge to edge. Do not mirror, crop, rotate, pad or redraw the mouth.
Output only scalar relief in grayscale. Use 128 gray for level tissue, darker for grooves, lighter for raised ridges.
Retain the location, direction and branching of real folds. Fill uncertain patches with subtle irregular fine detail.
Remove pigment, reflections, lighting, shading and large volume. Keep the center boundary neutral with no line or gap.
No face, teeth, text, frame, regular stripes or color normal maps.`
const missing='The local image model is not installed. Update Anime Atelier Companion on a computer with an NVIDIA GPU.'
const badChart='Expected a normalized lip chart from the editor.'
const signature=Buffer.from('89504e470d0a1a0a0000000d49484452','hex')
function checkedChart(chart){
  const prefix='data:image/png;base64,'
  if(typeof chart!=='string'||chart.length>900000||!chart.startsWith(prefix))throw Error(badChart)
  const data=chart.slice(prefix.length),bytes=Buffer.from(data,'base64')
  // The client re-encodes a 512×256 atlas at 16:9, the shape the model draws.
  if(data!==bytes.toString('base64')||bytes.length<57||!bytes.subarray(0,16).equals(signature)||
    bytes.readUInt32BE(16)!==512||bytes.readUInt32BE(20)!==288||
    !bytes.subarray(-12).equals(Buffer.from('0000000049454e44ae426082','hex')))throw Error(badChart)
  return chart
}
// `local` is the image model on this computer. The chart is not sent anywhere else.
export function createLipService(local){
  // A replay must not start the same generation again. Keep only IDs.
  const seen=new Map()
  async function height({requestId,chart},disconnect){
    if(!local.ready())throw Error(missing)
    const image=checkedChart(chart)
    if(typeof requestId!=='string'||!/^[\da-f]{8}(-[\da-f]{4}){3}-[\da-f]{12}$/i.test(requestId))throw Error('Invalid operation ID.')
    disconnect?.throwIfAborted()
    const now=Date.now()
    for(const [id,ts] of seen)if(now-ts>3600000)seen.delete(id)
    if(seen.has(requestId))throw Error('This request was already submitted. Check the previous result.')
    seen.set(requestId,now)
    let result
    try{
      result=await local.generate({prompt:instructions,images:[image],width:1024,height:576,seed:Math.floor(Math.random()*2**31)},disconnect)
    }catch(error){
      if(disconnect?.aborted)throw Error('Cancelled.')
      throw error
    }
    if(typeof result?.image!=='string'||!result.image.startsWith('data:image/png;base64,'))throw Error('The local image model returned no usable height image.')
    return {image:result.image}
  }
  return {get status(){
    return local.ready()?{available:true}:{available:false,message:missing}
  },height}
}

export function lipMiddleware(service){
  return async(req,res)=>{
    res.setHeader('Cache-Control','no-store')
    res.setHeader('Content-Type','application/json')
    const abort=new AbortController()
    res.once('close',()=>{if(!res.writableEnded)abort.abort()})
    try{
      const {host,origin}=req.headers
      if(!/^(127\.0\.0\.1|localhost)(:\d+)?$/.test(host)||!['127.0.0.1','::1','::ffff:127.0.0.1'].includes(req.socket.remoteAddress)||
        req.headers['x-forma']!=='lips'||origin&&origin!=='http://'+host&&origin!=='https://'+host)throw Error('Local editor access only.')
      if(req.method==='GET'&&req.url==='/status')return res.end(JSON.stringify(service.status))
      if(req.method!=='POST'||req.url!=='/height'||!/^application\/json(?:;|$)/i.test(req.headers['content-type']))throw Error('Unknown lip request.')
      const chunks=[]
      let size=0
      for await(const c of req){
        size+=c.length
        if(size>901000)throw Error(badChart)
        chunks.push(c)
      }
      let input
      try{input=JSON.parse(Buffer.concat(chunks))}catch{throw Error(badChart)}
      const data=await service.height(input??{},abort.signal)
      res.end(JSON.stringify(data))
    }catch(err){
      if(res.destroyed)return
      res.statusCode=400
      res.end(JSON.stringify({error:err.message}))
    }
  }
}
function setup(server){
  const local=sharedLocalImage({log:server.config?.logger??console})
  server.httpServer?.once('close',local.close)
  server.middlewares.use('/api/forma-lips',lipMiddleware(createLipService(local)))
}
export const lipService={name:'forma-lips',configureServer:setup,configurePreviewServer:setup}
