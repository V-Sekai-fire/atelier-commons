// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Read 21 points of each hand from enlarged crops of the drawings, with MediaPipe's hand model.
//   node scripts/gallery-import/read-hands.mjs <work folder> <fitted poses.json> <output.json>
import {createServer} from 'node:http'
import {readFile,writeFile} from 'node:fs/promises'
import {studio} from './studio.mjs'

const [work,fitted,out]=process.argv.slice(2),rows=JSON.parse(await readFile(fitted))
const jobs=Object.entries(rows).flatMap(([id,r])=>[...new Set(r.crops.map(c=>c.view))].map(view=>({id,view,crops:r.crops.filter(c=>c.view===view)})))
const files=new Map([['/model',work+'/tools/hand_landmarker.task'],...jobs.flatMap(({id,view})=>[['/'+id+'_'+view+'.png',work+'/cache/img/'+id+'_'+view+'.png'],['/'+id+'_'+view+'.webp',work+'/cache/img/depth/'+id+'_'+view+'.webp']])])
const server=createServer(async(req,res)=>{
  const file=files.get(decodeURIComponent(req.url))
  if(!file)return res.writeHead(404).end()
  res.writeHead(200,{'Access-Control-Allow-Origin':'*','Cross-Origin-Resource-Policy':'cross-origin'})
  res.end(await readFile(file))
}).listen(0,'127.0.0.1')
await new Promise(done=>server.once('listening',done))
const origin='http://127.0.0.1:'+server.address().port
// Runs in the page.
async function read([line,depth,crops]){
  const load=async url=>{const i=new Image();i.crossOrigin='anonymous';i.src=url;await i.decode();return i}
  const [a,b]=await Promise.all([load(line),load(depth)]),H=a.naturalHeight,S=384,round=v=>Math.round(v*1e4)/1e4,found=[]
  for(const crop of crops){
    const size=crop.size*H,x0=crop.x*H-size/2,y0=crop.y*H-size/2
    const draw=(image,ratio)=>{const c=new OffscreenCanvas(S,S),g=c.getContext('2d',{willReadFrequently:true});g.fillStyle='#fff';g.fillRect(0,0,S,S);g.imageSmoothingQuality='high';g.drawImage(image,-x0*S/size,-y0*S/size,image.naturalWidth*ratio*S/size,image.naturalHeight*ratio*S/size);return g.getImageData(0,0,S,S)}
    const ink=draw(a,1),far=draw(b,H/b.naturalHeight),d=(x,y)=>far.data[4*(Math.min(S-1,Math.max(0,y))*S+Math.min(S-1,Math.max(0,x)))]
    // White reached from the edge of the crop, and far away, is paper.
    const outside=new Uint8Array(S*S),stack=[],visit=(x,y)=>{const k=y*S+x;if(!outside[k]&&ink.data[4*k]>225&&d(x,y)<150){outside[k]=1;stack.push(k)}}
    for(let i=0;i<S;i++){visit(i,0);visit(i,S-1);visit(0,i);visit(S-1,i)}
    while(stack.length){const k=stack.pop(),x=k%S,y=(k-x)/S;if(x)visit(x-1,y);if(x<S-1)visit(x+1,y);if(y)visit(x,y-1);if(y<S-1)visit(x,y+1)}
    // A hand on the body has the body's own tone. Its depth sets it apart: what lies behind
    // the hand is painted as dark cloth, so the hand stands out as it does in a photograph.
    const near=[]
    for(let y=S*.32;y<S*.68;y+=6)for(let x=S*.32;x<S*.68;x+=6)if(!outside[Math.round(y)*S+Math.round(x)])near.push(d(Math.round(x),Math.round(y)))
    near.sort((p,q)=>p-q)
    const hand=near[Math.floor(near.length*.7)]??200
    const paint=slack=>{const o=new ImageData(S,S);for(let y=0;y<S;y++)for(let x=0;x<S;x++){
      const k=y*S+x,l=ink.data[4*k]/255
      if(outside[k]){o.data.set([206*l,210*l,216*l,255],4*k);continue}
      if(slack&&d(x,y)<hand-slack){o.data.set([58*l,66*l,86*l,255],4*k);continue}
      const nx=(d(x-5,y)-d(x+5,y))/14,ny=(d(x,y-5)-d(x,y+5))/14,s=Math.max(.5,Math.min(1.05,.42+.65*(1-.4*nx-.5*ny)/Math.hypot(nx,ny,1)))*(.3+.7*l)
      o.data.set([234*s,186*s,162*s,255],4*k)}return o}
    for(const skin of [14,26,0])for(const degrees of [0,90,270,180]){
      const source=new OffscreenCanvas(S,S);source.getContext('2d').putImageData(paint(skin),0,0)
      const c=document.createElement('canvas');c.width=c.height=S
      const g=c.getContext('2d'),t=degrees*Math.PI/180,cos=Math.round(Math.cos(t)),sin=Math.round(Math.sin(t))
      g.translate(S/2,S/2);g.rotate(t);g.drawImage(source,-S/2,-S/2)
      const r=hands.detect(c)
      r.landmarks.forEach((points,i)=>found.push({side:crop.side,skin,turn:degrees,label:r.handedness[i][0].categoryName,score:round(r.handedness[i][0].score),
        image:points.map(p=>{const x=p.x-.5,y=p.y-.5;return [round(cos*x+sin*y+.5),round(-sin*x+cos*y+.5)]}),
        world:r.worldLandmarks[i].map(p=>[round((cos*p.x+sin*p.y)*10),round((-sin*p.x+cos*p.y)*10),round(p.z*10)])}))
      r.close?.()
      if(found.filter(h=>h.side===crop.side&&h.score>.9).length>2)break
    }
  }
  return found
}
const {page}=await studio(),pages=await Promise.all(Array.from({length:Number(process.env.LANES||10)},()=>page.context().newPage()))
await Promise.all(pages.map(async p=>{
  await p.goto(new URL('/licenses/index.html',page.url()).href)
  await p.evaluate(async url=>{
    const {HandLandmarker}=await import('/node_modules/@mediapipe/tasks-vision/vision_bundle.mjs'),base='/node_modules/@mediapipe/tasks-vision/wasm/'
    window.hands=await HandLandmarker.createFromOptions({wasmLoaderPath:base+'vision_wasm_internal.js',wasmBinaryPath:base+'vision_wasm_internal.wasm'},
      {baseOptions:{modelAssetBuffer:new Uint8Array(await (await fetch(url)).arrayBuffer()),delegate:'CPU'},runningMode:'IMAGE',numHands:1,minHandDetectionConfidence:.1,minHandPresenceConfidence:.3})
  },origin+'/model')
}))
const result={},queue=jobs.slice(),started=Date.now()
await Promise.all(pages.map(async p=>{for(let j;(j=queue.shift());)(result[j.id]??={})[j.view]=await p.evaluate(read,[origin+'/'+j.id+'_'+j.view+'.png',origin+'/'+j.id+'_'+j.view+'.webp',j.crops])}))
await writeFile(out,JSON.stringify(result))
const ids=Object.keys(result),has=s=>ids.filter(id=>Object.values(result[id]).some(l=>l.some(h=>h.side===s))).length
console.log(jobs.length+' pictures in '+((Date.now()-started)/1000).toFixed(0)+' s; of '+ids.length+' poses the left hand was read in '+has('_l')+', the right in '+has('_r'))
await Promise.all(pages.map(p=>p.close()))
process.exit()
