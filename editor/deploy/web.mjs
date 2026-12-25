// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The static build uses Node built-ins. Only the Railway target bundles a
// download signer. Neither build includes local middleware or MCP.
import {createServer} from 'node:http'
import {chownSync,createReadStream,mkdirSync} from 'node:fs'
import {readFile,realpath,stat} from 'node:fs/promises'
import {pipeline} from 'node:stream/promises'
import {extname,relative,resolve,sep} from 'node:path'
import {fileURLToPath} from 'node:url'
import {coffeeRoutes} from './coffee.mjs'
import {usageRoutes} from './usage.mjs'
import {adultAllowed,adultPrefix,libraryPacks,packPath} from '../services/library-packs.mjs'

const root=fileURLToPath(new URL('../output/web/',import.meta.url))
const types={'.js':'text/javascript','.zip':'application/zip','.html':'text/html; charset=utf-8','.css':'text/css','.wasm':'application/wasm',
  '.json':'application/json','.txt':'text/plain; charset=utf-8','.png':'image/png','.webp':'image/webp',
  '.jpg':'image/jpeg','.woff':'font/woff','.woff2':'font/woff2','.svg':'image/svg+xml',
  '.pdf':'application/pdf','.epub':'application/epub+zip','.ttf':'font/ttf'}
// The documents ship beside the editor under these paths (layers/vsekaiCommons/documentation in the repository). Under
// them a directory answers with its index.html and a missing page with that set's own 404.html.
const documents=['style-guide','commons','documents']
const packPaths=new Set(libraryPacks.map(packPath))

export function webServer(download,coffeeOptions,usageOptions){
  const coffee=coffeeRoutes(coffeeOptions)
  let usage
  try{usage=usageRoutes(usageOptions)}
  catch(error){console.error('Usage storage unavailable',error.code||error.message)}
  const server=createServer(async(req,res)=>{
    try{
      if(req.url==='/usage'&&usage)return res.writeHead(307,{Location:'/usage/'}).end()
      if(req.url==='/activity'||req.url.startsWith('/usage/')){
        if(!usage)return res.writeHead(404,{'Cache-Control':'no-store'}).end()
        try{return await usage.handle(req,res)}
        catch(error){
          console.error('Usage request failed',error.code)
          return res.writeHead(503).end()
        }
      }
      if(req.url.startsWith('/coffee/')||req.url.split('?')[0]==='/donate')return await coffee(req,res)
      if(!['GET','HEAD'].includes(req.method))return res.writeHead(405,{Allow:'GET, HEAD'}).end()
      const path=decodeURIComponent(new URL(req.url,'http://localhost').pathname)
      let key=path==='/'?'index.html':path==='/editor'?'editor.html':path.slice(1)
      const section=documents.find(name=>key===name||key.startsWith(name+'/'))
      if(key===section)return res.writeHead(308,{Location:'/'+section+'/'}).end()
      if(section&&key.endsWith('/'))key+='index.html'
      // Refuse the gated set without the reader's confirmation, wherever it is stored.
      if(!adultAllowed(key,req.headers))return res.writeHead(403,{'Cache-Control':'no-store'}).end()
      if(key.startsWith('library/')&&!packPaths.has(key)&&download?.library){
        // Stream only catalogued objects. Keep bucket URLs and credentials private.
        // Without a bucket signer (static deploy) fall through to serving the
        // baked output/web/library/<sha256> objects from disk.
        const item=download.library(key,req.method)
        if(!item)return res.writeHead(404).end()
        const upstream=await item.response.catch(()=>null)
        if(upstream?.status!==200||Number(upstream.headers.get('content-length'))!==item.bytes){
          await upstream?.body?.cancel()
          return res.writeHead(502,{'Cache-Control':'no-store'}).end()
        }
        res.writeHead(200,{'Content-Type':'application/octet-stream','Content-Length':item.bytes,
          'Cache-Control':'public, max-age=31536000, immutable','X-Content-Type-Options':'nosniff'})
        if(req.method==='HEAD')return res.end()
        return await pipeline(upstream.body,res)
      }
      if(download&&key===download.key){
        try{
          const location=await download.location(req.method)
          return res.writeHead(307,{Location:location,'Cache-Control':'private, no-store','Referrer-Policy':'no-referrer'}).end()
        }catch{return res.writeHead(503,{'Cache-Control':'no-store'}).end()}
      }
      let file=resolve(root,key)
      let status=200
      if(section&&!(await stat(file).then(found=>found.isFile(),()=>false))){
        file=resolve(root,section,'404.html')
        key=section+'/404.html'
        status=404
      }
      // Several spellings resolve to one file, so ask the gate about the file itself.
      const served=relative(root,file).split(sep).join('/').toLowerCase()
      if(!adultAllowed(served,req.headers))return res.writeHead(403,{'Cache-Control':'no-store'}).end()
      if(!file.startsWith(root)||key.split('/').some(p=>p.startsWith('.'))||await realpath(file)!==file)
        return res.writeHead(404).end()
      const meta=await stat(file)
      if(!meta.isFile())return res.writeHead(404).end()
      res.writeHead(status,{
        'Content-Type':types[extname(file)]||'application/octet-stream',
        'Content-Length':meta.size,
        'Cache-Control':served.startsWith(adultPrefix)?'private, no-store':key.startsWith('assets/')||key.startsWith('library/')?'public, max-age=31536000, immutable':'no-cache',
        'X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer',
        'Content-Security-Policy':"frame-ancestors 'none'; base-uri 'none'; object-src 'none'; form-action 'none'; connect-src 'self' data: blob: http://127.0.0.1:5868 ws://127.0.0.1:5867 ws://127.0.0.1:15867 ws://127.0.0.1:25867"
      })
      if(req.method==='HEAD')return res.end()
      await pipeline(createReadStream(file),res)
    }catch{
      if(!res.headersSent)res.writeHead(404).end()
      else res.destroy()
    }
  })
  if(usage)server.once('close',usage.close)
  return server
}

// A Railway volume is mounted as root. If the container was explicitly
// started as root, prepare just this directory and drop privileges before
// opening the database or accepting HTTP requests.
function hostedUsage(){
  const password=process.env.ANIME_ATELIER_USAGE_PASSWORD
  const root=process.getuid?.()===0
  try{
    if(!password)return
    if(process.env.RAILWAY_VOLUME_MOUNT_PATH!=='/data'){
      console.error('Usage disabled: mount the persistent volume at /data.')
      return
    }
    mkdirSync('/data/usage',{recursive:true,mode:0o700})
    if(root)chownSync('/data/usage',1000,1000)
    return {file:'/data/usage/counts.sqlite',password}
  }catch(error){console.error('Usage directory unavailable',error.code)}
  finally{
    if(root&&(process.env.RAILWAY_SERVICE_ID||password)){
      process.setgroups([])
      process.setgid(1000)
      process.setuid(1000)
    }
  }
}

if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)){
  const usage=hostedUsage()
  const host=process.env.ANIME_ATELIER_WEB_HOST||'127.0.0.1'
  const port=Number(process.env.PORT||5850)
  const download=process.env.ANIME_ATELIER_RAILWAY_DOWNLOADS==='1'
    ?(await import('./bucket.mjs')).hostedDownload(process.env,JSON.parse(await readFile(root+'companion/manifest.json','utf8')))
    :undefined
  const server=webServer(download,undefined,usage)
  server.listen(port,host,()=>console.log('Anime Atelier static editor at http://'+host+':'+port+'/'))
}
