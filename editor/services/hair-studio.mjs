// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {homedir} from 'node:os'
import {join} from 'node:path'
import {mkdir,readFile,writeFile,rename} from 'node:fs/promises'
import {createHash} from 'node:crypto'
import {turnaround} from '../scripts/hair-studio/turnaround.mjs'
import {safeHairService} from './safe-hair.mjs'
import {sharedLocalImage} from './local-image.mjs'

const hash=x=>createHash('sha256').update(x).digest('hex')
const missing='The local image model is not installed. Update Anime Atelier Companion on a computer with an NVIDIA GPU.'
const checked=x=>{
  const m=typeof x==='string'&&x.match(/^data:image\/(png|jpeg);base64,([\w+/=]+)$/)
  if(!m||m[2].length>26e6)throw Error('Choose a PNG or JPEG under 19 MB.')
  return x
}
// `local` is the image model on this computer. Every design is made there, and nothing is sent out.
export function createService(dir,local){
  const pending=new Map()
  async function concept({prompt,variant,reference,key,view='front',portrait=false}){
    if(!prompt?.trim()||prompt.length>1200||!Number.isInteger(variant)||variant<0||variant>3)throw Error('Invalid design request')
    const directions=['Match the description closely.','Explore the sweep of the fringe.','Explore the crown volume and outline.','Explore the layering of the ends.']
    const images=reference?[checked(reference)]:[]
    let text='Design a single realistic wearable wig. '+prompt+'. '+directions[variant]+' Preserve every explicit constraint. '+(reference?'Use the reference hairstyle as a starting point. ':'')+'Isolated wig only on an invisible head form. Front view, natural broad studio light, distinct locks, transparent background, full silhouette, square crop with margins. Absolutely no person, skin, face, ears, stand, neck, text, accessories or contact sheet.'
    if(portrait){
      text=[
        'Make one square photorealistic studio portrait of a fictional adult. Single centered front view, level head, shoulders square, neutral expression, camera at eye level.',
        'Keep both eyes, nose, mouth and chin clearly visible. Frame the whole hairstyle, from the crown to every tip, with clean margins around it. Include the shoulders and enough torso for the full hair length.',
        'Soft even daylight, fine strand detail, distinct locks. Use a plain background and shirt that contrast with the ends of the hair. No mannequin, wig stand, hat, text, accessories, collage or additional views.',
        reference?'Use the reference for the hairstyle only. Preserve the cut, texture, color and part except where the requested changes say otherwise.':'',
        'Hairstyle request: '+prompt,
        directions[variant]+' Preserve explicit hairstyle constraints.'
      ].filter(Boolean).join(' ')
    }else if(key){
      const plan=turnaround({style:prompt,key,views:view==='front'?['front']:['front',view]})
      if(!reference&&view!=='front')throw Error('Choose a front first.')
      const blank=await readFile(new URL('../public/hair-bust/'+key+'-'+view+'.png',import.meta.url))
      images.push('data:image/png;base64,'+blank.toString('base64'))
      text=(reference&&view==='front'?'Image 1 is the style reference. Use image 2 for the blank bust. ':'')+
        plan.prompts.at(-1).prompt+(view==='front'?' '+directions[variant]+' Preserve every explicit constraint.':'')
    }
    const {image}=await local.generate({prompt:text,images,width:1024,height:1024,seed:Math.floor(Math.random()*2**31)})
    return {image}
  }
  async function submit(kind,input){
    if(kind!=='concept')throw Error('Unknown hair request')
    // Say so before an operation ID is reserved: a missing model is not a failed design.
    if(!local.ready())throw Error(missing)
    if(!/^[a-f0-9-]{36}$/.test(input.requestId))throw Error('Invalid operation ID.')
    const id=hash(kind+JSON.stringify(input))
    if(pending.has(id))return pending.get(id)
    const job=(async()=>{
      await mkdir(dir,{recursive:true,mode:0o700})
      const file=join(dir,id+'.json')
      try{await writeFile(file,'{}',{flag:'wx',mode:0o600})}
      catch(e){
        if(e.code!=='EEXIST')throw e
        const record=JSON.parse(await readFile(file,'utf8'))
        if(record.image)return record
        throw Error('The previous attempt at this design did not finish. Generate it again.')
      }
      const record=await concept(input)
      await writeFile(file+'.tmp',JSON.stringify(record),{mode:0o600})
      await rename(file+'.tmp',file)
      return record
    })()
    pending.set(id,job)
    try{return await job}finally{pending.delete(id)}
  }
  return {submit,get status(){
    return {concept:local.ready(),mannequin:'P2-20260801'}
  }}
}
function setup(server){
  const local=sharedLocalImage({log:server.config?.logger??console})
  const service=createService(join(homedir(),'.forma','hair-jobs'),local)
  server.httpServer?.once('close',local.close)
  const safe=safeHairService()
  // A closed panel can resume its job. A stopped Companion releases its workers.
  server.httpServer?.once('close',safe.close)
  server.middlewares.use('/api/forma-hair',async(req,res)=>{
    res.setHeader('Cache-Control','no-store')
    res.setHeader('Content-Type','application/json')
    try{
      if(!/^(127\.0\.0\.1|localhost)(:\d+)?$/.test(req.headers.host)||!['127.0.0.1','::1','::ffff:127.0.0.1'].includes(req.socket.remoteAddress)||req.headers['x-forma']!=='hair'||(req.headers.origin&&new URL(req.headers.origin).host!==req.headers.host))throw Error('Local editor access only')
      if(req.method==='GET'&&req.url==='/status'){
        const safeHairSetup=safe.setupStatus
        return res.end(JSON.stringify({...service.status,safeHair:safeHairSetup.state==='ready',safeHairSetup}))
      }
      if(req.method!=='POST'||!['/concept','/safe-setup','/safe-start','/safe-poll'].includes(req.url))throw Error('Unknown hair request')
      const chunks=[]
      let size=0
      const limit=['/safe-poll','/safe-setup'].includes(req.url)?1024:27e6
      for await(const c of req){size+=c.length;if(size>limit)throw Error('Image too large.');chunks.push(c)}
      const input=JSON.parse(Buffer.concat(chunks))
      if(req.url==='/safe-setup'){
        const safeHairSetup=safe.install(input)
        return res.end(JSON.stringify({safeHair:safeHairSetup.state==='ready',safeHairSetup}))
      }
      if(req.url==='/safe-start')return res.end(JSON.stringify(await safe.start(input)))
      if(req.url==='/safe-poll'){
        const result=await safe.poll(input)
        if(!Buffer.isBuffer(result))return res.end(JSON.stringify(result))
        res.setHeader('Content-Type','application/octet-stream')
        if(Number.isFinite(result.edge))res.setHeader('X-Hair-Edge',String(result.edge))
        return res.end(result)
      }
      res.end(JSON.stringify(await service.submit('concept',input)))
    }catch(err){res.statusCode=400;res.end(JSON.stringify({error:err.message}))}
  })
}
export const hairService={name:'forma-hair',configureServer:setup,configurePreviewServer:setup,
  config(){const headers={'Cross-Origin-Opener-Policy':'same-origin','Cross-Origin-Embedder-Policy':'require-corp'}
    return {server:{headers},preview:{headers}}}}
