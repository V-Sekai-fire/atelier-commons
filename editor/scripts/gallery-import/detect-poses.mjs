// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Read body landmarks from reference pictures with the MediaPipe model the editor
// already installs. Writes numbers only.
// A drawing alone is seldom read as a person, so each picture is drawn again as a shaded,
// skin-coloured figure from its outline and its depth map, and read at several rotations.
//   node scripts/gallery-import/detect-poses.mjs <picture folder> <output.json> [name filter]
// The folder holds <name>.png and depth/<name>.webp.
import {createServer} from 'node:http'
import {readFile,readdir,writeFile} from 'node:fs/promises'
import {join} from 'node:path'
import {studio} from './studio.mjs'

const [folder,out,filter='']=process.argv.slice(2)
const files=(await readdir(folder)).filter(f=>/\.(png|webp)$/.test(f)&&f.includes(filter)).sort()
// Serve the pictures to the page on loopback, by listed name only.
const listed=new Set(files.flatMap(f=>[f,'depth/'+f.replace('.png','.webp')]))
const server=createServer(async(req,res)=>{
  const name=decodeURIComponent(req.url.slice(1))
  if(!listed.has(name))return res.writeHead(404).end()
  res.writeHead(200,{'Access-Control-Allow-Origin':'*','Cross-Origin-Resource-Policy':'cross-origin','Content-Type':'image/'+(name.endsWith('webp')?'webp':'png')})
  res.end(await readFile(join(folder,name)))
}).listen(0,'127.0.0.1')
await new Promise(done=>server.once('listening',done))
const origin='http://127.0.0.1:'+server.address().port+'/'
const {page}=await studio()
const lanes=Number(process.env.LANES||4),pages=await Promise.all(Array.from({length:lanes},()=>page.context().newPage()))
await Promise.all(pages.map(async p=>{
  // A bare page on the editor's origin, so the model route accepts the request.
  await p.goto(new URL('/licenses/index.html',page.url()).href)
  await p.evaluate(async()=>{
    const {modelBytes}=await import('/src/app/package-install.js')
    const {PoseLandmarker}=await import('/node_modules/@mediapipe/tasks-vision/vision_bundle.mjs')
    const base='/node_modules/@mediapipe/tasks-vision/wasm/'
    window.landmarker=await PoseLandmarker.createFromOptions(
      {wasmLoaderPath:base+'vision_wasm_internal.js',wasmBinaryPath:base+'vision_wasm_internal.wasm'},
      {baseOptions:{modelAssetBuffer:await modelBytes('pose'),delegate:'CPU'},runningMode:'IMAGE',numPoses:2,
        minPoseDetectionConfidence:.2,minPosePresenceConfidence:.2})
  })
}))
// Runs in the page.
async function read([line,depth]){
  const load=async url=>{const i=new Image();i.crossOrigin='anonymous';i.src=url;await i.decode();return i}
  const [a,b]=await Promise.all([load(line),load(depth)])
  const w=600,h=Math.round(w*a.naturalHeight/a.naturalWidth)
  const pixels=image=>{
    const c=new OffscreenCanvas(w,h),g=c.getContext('2d',{willReadFrequently:true})
    g.drawImage(image,0,0,w,h)
    return g.getImageData(0,0,w,h)
  }
  const ink=pixels(a),far=pixels(b),d=(x,y)=>far.data[4*(Math.min(h-1,Math.max(0,y))*w+Math.min(w-1,Math.max(0,x)))]
  // White reached from the border is background. Everything else is the figure.
  const outside=new Uint8Array(w*h),stack=[]
  const visit=(x,y)=>{const k=y*w+x;if(!outside[k]&&ink.data[4*k]>215){outside[k]=1;stack.push(k)}}
  for(let x=0;x<w;x++){visit(x,0);visit(x,h-1)}
  for(let y=0;y<h;y++){visit(0,y);visit(w-1,y)}
  while(stack.length){const k=stack.pop(),x=k%w,y=(k-x)/w;if(x)visit(x-1,y);if(x<w-1)visit(x+1,y);if(y)visit(x,y-1);if(y<h-1)visit(x,y+1)}
  const figure=new ImageData(w,h)
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){
    const k=y*w+x,o=4*k
    let shade=1
    if(!outside[k]){
      const nx=(d(x-3,y)-d(x+3,y))/14,ny=(d(x,y-3)-d(x,y+3))/14,n=Math.hypot(nx,ny,1)
      shade=Math.max(.35,Math.min(1.1,.35+.75*(1-.45*nx-.55*ny)/n/1.2))*(.45+.55*ink.data[o]/255)
    }
    const c=outside[k]?[214,217,222]:[226*shade,178*shade,152*shade]
    figure.data.set([...c,255],o)
  }
  const round=v=>Math.round(v*1e4)/1e4,found=[]
  const source=new OffscreenCanvas(w,h)
  source.getContext('2d').putImageData(figure,0,0)
  for(const degrees of [0,90,-90,180]){
    const swap=degrees%180!==0,W=swap?h:w,H=swap?w:h
    const c=document.createElement('canvas')
    c.width=W;c.height=H
    const g=c.getContext('2d'),t=degrees*Math.PI/180,cos=Math.round(Math.cos(t)),sin=Math.round(Math.sin(t))
    g.fillStyle='rgb(214,217,222)';g.fillRect(0,0,W,H)
    g.translate(W/2,H/2);g.rotate(t);g.drawImage(source,-w/2,-h/2)
    const r=landmarker.detect(c)
    // Undo the rotation, so every reading is in the upright picture's axes.
    r.landmarks.forEach((points,i)=>found.push({turn:degrees,
      image:points.map(q=>{const x=q.x*W-W/2,y=q.y*H-H/2;return [round((cos*x+sin*y+w/2)/h),round((-sin*x+cos*y+h/2)/h),round(q.visibility??0)]}),
      world:r.worldLandmarks[i].map(q=>[round(cos*q.x+sin*q.y),round(-sin*q.x+cos*q.y),round(q.z)])}))
    r.close?.()
  }
  return found
}
const result={},queue=files.slice(),started=Date.now()
await Promise.all(pages.map(async p=>{
  for(let name;(name=queue.shift());)result[name.replace(/\.\w+$/,'')]=await p.evaluate(read,
    [origin+encodeURIComponent(name),origin+encodeURIComponent('depth/'+name.replace('.png','.webp'))])
}))
await writeFile(out,JSON.stringify(result))
console.log(files.length+' pictures in '+((Date.now()-started)/1000).toFixed(0)+' s; '+Object.values(result).filter(r=>r.length).length+' with a figure')
await Promise.all(pages.map(p=>p.close()))
process.exit()
