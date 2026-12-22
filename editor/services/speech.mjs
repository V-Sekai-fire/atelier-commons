// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {spawn} from 'node:child_process'
import {lipsyncCommand,separateCommand} from '../companion/native.mjs'
const local=/^(localhost|127\.0\.0\.1|\[::1\])(:\d{1,5})?$/i

// Each bake streams float32 PCM in and bytes out. `frame` is bytes per audio
// frame (mono 16 kHz = 4; stereo = 8) and `limit` caps the upload at ~10 minutes.
const bakes=[
  {route:'/api/voice/lipsync',name:'Voice',frame:4,limit:16000*4*600,
    command:()=>lipsyncCommand().catch(()=>{throw Error('The voice model is not installed. Download it in Settings → Integrations → Packages.')})},
  {route:'/api/voice/separate',name:'Vocal separation',frame:8,limit:44100*8*600,
    command:()=>separateCommand().catch(()=>{throw Error('Vocal separation is not installed. The Companion setup installs it on a computer with an NVIDIA GPU.')})}
]

function install(server){
  let running
  server.httpServer?.once('close',()=>running?.kill())
  for(const bake of bakes)server.middlewares.use(bake.route,async(req,res)=>{
    res.setHeader('Cache-Control','no-store')
    function error(code,message){
      if(res.destroyed||res.writableEnded)return
      res.writeHead(code,{'Content-Type':'text/plain'})
      res.end(message)
    }
    const {host,origin}=req.headers
    if(!local.test(host)||!['127.0.0.1','::1','::ffff:127.0.0.1'].includes(req.socket.remoteAddress)||
      origin&&origin!=='http://'+host&&origin!=='https://'+host)return error(403,'Local requests only.')
    if(req.method!=='POST'||req.headers['content-type']!=='application/octet-stream')return error(400,'Expected PCM audio.')
    let command
    try{command=await bake.command()}catch(e){return error(503,e.message)}
    const chunks=[]
    let size=0
    try{
      for await(const chunk of req){
        if((size+=chunk.length)>bake.limit)return error(413,'Choose a recording up to 10 minutes.')
        chunks.push(chunk)
      }
    }catch{return error(400,'Audio transfer interrupted.')}
    if(size<bake.frame*320||size%bake.frame)return error(400,'Choose a longer recording.')
    if(running)return error(409,'Another voice is baking. Try again when it finishes.')
    const {program,args,options}=command
    const child=running=spawn(program,args,{...options,timeout:300000})
    res.once('close',()=>{if(!res.writableEnded)child.kill()})
    const output=[]
    child.stdout.on('data',buf=>output.push(buf))
    child.stderr.on('data',buf=>(server.config?.logger??console).warn(buf.toString().slice(0,800)))
    child.on('error',()=>error(503,'Unable to start the local '+bake.name+' solver.'))
    child.stdin.on('error',()=>child.kill())
    child.on('close',code=>{
      running=null
      if(res.destroyed||res.writableEnded)return
      if(code!==0)return error(500,bake.name+' could not bake this recording. Check the local server log.')
      res.writeHead(200,{'Content-Type':'application/octet-stream'})
      res.end(Buffer.concat(output))
    })
    child.stdin.end(Buffer.concat(chunks))
  })
}
export const voiceService={name:'local-voice-bake',configureServer:install,configurePreviewServer:install}
