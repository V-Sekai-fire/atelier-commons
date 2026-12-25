// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The drawings mark each joint with a circle. Move a landmark onto the circle drawn near it.
//   node scripts/gallery-import/refine-circles.mjs <picture folder> <marks.json> <output.json> [name filter]
import {createServer} from 'node:http'
import {readFile,writeFile} from 'node:fs/promises'
import {join} from 'node:path'
import {studio} from './studio.mjs'

const [folder,input,out,filter='']=process.argv.slice(2)
const marks=JSON.parse(await readFile(input)),names=Object.keys(marks).filter(n=>marks[n].length&&n.includes(filter))
const listed=new Set(names.map(n=>n+'.png'))
const server=createServer(async(req,res)=>{
  const name=decodeURIComponent(req.url.slice(1))
  if(!listed.has(name))return res.writeHead(404).end()
  res.writeHead(200,{'Access-Control-Allow-Origin':'*','Cross-Origin-Resource-Policy':'cross-origin','Content-Type':'image/png'})
  res.end(await readFile(join(folder,name)))
}).listen(0,'127.0.0.1')
await new Promise(done=>server.once('listening',done))
const origin='http://127.0.0.1:'+server.address().port+'/'

// Runs in the page. Score every circle near a landmark by how much of its rim is inked.
async function refine([url,people]){
  const image=new Image()
  image.crossOrigin='anonymous'
  image.src=url
  await image.decode()
  const h=800,w=Math.round(h*image.naturalWidth/image.naturalHeight)
  const c=new OffscreenCanvas(w,h),g=c.getContext('2d',{willReadFrequently:true})
  g.drawImage(image,0,0,w,h)
  const rgba=g.getImageData(0,0,w,h).data,ink=new Uint8Array(w*h)
  for(let i=0;i<w*h;i++)ink[i]=rgba[4*i]<150?1:0
  // One pixel of slack for a hand-drawn rim.
  const wide=new Uint8Array(w*h)
  for(let y=1;y<h-1;y++)for(let x=1;x<w-1;x++){const k=y*w+x;wide[k]=ink[k]|ink[k-1]|ink[k+1]|ink[k-w]|ink[k+w]}
  const rim=Array.from({length:36},(_,i)=>[Math.cos(i*Math.PI/18),Math.sin(i*Math.PI/18)])
  const joints=[11,12,13,14,15,16,25,26,27,28]
  let moved=0,tried=0
  const result=people.map(person=>{
    const xs=joints.map(j=>person.image[j]),span=Math.max(...xs.map(p=>p[1]))-Math.min(...xs.map(p=>p[1]))
    const size=Math.max(.35,Math.min(1,Math.max(span,Math.max(...xs.map(p=>p[0]))-Math.min(...xs.map(p=>p[0])))/.8))
    const image=person.image.map(p=>p.slice()),circles={}
    for(const j of joints){
      const [px,py]=image[j],x0=px*h,y0=py*h,reach=.045*h*size
      const [small,large]=(j<13?[.026,.05]:j<15?[.014,.034]:j<17?[.009,.024]:j<27?[.02,.045]:[.012,.03]).map(v=>v*h*size)
      if(x0<0||y0<0||x0>=w||y0>=h)continue
      tried++
      let best=null
      for(let dy=-reach;dy<=reach;dy+=1.5)for(let dx=-reach;dx<=reach;dx+=1.5){
        const off=Math.hypot(dx,dy)/reach
        if(off>1)continue
        for(let r=small;r<=large;r+=1.2){
          let on=0,inner=0
          for(const [u,v] of rim){
            const x=Math.round(x0+dx+u*r),y=Math.round(y0+dy+v*r)
            if(x>=0&&y>=0&&x<w&&y<h&&wide[y*w+x])on++
            const p=Math.round(x0+dx+u*r*.62),q=Math.round(y0+dy+v*r*.62)
            if(p>=0&&q>=0&&p<w&&q<h&&ink[q*w+p])inner++
          }
          // A knot of lines also inks a rim, so a clear inside counts for the circle.
          const score=on/36-.5*inner/36-.12*off*off
          if(!best||score>best.score)best={score,on:on/36,x:x0+dx,y:y0+dy,r}
        }
      }
      if(best&&best.on>=.75&&best.score>=.6){
        moved++
        circles[j]=Math.round(best.on*100)/100
        image[j]=[best.x/h,best.y/h,Math.max(image[j][2],best.on)]
      }
    }
    return {...person,image,circles}
  })
  return {result,moved,tried}
}
const {page}=await studio()
const pages=await Promise.all(Array.from({length:Number(process.env.LANES||8)},()=>page.context().newPage()))
await Promise.all(pages.map(p=>p.goto(new URL('/licenses/index.html',page.url()).href)))
const done={...marks},queue=names.slice(),started=Date.now()
let moved=0,tried=0
await Promise.all(pages.map(async p=>{
  for(let name;(name=queue.shift());){
    const r=await p.evaluate(refine,[origin+encodeURIComponent(name+'.png'),marks[name]])
    done[name]=r.result;moved+=r.moved;tried+=r.tried
  }
}))
await writeFile(out,JSON.stringify(done))
console.log(names.length+' pictures in '+((Date.now()-started)/1000).toFixed(0)+' s; '+moved+' of '+tried+' landmarks moved onto a circle')
await Promise.all(pages.map(p=>p.close()))
process.exit()
