// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Serve the baked library packs from output/web/ in the development server,
// under the same paths and the same 18+ gate as the web host.
import {readFile} from 'node:fs/promises'
import {fileURLToPath} from 'node:url'
import {adultAllowed,libraryPacks,packPath} from './library-packs.mjs'

const root=new URL('../output/web/',import.meta.url)
const paths=new Set(libraryPacks.map(packPath))
export async function packRoute(req,res,next){
  const path=new URL(req.url,'http://localhost').pathname.slice(1)
  if(!path.startsWith('library/'))return next()
  if(!adultAllowed(path,req.headers))return res.writeHead(403,{'Cache-Control':'no-store'}).end()
  if(!paths.has(path))return next()
  try{
    const bytes=await readFile(fileURLToPath(new URL(path,root)))
    res.writeHead(200,{'Content-Type':'application/octet-stream','Content-Length':bytes.length,'Cache-Control':'no-store'})
    res.end(bytes)
  }catch{res.writeHead(404,{'Cache-Control':'no-store'}).end()}
}
const configure=server=>{server.middlewares.use(packRoute)}
export const packServer={name:'atelier-library-packs',configureServer:configure,configurePreviewServer:configure}
