// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Shrink each depth map to a small grid of bytes, for asking which joint is nearer.
//   node scripts/gallery-import/depths.mjs <depth folder> <output.json>
import {createServer} from 'node:http'
import {readFile,readdir,writeFile} from 'node:fs/promises'
import {join} from 'node:path'
import {studio} from './studio.mjs'
const [folder,out]=process.argv.slice(2),rows=100
const files=(await readdir(folder)).filter(f=>f.endsWith('.webp')).sort(),listed=new Set(files)
const server=createServer(async(req,res)=>{
  const name=decodeURIComponent(req.url.slice(1))
  if(!listed.has(name))return res.writeHead(404).end()
  res.writeHead(200,{'Access-Control-Allow-Origin':'*','Cross-Origin-Resource-Policy':'cross-origin','Content-Type':'image/webp'})
  res.end(await readFile(join(folder,name)))
}).listen(0,'127.0.0.1')
await new Promise(done=>server.once('listening',done))
const origin='http://127.0.0.1:'+server.address().port+'/'
const {page}=await studio(),pages=await Promise.all(Array.from({length:10},()=>page.context().newPage()))
await Promise.all(pages.map(p=>p.goto(new URL('/licenses/index.html',page.url()).href)))
const result={},queue=files.slice()
await Promise.all(pages.map(async p=>{for(let f;(f=queue.shift());)result[f.replace('.webp','')]=await p.evaluate(async([url,rows])=>{
  const i=new Image();i.crossOrigin='anonymous';i.src=url;await i.decode()
  const w=Math.round(rows*i.naturalWidth/i.naturalHeight),c=new OffscreenCanvas(w,rows),g=c.getContext('2d');g.imageSmoothingQuality='high';g.drawImage(i,0,0,w,rows)
  const d=g.getImageData(0,0,w,rows).data;let s='';for(let k=0;k<w*rows;k++)s+=String.fromCharCode(d[4*k])
  return {w,h:rows,data:btoa(s)}
},[origin+encodeURIComponent(f),rows])}))
await writeFile(out,JSON.stringify(result));console.log(files.length+' depth maps')
await Promise.all(pages.map(p=>p.close()));process.exit()
