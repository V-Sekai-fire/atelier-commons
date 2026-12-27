// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The CLI installer and optional native launchers start the same service.
// No Vite server, static file mount, project routes or unrestricted file paths are exposed.
import {createServer} from 'node:net'
import {mcpPorts} from './ports.mjs'
import {readFileSync,rmSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {homedir} from 'node:os'
import {fileURLToPath} from 'node:url'
import {createCompanion} from './server.mjs'
import {nativeCapabilities} from './native.mjs'
import {libraryProtocol} from '../services/content-catalog.mjs'
import {packageRoutes} from '../services/package-catalog.mjs'
import {companionPaths} from '../services/companion-install.mjs'
import {packageHandler} from '../services/package-service.mjs'
import {hairService} from '../services/hair-studio.mjs'
import {lipService} from '../services/lips.mjs'
import {voiceService} from '../services/speech.mjs'
import {clothService} from '../services/cloth-bake.mjs'
import {internService} from '../services/intern.mjs'
import {visService} from '../services/vis.mjs'
import {fabricService} from '../services/fabric.mjs'
import {dataHome} from '../services/paths.mjs'

function origins(){
  const allowed=['https://atelier-godot.local','https://atelier-tui.local',...[5850,5848,5872].flatMap(port=>['http://127.0.0.1:'+port,'http://localhost:'+port])]
  try{
    const config=JSON.parse(readFileSync(new URL('./origin.json',import.meta.url),'utf8'))
    allowed.push(config.origin)
  }catch(e){if(e.code!=='ENOENT')throw e}
  if(process.env.ANIME_ATELIER_EDITOR_ORIGIN)allowed.push(process.env.ANIME_ATELIER_EDITOR_ORIGIN)
  return allowed
}

// Test binding locally. Never send probes or a pairing challenge to an
// unrelated application already occupying the default bridge port.
export async function chooseBridgePort(candidates=mcpPorts){
  for(const port of candidates){
    const available=await new Promise(resolve=>{
      const probe=createServer(socket=>socket.destroy())
      probe.once('error',()=>resolve(false))
      probe.listen(port,'127.0.0.1',()=>probe.close(()=>resolve(true)))
    })
    if(available)return port
  }
}

export async function capabilities(key){
  const services={packages:{available:true,tools:true,library:libraryProtocol},connection:{available:true},hair:{available:true},lips:{available:true}}
  if(!key||key==='mcp'){
    const port=await chooseBridgePort()
    services.mcp=port?{available:true,backend:'stdio',port,command:process.execPath,
      args:[fileURLToPath(new URL('../mcp/server.mjs',import.meta.url))]}:
      {available:false,reason:'All MCP ports are busy. Close another assistant connection, then check again.'}
  }
  // A prompt for one of these should never start Python or warm up the GPU.
  if(key&&Object.hasOwn(services,key))return {[key]:services[key]}
  const native=await nativeCapabilities(key)
  return key?native:{...services,...native}
}

export function companionServer({origins:allowed=origins(),port=5868}={}){
  const handlers=[]
  const grantFile=join(dataHome(),'PrivateAssets','companion','connections.json')
  const server=createCompanion({origins:allowed,port,capabilities,services,grantFile})
  // Adapt only the mount-prefix convention used by our local middleware.
  // The companion validates the exact route and origin before dispatch.
  const middlewares={use(prefix,handler){
    if(typeof prefix==='function')handlers.push({prefix:'',handler:prefix})
    else handlers.push({prefix,handler})
  }}
  for(const service of [hairService,lipService,voiceService,clothService,internService,visService,fabricService])
    service.configureServer({middlewares,httpServer:server})
  const packages=packageHandler(companionPaths())
  function services(req,res){
    if(packageRoutes.has(req.url))return packages(req,res)
    // Handlers are tried in order, and a handler that does not claim the
    // route calls next() for the following ones: a catch-all mounted
    // first must not swallow every route after it.
    const dispatch=(index)=>{
      for(let i=index;i<handlers.length;i++){
        const {prefix,handler}=handlers[i]
        if(!prefix||req.url===prefix||req.url.startsWith(prefix+'/')){
          const original=req.url
          if(prefix)req.url=req.url.slice(prefix.length)||'/'
          return handler(req,res,()=>{req.url=original;dispatch(i+1)})
        }
      }
      res.writeHead(404).end()
    }
    return dispatch(0)
  }
  return server
}

// Earlier versions kept keys for online services in the data folder. Nothing
// reads them now, so they do not stay on disk.
export function removeSavedKeys({dir=dataHome(),log=console.log,warn=console.error}={}){
  const file=join(dir,'api-keys.json')
  try{rmSync(file)}
  catch(error){
    if(error.code!=='ENOENT')warn('Could not remove the saved API keys at '+file+'. Anime Atelier no longer uses them: delete that file.')
    return false
  }
  log('Removed saved API keys for services Anime Atelier no longer uses.')
  return true
}

export function startCompanion(){
  removeSavedKeys()
  const server=companionServer()
  let up=false
  const ready=()=>{up=true;console.log('Anime Atelier Companion ready at http://127.0.0.1:5868')}
  const listen=()=>server.listen(5868,'127.0.0.1',ready)
  // An older Companion that is still open holds the port. Wait for it to close
  // instead of giving up, so one run of the install command is enough.
  let waiting=false,retry
  server.on('error',error=>{
    if(error.code!=='EADDRINUSE'){
      console.error('Could not start Anime Atelier Companion.')
      process.exitCode=1
      return
    }
    if(!waiting)console.error('Port 5868 is in use, most likely by an Anime Atelier Companion that is still open. Close that one: this one starts as soon as the port is free.')
    waiting=true
    server.removeListener('listening',ready)
    retry=setTimeout(listen,2000)
  })
  listen()
  function stop(){
    clearTimeout(retry)
    server.close()
    server.closeAllConnections()
  }
  process.once('SIGINT',stop)
  process.once('SIGTERM',stop)
  return {ready:()=>up}
}

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))startCompanion()
