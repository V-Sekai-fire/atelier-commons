// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The editor as a text terminal interface, in the browser. It pairs with
// the companion over /v1/native-pair and edits the intern string category
// over REST: numerics as sliders, categories by option, freeform strings
// by typing. The 3D VIS beside it reads the same store and shows the
// picked image. No DOM panels, no Three.js controls.
import {companionCommand} from '../platform/web/install-command.js'
import {installInstructions} from '../platform/web/install-instructions.js'
import * as T from 'three'
import {OrbitControls} from 'three/addons/controls/OrbitControls.js'
const base='http://127.0.0.1:5868'
let token=''
async function call(path,method='GET',body){
  const res=await fetch(base+path,{method,headers:{'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{})},
    body:body===undefined?undefined:JSON.stringify(body)})
  if(!res.ok)throw Error('Companion answered '+res.status+' for '+path)
  return res.json()
}
async function pair(){
  const reply=await call('/v1/native-pair','POST',{origin:location.origin})
  if(reply.service!=='atelier-companion'||!reply.token)throw Error('Companion did not pair the TUI.')
  token=reply.token
}
// --- 3D VIS: one cube per intern field, plus the picked image. ---
const canvas=document.querySelector('#vis')
const renderer=new T.WebGLRenderer({canvas,antialias:true})
renderer.setPixelRatio(Math.min(devicePixelRatio,2))
const scene=new T.Scene()
scene.background=new T.Color(0x141210)
scene.add(new T.AmbientLight(0xffffff,.7))
const sun=new T.DirectionalLight(0xffffff,1.4)
sun.position.set(3,6,4)
scene.add(sun)
const camera=new T.PerspectiveCamera(50,1,.1,100)
camera.position.set(4,4,6)
new OrbitControls(camera,canvas)
const normalized=field=>{
  if(field.kind==='numeric'){
    const span=field.max-field.min
    return span>0?Math.min(1,Math.max(0,(field.value-field.min)/span)):0
  }
  if(field.kind==='category'){
    const i=field.options.findIndex(([k])=>String(k)===String(field.value))
    return i<0?0:i/Math.max(field.options.length-1,1)
  }
  return field.kind==='freeform'&&field.value?1:0
}
const cubeColor=field=>field.kind==='numeric'?new T.Color(0x33d9ff):field.kind==='category'?new T.Color(0x57ff73):new T.Color(0xff73e6)
const cubes=new Map()
let pickedPlane=null
function draw(fields){
  for(const [key,cube] of cubes)if(!fields.some(f=>fieldKey(f)===key))cube.removeFromParent()
  cubes.clear()
  fields.forEach((field,i)=>{
    const key=fieldKey(field)
    const cube=new T.Mesh(new T.BoxGeometry(1,1,1),new T.MeshStandardMaterial({color:cubeColor(field),roughness:.7}))
    const t=normalized(field)
    cube.scale.setScalar(.5+t)
    cube.position.set((i%8)-3.5,Math.floor(i/8)*1.2,0)
    cube.userData.title=`${field.kind} ${field.label} = ${JSON.stringify(field.value)}`
    scene.add(cube)
    cubes.set(key,cube)
  })
}
const fieldKey=field=>field.kind+'/'+field.label
async function drawPicked(){
  const res=await fetch(base+'/api/vis/picked-image',{headers:{authorization:'Bearer '+token}})
  if(!res.ok)return
  const buffer=await res.arrayBuffer()
  const url=URL.createObjectURL(new Blob([buffer],{type:res.headers.get('content-type')||'image/png'}))
  const texture=await new T.TextureLoader().loadAsync(url)
  if(pickedPlane)pickedPlane.removeFromParent()
  const plane=new T.Mesh(new T.PlaneGeometry(2,2),new T.MeshBasicMaterial({map:texture}))
  plane.position.set(0,3,-.5)
  scene.add(plane)
  pickedPlane=plane
}
function resize(){
  const width=canvas.clientWidth||1,height=canvas.clientHeight||1
  renderer.setSize(width,height,false)
  camera.aspect=width/height
  camera.updateProjectionMatrix()
}
addEventListener('resize',resize)
;(function animate(){
  requestAnimationFrame(animate)
  renderer.render(scene,camera)
})()
// --- TUI: the terminal half. ---
const term=document.querySelector('#term')
let fields=[],cursor=0
const step=field=>field.integer?1:Math.max(.01,(field.max-field.min)/100)
const show=()=>{
  term.textContent=''
  term.append('Anime Atelier TUI — intern strings. j/k move, +/− slider, ←/→ category, i pick image, Enter type, p preview.\n')
  fields.forEach((field,i)=>{
    const shown=field.kind==='category'?field.options.map(([k,v])=>k===String(field.value)?'['+v+']':v).join(' '):
      field.kind==='numeric'?`${field.value} [${field.min}..${field.max}]`:JSON.stringify(field.value)
    term.append(`${i===cursor?'▶ ':' '} ${field.kind.padEnd(8)} ${field.label.padEnd(28)} ${shown}\n`)
  })
}
const append=text=>{term.textContent+=text}
async function setField(field,value){
  const res=await fetch(base+`/api/intern/${field.kind}/${encodeURIComponent(field.label)}`,{method:'POST',
    headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify({value})})
  if(!res.ok)throw Error('Companion answered '+res.status)
  fields[cursor]=await res.json()
  draw(fields)
}
async function refresh(){
  fields=(await call('/api/intern')).fields
  draw(fields)
  show()
}
async function startupInstructions(){
  try{
    const response=await fetch('/companion/manifest.json',{cache:'no-store',redirect:'error',signal:AbortSignal.timeout(5000)})
    if(!response.ok)throw Error('manifest '+response.status)
    const platform=/mac/i.test(navigator.userAgentData?.platform||navigator.platform)?'macos':/win/i.test(navigator.userAgentData?.platform||navigator.platform)?'windows':'linux'
    return installInstructions({terminal:platform==='windows'?'PowerShell':'sh',command:companionCommand(await response.json(),location.origin,platform)},location.origin)
  }catch{
    return 'Start Anime Atelier Companion in a terminal, in the editor folder:\n\n  npm run companion\n\nKeep it running. The TUI reconnects when it answers.'
  }
}
async function start(){
  while(true){
    try{await pair();await refresh();return}catch(error){
      term.textContent=`Companion not reachable at ${base}: ${error.message}\n\n${await startupInstructions()}\n\nRetrying in 2s…\n`
      await new Promise(resolve=>setTimeout(resolve,2000))
    }
  }
}
const fileInput=document.querySelector('#pick')
fileInput.addEventListener('change',async()=>{
  const file=fileInput.files[0]
  if(!file)return
  const res=await fetch(base+'/api/vis/picked-image',{method:'POST',headers:{'content-type':file.type,authorization:'Bearer '+token,'x-vis-name':file.name},body:await file.arrayBuffer()})
  append(res.ok?`picked ${file.name} — shown in the VIS\n`:`pick failed: ${res.status}\n`)
  drawPicked()
})
addEventListener('keydown',async e=>{
  const field=fields[cursor]
  if(e.key==='j'||e.key==='ArrowDown'){cursor=Math.min(fields.length-1,cursor+1);show();return}
  if(e.key==='k'||e.key==='ArrowUp'){cursor=Math.max(0,cursor-1);show();return}
  if(e.key==='i'){fileInput.click();return}
  if(e.key==='p'){append('VIS: the 3D preview beside the terminal reads the same store.\n');return}
  if(field?.kind==='numeric'&&(e.key==='+'||e.key==='-'||e.key==='ArrowRight'||e.key==='ArrowLeft')){
    const next=Math.round((field.value+(e.key==='+'||e.key==='ArrowRight'?step(field):-step(field)))*10000)/10000
    try{await setField(field,next)}catch{append('Rejected: '+next+'\n')}
    show();return
  }
  if(field?.kind==='category'&&(e.key==='ArrowRight'||e.key==='ArrowLeft')){
    const index=field.options.findIndex(([k])=>String(k)===String(field.value))
    const next=field.options[(index+(e.key==='ArrowRight'?1:-1)+field.options.length)%field.options.length][0]
    try{await setField(field,next)}catch{append('Rejected: '+next+'\n')}
    show();return
  }
  if(field?.kind==='freeform'&&e.key==='Enter'){
    const value=prompt('Freeform value:')
    if(value!==null){try{await setField(field,value)}catch{append('Rejected\n')}show()}
  }
})
setInterval(()=>{refresh().catch(()=>{});drawPicked().catch(()=>{})},2000)
await start()
resize()
