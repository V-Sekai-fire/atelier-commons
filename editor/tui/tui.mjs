// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The editor as a text terminal interface. It pairs with the companion and
// edits the intern string category over REST: freeform strings, categories
// and numerics as sliders. The 3D preview is the Godot intern_preview scene,
// which reads the same store. No browser, no Three.js.
//   node editor/tui/tui.mjs [--list] [--set kind:key=value] [--base URL]
import readline from 'node:readline'
const args=process.argv.slice(2)
const base=args.find((a,i)=>args[i-1]==='--base')||'http://127.0.0.1:5868'
const origin='https://atelier-tui.local'
let token=''
async function call(path,method='GET',body){
  const res=await fetch(base+path,{method,headers:{origin,'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{})},
    body:body===undefined?undefined:JSON.stringify(body)})
  if(!res.ok)throw Error('Companion answered '+res.status+' for '+path)
  return res.json()
}
async function pair(){
  const reply=await call('/v1/native-pair','POST',{origin})
  if(reply.service!=='atelier-companion'||!reply.token)throw Error('Companion did not pair the TUI.')
  token=reply.token
}
async function list(){
  await pair()
  const {fields}=await call('/api/intern')
  for(const field of fields){
    const shown=field.kind==='category'?field.options.map(([k,v])=>k+'='+v).join(' | '):field.kind==='numeric'?`[${field.min}..${field.max}]`:''
    process.stdout.write(`${field.kind}\t${field.label}\t= ${JSON.stringify(field.value)} ${shown}\n`)
  }
  return fields
}
async function setField(kind,key,value){
  await pair()
  const res=await fetch(base+`/api/intern/${kind}/${encodeURIComponent(key)}`,{method:'POST',
    headers:{origin,'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify({value})})
  if(!res.ok)throw Error('Companion answered '+res.status+' for '+kind+':'+key)
  // The store is generic and echoes the posted value; the field shape
  // is a client rule, so reconstruct it here.
  return {kind,label:key,value}
}
async function pick(path,override){
  const data=await import('node:fs/promises').then(m=>m.readFile(path))
  const ext=path.split('.').pop().toLowerCase()
  const kind=override??({png:'image',jpg:'image',jpeg:'image',webp:'image',mp4:'video',webm:'video',mov:'video',glb:'model',gltf:'model',txt:'text',json:'text',md:'text'}[ext]||'image')
  const contentType=kind==='model'?(ext==='gltf'?'model/gltf+json':'model/gltf-binary'):kind==='text'?(ext==='json'?'application/json':ext==='md'?'text/markdown':'text/plain'):ext==='webp'?'image/webp':ext==='jpeg'?'image/jpeg':ext==='mp4'?'video/mp4':ext==='webm'?'video/webm':ext==='mov'?'video/quicktime':'image/png'
  const res=await fetch(base+'/api/vis/picked',{method:'POST',headers:{origin,'content-type':contentType,authorization:'Bearer '+token,'x-vis-kind':kind,'x-vis-name':path.split('/').pop()},body:data})
  if(!res.ok)throw Error('Companion answered '+res.status+' for the picked '+kind)
  return res.json()
}
const pickArg=args.find((a,i)=>args[i-1]==='--pick')
if(pickArg){
  const override=args.find(a=>a.startsWith('--kind='))?.slice(7)
  await pair()
  const reply=await pick(pickArg,override)
  process.stdout.write(`picked ${reply.name} (${reply.kind}, ${reply.bytes} bytes) — shown in the VIS\n`)
  process.exit(0)
}
const setArg=args.find(a=>a.startsWith('--set='))
if(setArg){
  const match=/^--set=([^:]+):([^=]+)=(.*)$/s.exec(setArg)
  if(!match)throw Error('Use --set kind:key=value')
  const field=await setField(match[1],match[2],JSON.parse(match[3]))
  process.stdout.write(`${field.kind} ${field.label} = ${JSON.stringify(field.value)}\n`)
  process.exit(0)
}
if(args.includes('--list')){await list();process.exit(0)}
// Interactive: raw key input, one field per row. r enters SO(3) mode:
// x, y, z rotate by 15 degrees (Shift by 1), q back. The rotation is
// described as an axis and angle, a quaternion, and a 3x3 matrix.
import {axisAngleToQuaternion,describeRotation} from '../src/tui/so3.mjs'
await pair()
let fields=(await call('/api/intern')).fields
let cursor=0,inRotation=false,rotationQuat=[0,0,0,1]
const multiplyQuat=(a,b)=>[
  a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
  a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
  a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
  a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]
]
const showRotation=()=>{
  process.stdout.write('\x1b[2J\x1b[H')
  process.stdout.write('SO(3) rotation\n'+describeRotation(rotationQuat)+'\n\nKeys: x rotate about X, y about Y, z about Z (15°, Shift for 1°). q back.\n')
}
const step=field=>field.integer?1:Math.max(.01,(field.max-field.min)/100)
const show=()=>{
  process.stdout.write('\x1b[2J\x1b[H')
  process.stdout.write('Anime Atelier TUI — intern strings. j/k move, +/− slider, ←/→ category, i image, v video, m model, x texture, d document, a audio (VIS plays it), r rotate frame, Enter type, p preview, q quit.\n')
  fields.forEach((field,i)=>{
    const marker=i===cursor?'▶':' '
    const shown=field.kind==='category'?field.options.map(([k,v])=>k===String(field.value)?'['+v+']':v).join(' '):
      field.kind==='numeric'?`${field.value} [${field.min}..${field.max}]`:JSON.stringify(field.value)
    process.stdout.write(`${marker} ${field.kind.padEnd(8)} ${field.label.padEnd(28)} ${shown}\n`)
  })
}
show()
const input=process.stdin
input.setRawMode(true)
input.resume()
input.on('data',async chunk=>{
  const key=chunk.toString()
  if(inRotation){
    if(key==='q'){inRotation=false;show();return}
    const axis={X:[1,0,0],Y:[0,1,0],Z:[0,0,1]}[key]
    if(axis){rotationQuat=multiplyQuat(axisAngleToQuaternion(axis,key===key.toUpperCase()?1:15),rotationQuat);showRotation()}
    return
  }
  if(key==='r'){inRotation=true;showRotation();return}
  const field=fields[cursor]
  if(key==='q'||key===''){input.setRawMode(false);process.exit(0)}
  if(key==='j'||key==='\x1b[B'){cursor=Math.min(fields.length-1,cursor+1);show();return}
  if(key==='k'||key==='\x1b[A'){cursor=Math.max(0,cursor-1);show();return}
  if(key==='p'){
    const status=await call('/v1/status?feature=scene')
    process.stdout.write('Preview (Godot intern_preview): '+(status.capabilities?.scene?.available?'available':'not available')+'\n')
    show();return
  }
  if(field?.kind==='numeric'&&(key==='+'||key==='-'||key==='\x1b[C'||key==='\x1b[D')){
    const next=Math.round((field.value+(key==='+'||key==='\x1b[C'?step(field):-step(field)))*10000)/10000
    try{fields[cursor]=await setField(field.kind,field.label,next)}catch{process.stdout.write('Rejected: '+next+'\n')}
    show();return
  }
  if(field?.kind==='category'&&(key==='\x1b[C'||key==='\x1b[D')){
    const index=field.options.findIndex(([k])=>String(k)===String(field.value))
    const next=field.options[(index+(key==='\x1b[C'?1:-1)+field.options.length)%field.options.length][0]
    try{fields[cursor]=await setField(field.kind,field.label,next)}catch{process.stdout.write('Rejected: '+next+'\n')}
    show();return
  }
  if(key==='i'){
    input.setRawMode(false)
    const rl=readline.createInterface({input,output:process.stdout})
    rl.question('Pick an image path: ',async path=>{
      try{const reply=await pick(path.trim());process.stdout.write('picked '+reply.name+' — shown in the VIS\n')}catch(e){process.stdout.write('Pick failed: '+e.message+'\n')}
      rl.close();input.setRawMode(true);show()
    })
    return
  }
  if(field?.kind==='freeform'&&key==='\r'){
    input.setRawMode(false)
    const rl=readline.createInterface({input,output:process.stdout})
    rl.question('Freeform value: ',async value=>{
      try{fields[cursor]=await setField(field.kind,field.label,value)}catch{process.stdout.write('Rejected: '+value+'\n')}
      rl.close();input.setRawMode(true);show()
    })
  }
})
