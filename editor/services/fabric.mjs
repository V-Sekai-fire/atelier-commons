// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fabric pattern entities for the clothing tab: the TUI draws them with
// AutoCAD-style commands and the VIS draws them on the pattern plane.
// In memory only; a restart forgets every entity.
const validType=e=>e&&typeof e.type==='string'&&['line','circle','arc','polyline','spline'].includes(e.type)
export const fabricService={
  configureServer({middlewares}){
    let entities=[]
    middlewares.use('/api/fabric',async(req,res)=>{
      res.setHeader('Cache-Control','no-store')
      const reply=(code,value)=>{res.setHeader('Content-Type','application/json');res.statusCode=code;res.end(JSON.stringify(value))}
      try{
        if(req.method==='GET')return reply(200,{entities})
        if(req.method==='POST'){
          let body='';for await(const chunk of req)body+=chunk
          const input=JSON.parse(body||'{}')
          if(input.action==='clear'){entities=[];return reply(200,{entities})}
          if(input.action==='replace'&&Array.isArray(input.entities)&&input.entities.every(validType)){entities=input.entities;return reply(200,{entities})}
          if(input.action==='add'&&validType(input.entity)){entities.push(input.entity);return reply(200,{entities})}
          return reply(400,{error:'Use action add, replace or clear, with valid fabric entities.'})
        }
        return reply(405,{error:'Unsupported method.'})
      }catch(error){
        return reply(400,{error:error.message})
      }
    })
  }
}
