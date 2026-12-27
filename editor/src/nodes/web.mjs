// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The editor as a node graph over the RECTGTN domain: one node per
// action, wired by requires and effects. Editing a node marks its
// action pending; Execute plans the pending actions and applies them
// in dependency order through the companion REST store.
import * as T from 'three'
import {OrbitControls} from 'three/addons/controls/OrbitControls.js'
import domain from './domain.json'
import {plan} from './planner.mjs'
import {arrangeNodes} from './arranger.mjs'
import {tabOf,TABS} from '../app/custom-intern.js'
import {axisAngleToQuaternion,describeRotation} from '../tui/so3.mjs'
import {line,circle,polyline,catmullRom,offset} from '../tui/fabric.mjs'

const base='http://127.0.0.1:5868'
let token=''
async function call(path,method='GET',body,headers={}){
  const res=await fetch(base+path,{method,headers:{'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{}),...headers},body:body===undefined?undefined:JSON.stringify(body)})
  if(!res.ok)throw Error('Companion answered '+res.status+' for '+path)
  return res.json()
}
async function pair(){
  const reply=await call('/v1/native-pair','POST',{origin:location.origin})
  if(!reply.token)throw Error('Companion did not pair.')
  token=reply.token
}
// --- 3D VIS: frame gizmo and fabric plane, mirroring the same store. ---
const canvas=document.querySelector('#vis')
const renderer=new T.WebGLRenderer({canvas,antialias:true})
renderer.setPixelRatio(Math.min(devicePixelRatio,2))
const scene=new T.Scene()
scene.background=new T.Color(0x141210)
scene.add(new T.AmbientLight(0xffffff,.8))
const camera=new T.PerspectiveCamera(50,1,.1,100)
camera.position.set(4,4,6)
new OrbitControls(camera,canvas)
const frame=new T.Group()
frame.position.set(0,-1,2)
scene.add(frame)
frame.add(new T.AxesHelper(1))
frame.add(new T.Mesh(new T.BoxGeometry(.4,.4,.4),new T.MeshStandardMaterial({color:0xffd166})))
const fabricGroup=new T.Group()
fabricGroup.position.set(0,0,2)
scene.add(fabricGroup)
let rotEuler=[0,0,0]
const multiplyQuat=(a,b)=>[
  a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
  a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
  a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
  a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]
]
function applyRotation(){
  const q=rotEuler.reduce((acc,deg,i)=>multiplyQuat(axisAngleToQuaternion([[1,0,0],[0,1,0],[0,0,1]][i],deg),acc),[0,0,0,1])
  frame.quaternion.set(q[0],q[1],q[2],q[3])
}
function drawFabric(entities){
  while(fabricGroup.children.length)fabricGroup.children.pop().removeFromParent()
  for(const e of entities){
    const pts=e.type==='line'?[e.p1,e.p2]:e.type==='spline'?catmullRom(e.points,8):e.points
    fabricGroup.add(new T.Line(new T.BufferGeometry().setFromPoints(pts.map(p=>new T.Vector3(p.x*.1,p.y*.1,0))),new T.LineBasicMaterial({color:0xffd166})))
  }
}
function resize(){
  const width=canvas.clientWidth||1,height=canvas.clientHeight||1
  renderer.setSize(width,height,false)
  camera.aspect=width/height
  camera.updateProjectionMatrix()
}
addEventListener('resize',resize)
;(function animate(){requestAnimationFrame(animate);renderer.render(scene,camera)})()
// --- Node graph from the domain. ---
const graph=document.querySelector('#graph')
const wires=document.querySelector('#wires')
const statusEl=document.querySelector('#status')
const pending=new Map() // action name -> run() that applies it
const effects=new Set(['field-exists','pattern-open'])
function headerColor(title){
  if(title.startsWith('set-numeric'))return '#4da3ff'
  if(title.startsWith('set-category'))return '#f5b942'
  if(title.startsWith('set-freeform'))return '#9aa0a6'
  if(title.startsWith('draw'))return '#ff8c42'
  if(title.startsWith('rotate'))return '#c678dd'
  return '#57ff73'
}
function makeNode(title,x,y,build,record){
  const el=document.createElement('div')
  el.className='node'
  el.style.left=x+'px';el.style.top=y+'px'
  el.innerHTML=`<header><span class="dot" style="background:${headerColor(title)}"></span>${title}</header><div class="body"></div>`
  const inPort=document.createElement('div');inPort.className='port in';inPort.style.top='18px'
  const outPort=document.createElement('div');outPort.className='port out';outPort.style.top='18px'
  el.append(inPort,outPort)
  graph.append(el)
  const head=el.querySelector('header')
  head.addEventListener('pointerdown',e=>{
    const move=ev=>{
      el.style.left=(el.offsetLeft+ev.clientX-e.clientX)+'px'
      el.style.top=(el.offsetTop+ev.clientY-e.clientY)+'px'
      drawWires()
    }
    const up=()=>{removeEventListener('pointermove',move);removeEventListener('pointerup',up)}
    addEventListener('pointermove',move);addEventListener('pointerup',up)
  })
  build(el.querySelector('.body'))
  if(record){record.el=el;layoutRecords.push(record)}
  return el
}
const layoutRecords=[]
let fabricEl=null
function drawWires(){
  wires.innerHTML=''
  if(!fabricEl)return
  for(const el of graph.querySelectorAll('.node')){
    if(el===fabricEl)continue
    const x1=el.offsetLeft+el.offsetWidth,y1=el.offsetTop+18
    const x2=fabricEl.offsetLeft,y2=fabricEl.offsetTop+18
    const path=document.createElementNS('http://www.w3.org/2000/svg','path')
    path.setAttribute('d',`M${x1},${y1} C${x1+60},${y1} ${x2-60},${y2} ${x2},${y2}`)
    path.setAttribute('stroke','#4da3ff');path.setAttribute('fill','none');path.setAttribute('stroke-width','1.5');path.setAttribute('opacity','.6')
    wires.append(path)
  }
}
function fieldNode(field,x,y){
  const action=field.kind==='numeric'?'set-numeric':field.kind==='category'?'set-category':'set-freeform'
  const record={id:'field:'+field.label,action,kind:'field',tab:tabOf(field.label)}
  const el=makeNode(`${action} · ${field.label}`,x,y,body=>{
    if(field.kind==='numeric'){
      const slider=document.createElement('input');slider.type='range';slider.min=field.min;slider.max=field.max;slider.value=field.value;slider.step=field.integer?1:0.1
      const val=document.createElement('span');val.textContent=field.value
      slider.addEventListener('change',()=>{
        val.textContent=slider.value
        pending.set(action+':'+field.label,async()=>{
          await call(`/api/intern/numeric/${encodeURIComponent(field.label)}`,'POST',{value:Number(slider.value)})
          effects.add('numeric-set')
        })
      })
      body.append(slider,val)
    }else if(field.kind==='category'){
      const sel=document.createElement('select')
      for(const [k,v] of field.options){const opt=document.createElement('option');opt.value=k;opt.textContent=v;if(String(k)===String(field.value))opt.selected=true;sel.append(opt)}
      sel.addEventListener('change',()=>{
        pending.set(action+':'+field.label,async()=>{
          await call(`/api/intern/category/${encodeURIComponent(field.label)}`,'POST',{value:sel.value})
          effects.add('category-set')
        })
      })
      body.append(sel)
    }else{
      const input=document.createElement('input');input.type='text';input.value=field.value
      input.addEventListener('change',()=>{
        pending.set(action+':'+field.label,async()=>{
          await call(`/api/intern/freeform/${encodeURIComponent(field.label)}`,'POST',{value:input.value})
          effects.add('freeform-set')
        })
      })
      body.append(input)
    }
  })
  record.el=el
  return el
}
function fabricNode(x,y){
  const record={id:'fabric',action:'draw-line',kind:'fabric',tab:'Clothing'}
  const el=makeNode('draw-line · draw-circle · draw-polyline',x,y,body=>{
    const c=document.createElement('canvas');c.className='fabric-canvas';c.width=200;c.height=110
    body.append(c)
    const inputs=document.createElement('div');inputs.className='row'
    inputs.innerHTML='<input type="text" placeholder="x1 y1 x2 y2"><button>L</button><button>C</button><button>PL</button><button>OF</button>'
    body.append(inputs)
    const [input,lBtn,cBtn,pBtn,ofBtn]=inputs.children
    const redraw=async()=>{
      const data=await fetch(base+'/api/fabric',{headers:{authorization:'Bearer '+token}}).then(r=>r.ok?r.json():null)
      if(!data)return
      drawFabric(data.entities)
      const ctx=c.getContext('2d')
      ctx.fillStyle='#141210';ctx.fillRect(0,0,c.width,c.height)
      ctx.strokeStyle='#ffd166';ctx.beginPath()
      for(const e of data.entities){
        if(e.type==='line'){ctx.moveTo(e.p1.x,e.p1.y);ctx.lineTo(e.p2.x,e.p2.y)}
        if(e.type==='circle'){ctx.moveTo(e.center.x+e.r,e.center.y);ctx.arc(e.center.x,e.center.y,e.r,0,Math.PI*2)}
      }
      ctx.stroke()
    }
    const add=async(action,entity)=>{
      pending.set(action,async()=>{
        const res=await call('/api/fabric','POST',{action:'add',entity})
        effects.add('entity-added')
        redraw()
      })
    }
    lBtn.onclick=()=>{const a=input.value.trim().split(/\s+/).map(Number);if(a.length===4)add('draw-line',line({x:a[0],y:a[1]},{x:a[2],y:a[3]}))}
    cBtn.onclick=()=>{const a=input.value.trim().split(/\s+/).map(Number);if(a.length===3)add('draw-circle',circle({x:a[0],y:a[1]},a[2]))}
    pBtn.onclick=()=>{const a=input.value.trim().split(/\s+/).map(Number);const pts=[];for(let i=0;i+1<a.length;i+=2)pts.push({x:a[i],y:a[i+1]});if(pts.length>1)add('draw-polyline',polyline(pts))}
    ofBtn.onclick=()=>{const d=Number(input.value);if(d){pending.set('offset-entity',async()=>{
      const data=await fetch(base+'/api/fabric',{headers:{authorization:'Bearer '+token}}).then(r=>r.ok?r.json():null)
      if(!data?.entities?.length)return
      const entities=data.entities.slice(0,-1).concat(offset(data.entities.at(-1),d))
      await call('/api/fabric','POST',{action:'replace',entities})
      effects.add('entity-offset')
      redraw()
    })}}
    redraw()
  },record)
  return el
}
function rotNode(x,y){
  const record={id:'rotate',action:'rotate-frame',kind:'rotate',tab:'Pose'}
  return makeNode('rotate-frame',x,y,body=>{
    const readout=document.createElement('pre')
    ;['X','Y','Z'].forEach((label,i)=>{
      const row=document.createElement('div');row.className='row'
      const lab=document.createElement('label');lab.textContent=label
      const slider=document.createElement('input');slider.type='range';slider.min=-180;slider.max=180;slider.value=0
      slider.addEventListener('input',()=>{
        rotEuler[i]=Number(slider.value)
        pending.set('rotate-frame',async()=>{
          applyRotation()
          effects.add('frame-rotated')
          readout.textContent=describeRotation(rotEuler.reduce((acc,deg,j)=>multiplyQuat(axisAngleToQuaternion([[1,0,0],[0,1,0],[0,0,1]][j],deg),acc),[0,0,0,1]))
        })
        applyRotation()
      })
      row.append(lab,slider)
      body.append(row)
    })
    readout.textContent=describeRotation([0,0,0,1])
    body.append(readout)
  },record)
}
function applyLayout(){
  // Godot's GraphEditArranger: sources left of their consumers, no
  // overlap, measured node sizes. Every field node feeds the fabric
  // node; the rotate node stands alone.
  const sizes={}
  for(const record of layoutRecords)sizes[record.id]={width:record.el.offsetWidth||220,height:record.el.offsetHeight||66}
  const connections=layoutRecords.filter(r=>r.id!=='fabric').map(r=>({from:r.id,to:'fabric'}))
  const arranged=arrangeNodes({ids:layoutRecords.map(r=>r.id),sizes,connections,portY:()=>18,gapH:100,gapV:12})
  for(const record of layoutRecords){
    const pos=arranged[record.id]
    if(pos){record.el.style.left=pos.x+'px';record.el.style.top=pos.y+'px'}
  }
  drawWires()
}
async function execute(){
  const names=[...pending.keys()].map(k=>k.split(':')[0])
  const result=plan(domain,names,effects)
  if(!result.reached){statusEl.textContent='refused: '+result.refusal+' ('+result.pending.join(', ')+')';return}
  for(const step of result.steps){
    const key=[...pending.keys()].find(k=>k.split(':')[0]===step.action)
    if(key)await pending.get(key)()
    pending.delete(key)
  }
  statusEl.textContent='executed '+result.steps.length+' actions'
}
try{
  await pair()
  const fields=(await call('/api/intern')).fields
  const byTab={}
  for(const field of fields)(byTab[tabOf(field.label)] ||= []).push(field)
  for(const tab of TABS)(byTab[tab]||[]).forEach((field,i)=>fieldNode(field,TABS.indexOf(tab)*250+20,i*54+20))
  fabricEl=fabricNode(20,620)
  rotNode(320,620)
  applyLayout()
  document.querySelector('#execute').addEventListener('click',execute)
  document.querySelector('#layout').addEventListener('click',applyLayout)
  statusEl.textContent='paired · edit nodes, then Execute'
  setInterval(async()=>{
    try{
      const data=await fetch(base+'/api/fabric',{headers:{authorization:'Bearer '+token}}).then(r=>r.ok?r.json():null)
      if(data)drawFabric(data.entities)
    }catch{}
  },2000)
  resize()
}catch(error){
  statusEl.textContent='Companion not reachable: '+error.message
}
