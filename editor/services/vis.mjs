// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The picked modalities, for the 3D VIS. The TUI cannot show a photo, a
// video, a model, a texture or a document, so the VIS shows them: POST the
// bytes here by kind, GET them back. In memory only; a restart forgets
// every pick.
const kinds={
  image:['image/png','image/jpeg','image/webp'],
  video:['video/mp4','video/webm','video/quicktime'],
  model:['model/gltf-binary','model/gltf+json'],
  texture:['image/png','image/jpeg','image/webp'],
  text:['text/plain','application/json','text/markdown']
}
export const visService={
  configureServer({middlewares}){
    const picked=new Map()
    middlewares.use('/api/vis',async(req,res)=>{
      res.setHeader('Cache-Control','no-store')
      const reply=(code,value)=>{res.setHeader('Content-Type','application/json');res.statusCode=code;res.end(JSON.stringify(value))}
      try{
        if(req.method==='GET'&&(req.url==='/'||req.url==='/status')){
          const status={}
          for(const [kind,item] of picked)status[kind]={name:item.name,bytes:item.bytes.length}
          return reply(200,status)
        }
        const match=/^\/(picked-image|picked)\/?([^/]*)?$/.exec(req.url)
        if(!match)return reply(404,{error:'Unknown VIS route.'})
        const item=picked.get(match[1]==='picked-image'?'image':match[2])
        if(req.method==='GET'){
          if(!item)return reply(404,{error:'Nothing picked for this modality yet.'})
          res.setHeader('Content-Type',item.kind)
          res.statusCode=200
          return res.end(item.bytes)
        }
        if(req.method==='POST'&&match[1]==='picked'){
          const kind=req.headers['x-vis-kind']
          if(!Object.hasOwn(kinds,kind))return reply(400,{error:'Pick an image, video, model, texture or text.'})
          if(!kinds[kind].includes(req.headers['content-type']))return reply(400,{error:'That file is not a '+kind+'.'})
          const chunks=[];let size=0
          for await(const chunk of req){
            size+=chunk.length
            if(size>32*1024*1024)throw Error('Picked file too large.')
            chunks.push(chunk)
          }
          picked.set(kind,{name:req.headers['x-vis-name']||'picked',kind:req.headers['content-type'],bytes:Buffer.concat(chunks)})
          return reply(200,{picked:true,kind,name:picked.get(kind).name,bytes:picked.get(kind).bytes.length})
        }
        if(req.method==='POST'&&match[1]==='picked-image'){
          if(!kinds.image.includes(req.headers['content-type']))return reply(400,{error:'Pick a PNG, JPEG or WebP image.'})
          const chunks=[];let size=0
          for await(const chunk of req){
            size+=chunk.length
            if(size>16*1024*1024)throw Error('Picked image too large.')
            chunks.push(chunk)
          }
          picked.set('image',{name:req.headers['x-vis-name']||'picked',kind:req.headers['content-type'],bytes:Buffer.concat(chunks)})
          return reply(200,{picked:true,name:picked.get('image').name,bytes:picked.get('image').bytes.length})
        }
        return reply(405,{error:'Unsupported method.'})
      }catch(error){
        return reply(error.message==='Picked file too large.'||error.message==='Picked image too large.'?413:400,{error:error.message})
      }
    })
  }
}
