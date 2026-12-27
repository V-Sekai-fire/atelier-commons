// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {packageRoutes} from '../services/package-catalog.mjs'
import {createServer} from 'node:http'
import {connectPage,pairing,readyPage} from './pairing.mjs'

// Exact paths only. Never expose a new local middleware or file API by accident.
const routes=new Map([
  ...packageRoutes,
  ['/v1/status',['GET']],
  ['/v1/disconnect',['POST']],
  ['/v1/session',['POST']],
  ['/v1/godot-pair',['POST']],
  ['/v1/native-pair',['POST']],
  ['/api/clothing/bake',['POST']],
  ['/api/clothing/nedo/garment',['POST']],
  ['/api/clothing/nedo/metal',['POST']],
  ['/api/voice/lipsync',['POST']],
  ['/api/voice/separate',['POST']],
  ['/api/godot/scene',['POST']],
  ['/api/forma-hair/status',['GET']],
  ['/api/forma-hair/concept',['POST']],
  ['/api/forma-hair/safe-setup',['POST']],
  ['/api/forma-hair/safe-start',['POST']],
  ['/api/forma-hair/safe-poll',['POST']],
  ['/api/forma-lips/status',['GET']],
  ['/api/forma-lips/height',['POST']]
])
const forwarded=['accept','content-type','cache-control','x-forma','x-atelier']
const allowedHeaders=[...forwarded,'authorization','pragma']
const identity={protocol:1,service:'atelier-companion'}
const godotOrigin='https://atelier-godot.local'
const selectedStatus=/^\/v1\/status\?feature=(cloth|garment|lipsync|scene|hair|lips|mcp|connection|packages)$/

export function editorOrigin(value){
  const url=new URL(value)
  const local=['127.0.0.1','localhost','[::1]'].includes(url.hostname)
  if(url.origin!==value||(!local&&!/^[a-z0-9.-]+$/.test(url.hostname))||
     !(url.protocol==='https:'||local&&url.protocol==='http:'))
    throw Error('Expected an exact HTTPS or local editor origin.')
  return value
}

function json(res,code,value){
  res.setHeader('Content-Type','application/json')
  res.statusCode=code
  res.end(JSON.stringify(value))
}
async function readBody(req){
  const chunks=[];let size=0
  for await(const chunk of req){
    size+=chunk.length
    if(size>64*1024)throw Error('Body too large.')
    chunks.push(chunk)
  }
  return Buffer.concat(chunks).toString('utf8')
}

function preflight(req,res,methods){
  const method=req.headers['access-control-request-method']
  const requested=req.headers['access-control-request-headers']
  if(!methods.includes(method)||requested?.split(',').some(name=>!allowedHeaders.includes(name.trim().toLowerCase())))
    return res.writeHead(403).end()
  res.setHeader('Access-Control-Allow-Methods',method)
  res.setHeader('Access-Control-Allow-Headers',allowedHeaders.join(', '))
  if(req.headers['access-control-request-private-network']==='true')
    res.setHeader('Access-Control-Allow-Private-Network','true')
  res.setHeader('Access-Control-Max-Age','300')
  res.writeHead(204).end()
}

function dispatch(services,req,res,host){
  // Reuse local middleware on the original streams so NDJSON, uploads and
  // cancellation keep working. Drop cookies, tokens and forwarding headers.
  const headers={host,origin:'http://'+host}
  for(const name of forwarded)if(req.headers[name]!==undefined)headers[name]=req.headers[name]
  req.rawHeaders=Object.entries(headers).flat()
  req.headers=headers
  req.headersDistinct=Object.fromEntries(Object.entries(headers).map(([key,value])=>[key,[value]]))
  return services(req,res)
}

export function createCompanion({origins,capabilities,services,port=5868,grantFile}){
  const allowed=new Set(origins.map(editorOrigin))
  const grants=pairing(grantFile)
  const description=grants.supportsRemember?{...identity,supportsRemember:true}:identity
  const usage=new Map()
  let active=0
  async function handle(req,res){
    res.setHeader('Cache-Control','no-store')
    res.setHeader('Referrer-Policy','no-referrer')
    res.setHeader('X-Content-Type-Options','nosniff')
    res.setHeader('X-Frame-Options','DENY')
    res.setHeader('Content-Security-Policy',"default-src 'none'; frame-ancestors 'none'; base-uri 'none'")
    const {method,url,headers,socket}=req
    const host='127.0.0.1:'+(port||socket.localPort)
    const origin=headers.origin
    const denied=()=>json(res,403,{error:'Access denied.'})
    if(socket.remoteAddress!=='127.0.0.1'||socket.localAddress!=='127.0.0.1'||headers.host!==host)return denied()
    // Node normally ignores additional Host/Authorization fields.
    if(['host','authorization','origin'].some(name=>req.headersDistinct[name]?.length>1))return denied()

    if(method==='GET'&&url==='/')return readyPage(res)
    if(method==='GET'&&url.startsWith('/connect?')){
      if(headers['sec-fetch-dest']&&headers['sec-fetch-dest']!=='document')return denied()
      return connectPage(res,new URLSearchParams(url.slice('/connect?'.length)),allowed,grants)
    }
    // Only the companion's own approval page can redeem a one-time challenge.
    // This route never receives CORS headers or accepts a requested origin.
    if(method==='POST'&&url==='/v1/approve'){
      if(origin!=='http://'+host||headers['sec-fetch-site']&&headers['sec-fetch-site']!=='same-origin')return denied()
      const token=grants.approve(headers['x-atelier-approval'])
      return token?json(res,200,{token}):denied()
    }
    // The Godot client pairs here, with no browser page: the grant is
    // remembered, as for a browser that asked to reconnect. Loopback only,
    // and only the Godot origin, as the host check above already enforces.
    if(method==='POST'&&url==='/v1/godot-pair'){
      if(origin!==godotOrigin)return denied()
      const challenge=grants.begin(origin,true)
      const token=challenge?grants.approve(challenge):null
      return token?json(res,200,{...identity,token}):json(res,429,{error:'Too many Godot pairings. Try again shortly.'})
    }
    // Native clients (the TUI) pair here: they name their origin in the
    // body, and the grant is remembered, as for a browser that asked to
    // reconnect. Loopback only, and only an origin this companion was
    // started with, as the host check above already enforces.
    if(method==='POST'&&url==='/v1/native-pair'){
      let body
      try{body=JSON.parse(await readBody(req))}catch{return json(res,400,{error:'Expected a JSON body.'})}
      if(!body||typeof body.origin!=='string'||!allowed.has(body.origin))return denied()
      const challenge=grants.begin(body.origin,true)
      const token=challenge?grants.approve(challenge):null
      return token?json(res,200,{...identity,token}):json(res,429,{error:'Too many pairings. Try again shortly.'})
    }
    const feature=selectedStatus.exec(url)?.[1]
    const status=!!feature||url==='/v1/status'
    const internRoute=/^\/api\/intern(?:\/(freeform|category|numeric)\/[^/]+|\/project)?$/.test(url)
    const visRoute=/^\/api\/vis(?:\/(picked-image|picked\/[^/]+|status))?$/.test(url)
    const fabricRoute=/^\/api\/fabric$/.test(url)
    const methods=internRoute||visRoute||fabricRoute?['GET','POST']:(status?'/v1/status':url)&&routes.get(status?'/v1/status':url)
    if(!methods)return json(res,404,{error:'Unknown companion route.'})
    if(!allowed.has(origin))return denied()
    res.setHeader('Vary','Origin, Access-Control-Request-Method, Access-Control-Request-Headers, Access-Control-Request-Private-Network')
    res.setHeader('Access-Control-Allow-Origin',origin)
    if(method==='OPTIONS')return preflight(req,res,methods)
    if(!methods.includes(method))return json(res,405,{error:'Unsupported method.'})
    const token=grants.authenticate(origin,headers.authorization)
    if(!token&&status)return json(res,200,{...description,paired:false})
    if(!token)return json(res,401,{error:'Connect Anime Atelier Companion first.'})
    // Reject payloads before dispatch strips the original transport headers.
    if(packageRoutes.has(url)&&(headers['transfer-encoding']||Number(headers['content-length']||0)!==0))
      return json(res,400,{error:'Package requests must have an empty body.'})
    if(url==='/v1/disconnect'||url==='/v1/session'){
      if(url==='/v1/disconnect')grants.disconnect(token)
      else grants.sessionOnly(token)
      return res.writeHead(204).end()
    }
    const now=Date.now()
    if(!usage.has(origin)||usage.get(origin).reset<=now)usage.set(origin,{count:0,reset:now+60_000})
    if(++usage.get(origin).count>240)return json(res,429,{error:'Too many requests. Try again in a minute.'})
    if(status)return json(res,200,{...description,paired:true,capabilities:await capabilities(feature)})
    if(active>=8)return json(res,429,{error:'Companion busy. Try again shortly.'})
    active++
    res.once('close',()=>active--)
    if(url.startsWith('/api/forma-hair/'))res.setHeader('Access-Control-Expose-Headers','X-Hair-Edge')
    return dispatch(services,req,res,host)
  }

  const server=createServer({headersTimeout:10_000,requestTimeout:60_000},(req,res)=>{
    handle(req,res).catch(()=>{
      if(res.destroyed||res.writableEnded)return
      if(res.headersSent)res.destroy()
      else json(res,500,{error:'The local companion could not complete this request.'})
    })
  })
  server.maxConnections=48
  server.on('close',grants.clear)
  return server
}
