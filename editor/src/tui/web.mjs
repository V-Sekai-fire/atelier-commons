// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The editor as a text terminal interface, in the browser. It pairs with
// the companion over /v1/native-pair and edits the intern string category
// over REST: numerics as sliders, categories by option, freeform strings
// by typing. The 3D VIS beside it reads the same store and shows the
// picked image. No DOM panels, no Three.js controls.
import {companionCommand} from '../platform/web/install-command.js'
import {installInstructions} from '../platform/web/install-instructions.js'
import {tabOf,TABS} from '../app/custom-intern.js'
import {toStereoPcm16,waveformPeaks} from './audio.mjs'
import {scheduleValue} from './schedule.mjs'
import {axisAngleToQuaternion,quaternionToMatrix,describeRotation} from './so3.mjs'
import {line,circle,arc,polyline,spline,catmullRom,offset,trim,fillet,mirror,scale,rotate,move,intersect,length} from './fabric.mjs'
import * as T from 'three'
import {GLTFLoader} from 'three/addons/loaders/GLTFLoader.js'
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
function draw(fields){
  for(const [key,cube] of cubes)if(!fields.some(f=>fieldKey(f)===key))cube.removeFromParent()
  cubes.clear()
  const counts={}
  for(const field of fields){
    const key=fieldKey(field)
    const tab=tabOf(field.label)
    const zone=TABS.indexOf(tab)
    const slot=counts[tab]=(counts[tab]||0)+1
    const cube=new T.Mesh(new T.BoxGeometry(1,1,1),new T.MeshStandardMaterial({color:cubeColor(field),roughness:.7}))
    const t=normalized(field)
    cube.scale.setScalar(.5+t)
    cube.position.set(zone*3-15,(slot-1)*.9,0)
    cube.userData.title=`${field.kind} ${field.label} = ${JSON.stringify(field.value)}`
    scene.add(cube)
    cubes.set(key,cube)
  }
}
const fieldKey=field=>field.kind+'/'+field.label
// The intermediate parameter VIS: one curve per schedule key, drawn from
// the start and end numerics and the category, with a marker at the
// intermediate value as t sweeps. The generated UI's fields are the
// cubes; the curves are what the solver computes between them.
const scheduleKeys=['icp','icpTol','normalCompat','keypoint','regGlobal','regLocal','regProportions','regPose']
const scheduleGroup=new T.Group()
scheduleGroup.position.set(0,0,0)
scene.add(scheduleGroup)
function drawSchedules(fields){
  while(scheduleGroup.children.length)scheduleGroup.children.pop().removeFromParent()
  const drawGroup=(prefix,zone)=>{
    const keys=prefix==='face:'?['icp','icpTol','normalCompat','keypoint','modelRegularization','patchSmoothness']:scheduleKeys
    for(const key of keys){
      const start=fields.find(f=>f.label===prefix+key)?.value
      const end=fields.find(f=>f.label===prefix+key+'End')?.value
      const curveField=fields.find(f=>f.label===key+'Curve')
      if(start===undefined||end===undefined||!curveField)continue
      const curve=Number(curveField.value)
      const max=Math.max(Math.abs(start),Math.abs(end),1)
      const points=[]
      for(let i=0;i<=32;i++){
        const t=i/32
        points.push(new T.Vector3((i-16)*.15,scheduleValue(start,end,curve,t)/max*1.5,.3*Math.sin(t*Math.PI)))
      }
      const line=new T.Line(new T.BufferGeometry().setFromPoints(points),new T.LineBasicMaterial({color:0x33d9ff}))
      line.position.set(zone*3-15,4,0)
      line.userData={key,start,end,curve,max,zoneX:zone*3-15}
      scheduleGroup.add(line)
      const marker=new T.Mesh(new T.SphereGeometry(.09,12,10),new T.MeshBasicMaterial({color:0xff5566}))
      marker.position.set(zone*3-15-2.4,4,0)
      marker.userData={key,start,end,curve,max,zoneX:zone*3-15}
      scheduleGroup.add(marker)
    }
  }
  drawGroup('body:',0)
  drawGroup('face:',1)
}
const rendered=new Map()
async function drawPicked(kind){
  const res=await fetch(base+`/api/vis/picked/${kind}`,{headers:{authorization:'Bearer '+token}})
  if(!res.ok)return
  const buffer=await res.arrayBuffer()
  const key=kind+':'+buffer.byteLength+':'+(res.headers.get('content-type')||'')
  if(rendered.get(kind)===key)return
  rendered.set(kind,key)
  const url=URL.createObjectURL(new Blob([buffer],{type:res.headers.get('content-type')||'application/octet-stream'}))
  const group=new T.Group()
  group.position.set((['image','video','model','texture','text'].indexOf(kind)%2)*3-1.5,0,(['image','video','model','texture','text'].indexOf(kind)>=2?3:0))
  if(kind==='image'||kind==='texture'){
    const texture=await new T.TextureLoader().loadAsync(url)
    if(kind==='texture'){texture.wrapS=texture.wrapT=T.RepeatWrapping;texture.repeat.set(4,4)}
    const plane=new T.Mesh(new T.PlaneGeometry(2,2),new T.MeshBasicMaterial({map:texture}))
    group.add(plane)
  }else if(kind==='video'){
    const video=document.createElement('video')
    video.src=url;video.loop=true;video.muted=true
    await video.play()
    const plane=new T.Mesh(new T.PlaneGeometry(2,2),new T.MeshBasicMaterial({map:new T.VideoTexture(video)}))
    group.add(plane)
  }else if(kind==='model'){
    const gltf=await new GLTFLoader().loadAsync(url)
    group.add(gltf.scene)
  }else if(kind==='text'){
    const text2d=new T.CanvasTexture(document.createElement('canvas'))
    const ctx=text2d.image.getContext('2d')
    ctx.fillStyle='#141210';ctx.fillRect(0,0,text2d.image.width,text2d.image.height)
    ctx.fillStyle='#f9f4ef';ctx.font='12px monospace'
    new TextDecoder().decode(new Uint8Array(buffer)).split('\n').slice(0,40).forEach((line,i)=>ctx.fillText(line.slice(0,90),8,16+i*14))
    const plane=new T.Mesh(new T.PlaneGeometry(2,2),new T.MeshBasicMaterial({map:text2d}))
    group.add(plane)
  }
  scene.add(group)
}
async function refreshPicked(){
  const status=await fetch(base+'/api/vis',{headers:{authorization:'Bearer '+token}}).then(r=>r.ok?r.json():{})
  for(const kind of ['image','video','model','texture','text'])if(status[kind])drawPicked(kind).catch(()=>{})
}
// The mouth indicator: it opens with the separated voice, so the VIS shows
// audio the TUI cannot.
const mouth=new T.Mesh(new T.SphereGeometry(.12,16,12),new T.MeshBasicMaterial({color:0xff5566}))
mouth.position.set(0,1.2,.4)
scene.add(mouth)
// The SO(3) frame: an axes tripod and a cube the TUI rotates. The TUI
// describes it as an axis, an angle, a quaternion and a matrix.
const frame=new T.Group()
frame.position.set(0,-2,2)
scene.add(frame)
frame.add(new T.AxesHelper(1))
const frameCube=new T.Mesh(new T.BoxGeometry(.4,.4,.4),new T.MeshStandardMaterial({color:0xffd166}))
frame.add(frameCube)
let rotationQuat=[0,0,0,1]
const multiplyQuat=(a,b)=>[
  a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
  a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
  a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
  a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]
]
function showRotation(){
  term.textContent=`SO(3) rotation of the VIS frame\n${describeRotation(rotationQuat)}\n\nKeys: x rotate about X, y about Y, z about Z (15°, Shift for 1°). q back.\n`
  frame.quaternion.set(rotationQuat[0],rotationQuat[1],rotationQuat[2],rotationQuat[3])
}
const wave=document.querySelector('#wave')
const waveCtx=wave.getContext('2d')
function drawWaveform(peaks){
  const {width,height}=wave
  waveCtx.fillStyle='#141210'
  waveCtx.fillRect(0,0,width,height)
  waveCtx.fillStyle='#33d9ff'
  const step=width/peaks.length
  peaks.forEach((peak,i)=>waveCtx.fillRect(i*step,height/2-peak*height/2,Math.max(1,step-1),peak*height))
}
async function playSeparated(bytes){
  const audio=new AudioContext()
  const buffer=audio.createBuffer(2,bytes.byteLength/4,44100)
  const data=new Int16Array(bytes)
  for(let channel=0;channel<2;channel++)for(let i=0;i<buffer.length;i++)buffer.getChannelData(channel)[i]=data[i*2+channel]/32768
  const source=audio.createBufferSource()
  source.buffer=buffer
  const analyser=audio.createAnalyser()
  analyser.fftSize=256
  source.connect(analyser)
  analyser.connect(audio.destination)
  drawWaveform(waveformPeaks(bytes,Math.max(1,Math.floor(wave.width))))
  source.start()
  const tick=()=>{
    if(source.state!=='running')return
    const samples=new Uint8Array(analyser.fftSize)
    analyser.getByteTimeDomainData(samples)
    let sum=0
    for(const sample of samples)sum+=Math.abs(sample-128)/128
    mouth.scale.setScalar(1+sum/samples.length*3)
    requestAnimationFrame(tick)
  }
  requestAnimationFrame(tick)
  source.onended=()=>{mouth.scale.setScalar(1)}
}
async function pickAudio(file){
  const context=new AudioContext()
  const decoded=await context.decodeAudioData(await file.arrayBuffer())
  const channels=[decoded.getChannelData(0),decoded.getChannelData(1)??decoded.getChannelData(0)]
  const res=await fetch(base+'/api/voice/separate',{method:'POST',headers:{'content-type':'application/octet-stream',authorization:'Bearer '+token},body:toStereoPcm16(channels,decoded.sampleRate)})
  if(!res.ok)throw Error('voice separation answered '+res.status)
  await playSeparated(await res.arrayBuffer())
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
  const t=(performance.now()/3000)%1
  for(const child of scheduleGroup.children){
    if(child.isMesh&&child.userData.start!==undefined){
      const {start,end,curve,max,zoneX}=child.userData
      child.position.set(zoneX+(t*32-16)*.15,4+scheduleValue(start,end,curve,t)/max*1.5,.3*Math.sin(t*Math.PI))
    }
  }
  renderer.render(scene,camera)
})()
// --- TUI: the terminal half. ---
const term=document.querySelector('#term')
let fields=[],cursor=0,inRotation=false,inFabric=false,fabricBuffer='',fabricEntities=[]
const step=field=>field.integer?1:Math.max(.01,(field.max-field.min)/100)
const show=()=>{
  term.textContent=''
  term.append('Anime Atelier TUI — intern strings. j/k move, +/− slider, ←/→ category, i image, v video, m model, x texture, d document, a audio (VIS plays it), f fabric, r rotate frame, Enter type, p preview.\n')
  let lastTab=null
  fields.forEach((field,i)=>{
    const tab=tabOf(field.label)
    if(tab!==lastTab){lastTab=tab;term.append(`\n${tab}\n`)}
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
  fields.sort((a,b)=>TABS.indexOf(tabOf(a.label))-TABS.indexOf(tabOf(b.label)))
  draw(fields)
  drawSchedules(fields)
  show()
}
async function startupInstructions(){
  try{
    const response=await fetch('/companion/manifest.json',{cache:'no-store',redirect:'error',signal:AbortSignal.timeout(5000)})
    if(!response.ok)throw Error('manifest '+response.status)
    const platform=/mac/i.test(navigator.userAgentData?.platform||navigator.platform)?'macos':/win/i.test(navigator.userAgentData?.platform||navigator.platform)?'windows':'linux'
    const built=companionCommand(await response.json(),location.origin,platform)
    return installInstructions({terminal:built.terminal,command:built.command},location.origin)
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
async function pickKind(kind,file){
  const res=await fetch(base+'/api/vis/picked',{method:'POST',headers:{'content-type':file.type,authorization:'Bearer '+token,'x-vis-kind':kind,'x-vis-name':file.name},body:await file.arrayBuffer()})
  append(res.ok?`picked ${file.name} (${kind}) — shown in the VIS\n`:`pick failed: ${res.status}\n`)
  if(res.ok)drawPicked(kind).catch(()=>{})
}
const fileInput=document.querySelector('#pick')
fileInput.addEventListener('change',async()=>{if(fileInput.files[0])pickKind('image',fileInput.files[0])})
for(const [id,kind] of [['#video-pick','video'],['#model-pick','model'],['#texture-pick','texture'],['#doc-pick','text']]){
  document.querySelector(id).addEventListener('change',async e=>{if(e.target.files[0])pickKind(kind,e.target.files[0])})
}
document.querySelector('#audio-pick').addEventListener('change',async e=>{
  const file=e.target.files[0]
  if(!file)return
  try{await pickAudio(file);append('audio separated — playing in the VIS\n')}catch(err){append('audio failed: '+err.message+'\n')}
  show()
})
// --- Fabric mode: AutoCAD-style vector drawing for clothing patterns.
// The VIS draws every entity on the pattern plane, in centimetres.
const fabricGroup=new T.Group()
fabricGroup.position.set(0,0,2)
scene.add(fabricGroup)
function drawFabric(entities){
  while(fabricGroup.children.length)fabricGroup.children.pop().removeFromParent()
  const pointsOf=e=>{
    if(e.type==='line')return [e.p1,e.p2]
    if(e.type==='circle'||e.type==='arc'){
      const pts=[]
      const from=e.type==='circle'?0:e.start, to=e.type==='circle'?360:e.end
      for(let a=from;a<=to;a+=5)pts.push({x:e.center.x+Math.cos(a*Math.PI/180)*e.r,y:e.center.y+Math.sin(a*Math.PI/180)*e.r})
      return pts
    }
    if(e.type==='spline')return catmullRom(e.points,8)
    return e.points
  }
  for(const e of entities){
    const pts=pointsOf(e)
    const verts=pts.map(p=>new T.Vector3(p.x*.1,p.y*.1,0))
    const geo=new T.BufferGeometry().setFromPoints(verts)
    fabricGroup.add(new T.Line(geo,new T.LineBasicMaterial({color:0xffd166})))
  }
}
async function postFabric(payload){
  const res=await fetch(base+'/api/fabric',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify(payload)})
  if(!res.ok)throw Error('fabric answered '+res.status)
  fabricEntities=(await res.json()).entities
  drawFabric(fabricEntities)
}
const nums=s=>s.trim().split(/\s+/).map(Number)
async function runFabricCommand(cmd){
  const [op,...rest]=cmd.trim().split(/\s+/)
  const args=nums(rest.join(' '))
  try{
    if(op==='Q'||op==='q'){inFabric=false;show();return}
    if(op==='L'){await postFabric({action:'add',entity:line({x:args[0],y:args[1]},{x:args[2],y:args[3]})})}
    else if(op==='C'){await postFabric({action:'add',entity:circle({x:args[0],y:args[1]},args[2])})}
    else if(op==='A'){await postFabric({action:'add',entity:arc({x:args[0],y:args[1]},args[2],args[3],args[4])})}
    else if(op==='PL'||op==='S'){const pts=[];for(let i=0;i+1<args.length;i+=2)pts.push({x:args[i],y:args[i+1]});await postFabric({action:'add',entity:op==='PL'?polyline(pts):spline(pts)})}
    else if(op==='OF'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=offset(fabricEntities.at(-1),args[0]);await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='TR'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=trim(fabricEntities.at(-1),{x:args[0],y:args[1]});await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='F'&&fabricEntities.length>=2){const f=fillet(fabricEntities.at(-2),fabricEntities.at(-1),args[0]);fabricEntities=fabricEntities.slice(0,-2).concat(f);await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='MI'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=mirror(fabricEntities.at(-1),args[0]||'x');await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='SC'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=scale(fabricEntities.at(-1),args[0]);await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='R'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=rotate(fabricEntities.at(-1),args[0]);await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='M'&&fabricEntities.length){fabricEntities[fabricEntities.length-1]=move(fabricEntities.at(-1),args[0],args[1]);await postFabric({action:'replace',entities:fabricEntities})}
    else if(op==='LS'){term.textContent=fabricEntities.map((e,i)=>`${i+1} ${e.type}${e.name?' '+e.name:''} len ${Math.round(length(e)*100)/100}cm`).join('\n')||'no entities\n'}
    else if(op==='CLR'){await postFabric({action:'clear'})}
    else if(op==='X'&&fabricEntities.length>=2){const hit=intersect(fabricEntities.at(-2),fabricEntities.at(-1));term.textContent=hit?`intersection at ${hit.x}, ${hit.y}\n`:'no intersection\n'}
    else term.textContent=`unknown: ${cmd}\n`
  }catch(err){term.textContent='error: '+err.message+'\n'}
  if(inFabric)showFabric()
}
function showFabric(){
  term.textContent=`Fabric — AutoCAD style. Commands: L x1 y1 x2 y2, C cx cy r, A cx cy r start end, PL x y ..., S x y ..., OF d, TR x y, F r, MI x|y, SC s, R deg, M dx dy, LS, X, CLR, Q\n\n${fabricEntities.length} entities. Command: ${fabricBuffer}█\n`
}
addEventListener('keydown',async e=>{
  if(inFabric){
    if(e.key==='Enter'){const cmd=fabricBuffer;fabricBuffer='';await runFabricCommand(cmd);return}
    if(e.key==='Backspace'){fabricBuffer=fabricBuffer.slice(0,-1);showFabric();return}
    if(e.key==='Escape'){inFabric=false;show();return}
    if(e.key.length===1){fabricBuffer+=e.key;showFabric()}
    return
  }
  if(inRotation){
    if(e.key==='q'){inRotation=false;show();return}
    const axis={x:[1,0,0],y:[0,1,0],z:[0,0,1]}[e.key.toLowerCase()]
    if(axis){rotationQuat=multiplyQuat(axisAngleToQuaternion(axis,e.shiftKey?1:15),rotationQuat);showRotation()}
    return
  }
  if(e.key==='f'){inFabric=true;showFabric();return}
  if(e.key==='r'){inRotation=true;showRotation();return}
  const field=fields[cursor]
  if(e.key==='j'||e.key==='ArrowDown'){cursor=Math.min(fields.length-1,cursor+1);show();return}
  if(e.key==='k'||e.key==='ArrowUp'){cursor=Math.max(0,cursor-1);show();return}
  if(e.key==='i'){fileInput.click();return}
  if(e.key==='v'){document.querySelector('#video-pick').click();return}
  if(e.key==='m'){document.querySelector('#model-pick').click();return}
  if(e.key==='x'){document.querySelector('#texture-pick').click();return}
  if(e.key==='d'){document.querySelector('#doc-pick').click();return}
  if(e.key==='a'){document.querySelector('#audio-pick').click();return}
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
setInterval(()=>{refresh().catch(()=>{});refreshPicked().catch(()=>{});fetch(base+'/api/fabric',{headers:{authorization:'Bearer '+token}}).then(r=>r.ok?r.json():null).then(d=>{if(d){fabricEntities=d.entities;drawFabric(fabricEntities)}}).catch(()=>{})},2000)
await start()
resize()
