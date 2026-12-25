// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {Readable} from 'node:stream'
import {spawn} from 'node:child_process'
import {lipsyncCommand,sceneCommand,separateCommand} from '../companion/native.mjs'
import {defaultPerformance,isPerformance} from './performances.mjs'
const local=/^(localhost|127\.0\.0\.1|\[::1\])(:\d{1,5})?$/i

// Each bake streams bytes in and bytes out. A voice bake takes float32 PCM:
// `frame` is bytes per audio frame (mono 16 kHz = 4; stereo = 8) and `limit`
// caps the upload at ~10 minutes. A scene takes the editor's list of Godot calls.
const bakes=[
  {route:'/api/voice/lipsync',name:'Voice',frame:4,limit:16000*4*600,
    // The editor names the performance in X-Atelier.
    option:req=>req.headers['x-atelier']??defaultPerformance,valid:isPerformance,
    command:performance=>lipsyncCommand('--pcm',performance).catch(()=>{throw Error('The voice model is not installed. Download it in Settings → Integrations → Packages.')})},
  {route:'/api/voice/separate',name:'Vocal separation',frame:8,limit:44100*8*600,
    command:()=>separateCommand().catch(()=>{throw Error('Vocal separation is not installed. The Companion setup installs it on a computer with an NVIDIA GPU.')})},
  {route:'/api/godot/scene',name:'Godot scene',frame:4,limit:Infinity,
    failed:'The Godot scene could not be built. Check the Companion log.',
    reason:line=>'The Godot scene could not be built: '+line,
    command:()=>sceneCommand().catch(()=>{throw Error('Godot scene export is not installed. The Companion setup installs it on a Windows or Linux computer with a Vulkan GPU.')})}
]

// A program that fails names the cause in the last line it writes.
export const lastLine=text=>text.split(/\r?\n/).map(line=>line.trim()).filter(Boolean).at(-1)?.slice(0,300)??''

// Ten minutes of audio on a computer without an NVIDIA GPU.
const bakeTimeout=1200000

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
    if(req.method!=='POST'||req.headers['content-type']!=='application/octet-stream')return error(400,'Expected binary data.')
    const option=bake.option?.(req)
    if(bake.option&&!bake.valid(option))return error(400,'Unknown performance.')
    let command
    try{command=await bake.command(option)}catch(e){return error(503,e.message)}
    const chunks=[]
    let size=0
    try{
      for await(const chunk of req){
        if((size+=chunk.length)>bake.limit)return error(413,bake.large??'Choose a recording up to 10 minutes.')
        chunks.push(chunk)
      }
    }catch{return error(400,'Transfer interrupted.')}
    if(size<bake.frame*320||size%bake.frame)return error(400,bake.failed??'Choose a longer recording.')
    if(running)return error(409,'Another bake is running. Try again when it finishes.')
    const {program,args,options}=command
    const child=running=spawn(program,args,{...options,timeout:bakeTimeout})
    res.once('close',()=>{if(!res.writableEnded)child.kill()})
    const output=[]
    child.stdout.on('data',buf=>output.push(buf))
    let said=''
    child.stderr.on('data',buf=>{
      said=(said+buf).slice(-4000)
      ;(server.config?.logger??console).warn(buf.toString().slice(0,800))
    })
    child.on('error',()=>error(503,'Unable to start the local '+bake.name+' solver.'))
    child.stdin.on('error',()=>child.kill())
    child.on('close',code=>{
      running=null
      if(res.destroyed||res.writableEnded)return
      const why=bake.reason&&lastLine(said)
      if(code!==0)return error(500,why?bake.reason(why):bake.failed??bake.name+' could not bake this recording. Check the local server log.')
      res.writeHead(200,{'Content-Type':'application/octet-stream'})
      Readable.from(output).pipe(res)
    })
    // A scene can pass 2 GB: too much for one buffer, or for one write.
    Readable.from(chunks).pipe(child.stdin)
  })
}
export const voiceService={name:'local-voice-bake',configureServer:install,configurePreviewServer:install}
