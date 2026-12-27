// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The picked image, for the 3D VIS. The TUI cannot show a photo, so the
// VIS shows it: POST the bytes here, GET them back. In memory only; a
// restart forgets the pick.
const kinds=new Set(['image/png','image/jpeg','image/webp'])
export const visService={
  configureServer({middlewares}){
    let picked=null
    middlewares.use('/api/vis',async(req,res)=>{
      res.setHeader('Cache-Control','no-store')
      const reply=(code,value)=>{res.setHeader('Content-Type','application/json');res.statusCode=code;res.end(JSON.stringify(value))}
      try{
        if(req.method==='GET'&&(req.url==='/'||req.url==='/status')){
          return reply(200,{picked:!!picked,name:picked?.name??null,bytes:picked?.bytes.length??0})
        }
        if(req.method==='GET'&&req.url==='/picked-image'){
          if(!picked)return reply(404,{error:'No image picked yet.'})
          res.setHeader('Content-Type',picked.kind)
          res.statusCode=200
          return res.end(picked.bytes)
        }
        if(req.method==='POST'&&req.url==='/picked-image'){
          const kind=req.headers['content-type']
          if(!kinds.has(kind))return reply(400,{error:'Pick a PNG, JPEG or WebP image.'})
          const chunks=[];let size=0
          for await(const chunk of req){
            size+=chunk.length
            if(size>16*1024*1024)throw Error('Picked image too large.')
            chunks.push(chunk)
          }
          picked={name:req.headers['x-vis-name']||'picked',kind,bytes:Buffer.concat(chunks)}
          return reply(200,{picked:true,name:picked.name,bytes:picked.bytes.length})
        }
        return reply(405,{error:'Unsupported method.'})
      }catch(error){
        return reply(error.message==='Picked image too large.'?413:400,{error:error.message})
      }
    })
  }
}
