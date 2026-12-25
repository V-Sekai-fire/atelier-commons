// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Reduce each drawing to its figure's mask on a small grid, for fitting a silhouette to it.
//   node scripts/gallery-import/outlines.mjs <picture folder> <output.json> [name filter]
// The output holds, per picture, the grid's width and the filled cells as run lengths.
import {createServer} from 'node:http'
import {readFile,readdir,writeFile} from 'node:fs/promises'
import {join} from 'node:path'
import {studio} from './studio.mjs'

const [folder,out,filter='']=process.argv.slice(2),rows=200
const files=(await readdir(folder)).filter(f=>f.endsWith('.png')&&f.includes(filter)).sort()
const listed=new Set(files.flatMap(f=>[f,'depth/'+f.replace('.png','.webp')]))
const server=createServer(async(req,res)=>{
  const name=decodeURIComponent(req.url.slice(1))
  if(!listed.has(name))return res.writeHead(404).end()
  res.writeHead(200,{'Access-Control-Allow-Origin':'*','Cross-Origin-Resource-Policy':'cross-origin','Content-Type':'image/'+(name.endsWith('webp')?'webp':'png')})
  res.end(await readFile(join(folder,name)))
}).listen(0,'127.0.0.1')
await new Promise(done=>server.once('listening',done))
const origin='http://127.0.0.1:'+server.address().port+'/'
// Runs in the page.
async function mask([url,rows]){
  const image=new Image()
  image.crossOrigin='anonymous'
  image.src=url
  await image.decode()
  const h=rows*3,w=Math.round(rows*image.naturalWidth/image.naturalHeight)*3
  const c=new OffscreenCanvas(w,h),g=c.getContext('2d',{willReadFrequently:true})
  g.drawImage(image,0,0,w,h)
  const ink=g.getImageData(0,0,w,h).data,outside=new Uint8Array(w*h),stack=[]
  const visit=(x,y)=>{const k=y*w+x;if(!outside[k]&&ink[4*k]>205){outside[k]=1;stack.push(k)}}
  for(let x=0;x<w;x++){visit(x,0);visit(x,h-1)}
  for(let y=0;y<h;y++){visit(0,y);visit(w-1,y)}
  while(stack.length){const k=stack.pop(),x=k%w,y=(k-x)/w;if(x)visit(x-1,y);if(x<w-1)visit(x+1,y);if(y)visit(x,y-1);if(y<h-1)visit(x,y+1)}
  const W=w/3,cells=[]
  for(let y=0;y<rows;y++)for(let x=0;x<W;x++){
    let n=0
    for(let j=0;j<3;j++)for(let i=0;i<3;i++)n+=outside[(3*y+j)*w+3*x+i]?0:1
    cells.push(n>4?1:0)
  }
  const runs=[]
  let last=0,n=0
  for(const v of cells){if(v===last)n++;else{runs.push(n);last=v;n=1}}
  runs.push(n)
  return {w:W,h:rows,runs}
}
const {page}=await studio()
const pages=await Promise.all(Array.from({length:10},()=>page.context().newPage()))
await Promise.all(pages.map(p=>p.goto(new URL('/licenses/index.html',page.url()).href)))
const result={},queue=files.slice()
await Promise.all(pages.map(async p=>{for(let f;(f=queue.shift());)result[f.replace('.png','')]=await p.evaluate(mask,[origin+encodeURIComponent(f),rows])}))
await writeFile(out,JSON.stringify(result))
console.log(files.length+' outlines')
await Promise.all(pages.map(p=>p.close()))
process.exit()
