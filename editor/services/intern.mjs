// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The intern string category as a REST service: freeform strings, categories
// and numerics, validated by the pure core in src/app/custom-intern.js.
// The Three.js editor and the Godot client call the same routes.
// Values mirror the solver defaults in src/conform/custom/config.js; the
// DOM datasource in src/app/custom-intern-dom.js remains the editor's own.
import {freeform,category,numeric,isNumericValue,isCategoryValue} from '../src/app/custom-intern.js'

const curves=[['0','Fixed'],['1','Linear'],['2','Quadratic'],['3','Log']]
const scheduleKeys=['icp','icpTol','normalCompat','keypoint','regGlobal','regLocal','regProportions','regPose']
const faceScheduleKeys=['icp','icpTol','normalCompat','keypoint','modelRegularization','patchSmoothness']
const cameraScheduleKeys=['joint2D','landmark2D']
const seeds={
  body:{iterations:13,icp:70,icpEnd:70,icpTol:50,icpTolEnd:50,normalCompat:.8,normalCompatEnd:.8,keypoint:1,keypointEnd:1,
    regGlobal:.682,regGlobalEnd:.682,regLocal:1,regLocalEnd:1,regProportions:1,regProportionsEnd:1,regPose:2,regPoseEnd:.5,
    joint2D:0,joint2DEnd:0,landmark2D:.557,landmark2DEnd:0,poseChain:2,seamIterations:3,seamLaplacian:1.5,seamRings:12},
  face:{iterations:7,icp:30,icpEnd:30,icpTol:30,icpTolEnd:30,normalCompat:.8,normalCompatEnd:.8,keypoint:10,keypointEnd:10,
    modelRegularization:10,modelRegularizationEnd:10,patchSmoothness:1,patchSmoothnessEnd:1,lmDamping:.01,landmark2D:.2,landmark2DEnd:0},
  refinement:{iterations:5,vertexWeight:.5,keypoint:0,laplacian:.8,strain:.135,bending:0,vertexReg:.003,icpTol:5.95,landmark2D:0}
}
function catalog(){
  const fields=[freeform('note','')]
  for(const key of [...new Set([...scheduleKeys,...faceScheduleKeys,...cameraScheduleKeys])])
    fields.push(category(key+'Curve',curves,'0'))
  for(const [group,values] of Object.entries(seeds))
    for(const [key,value] of Object.entries(values)){
      const max=key==='iterations'||key==='seamIterations'||key==='seamRings'||key==='poseChain'?100:
        key==='normalCompat'?1:key==='seamLaplacian'?2:10000
      fields.push(numeric(group+':'+key,value,{max,integer:/^(iterations|seamIterations|seamRings|poseChain)$/.test(key)}))
    }
  return fields
}
function json(res,code,value){
  res.setHeader('Content-Type','application/json')
  res.statusCode=code
  res.end(JSON.stringify(value))
}
export const internService={
  configureServer({middlewares}){
    const fields=new Map()
    for(const field of catalog())fields.set(field.kind+'/'+field.label,field)
    middlewares.use('/api/intern',async(req,res)=>{
      res.setHeader('Cache-Control','no-store')
      const read=()=>new Promise((resolve,reject)=>{
        const chunks=[];let size=0
        req.on('data',chunk=>{size+=chunk.length;if(size>64*1024)return reject(Error('Intern body too large.'));chunks.push(chunk)})
        req.on('end',()=>resolve(Buffer.concat(chunks).toString('utf8')))
        req.on('error',reject)
      })
      try{
        if(req.method==='GET'&&req.url==='/'){
          return json(res,200,{fields:[...fields.values()]})
        }
        if(req.method==='POST'&&req.url==='/project'){
          const {detail}=JSON.parse(await read())
          const loaded=[]
          const walk=(node,prefix)=>{
            for(const [key,value] of Object.entries(node)){
              const label=prefix?prefix+':'+key:key
              if(typeof value==='number'&&Number.isFinite(value)){
                const field=numeric(label,value,{min:Math.min(-100,value-50),max:Math.max(100,value+50),integer:Number.isInteger(value)})
                fields.set('numeric/'+label,field)
                loaded.push(label)
              }else if(value&&typeof value==='object')walk(value,label)
            }
          }
          walk(detail,'')
          return json(res,200,{loaded})
        }
        const match=/^\/(freeform|category|numeric)\/([^/]+)$/.exec(req.url)
        if(!match)return json(res,404,{error:'Unknown intern route.'})
        const field=fields.get(match[1]+'/'+match[2])
        if(!field)return json(res,404,{error:'Unknown intern field.'})
        if(req.method==='GET')return json(res,200,field)
        if(req.method!=='POST')return json(res,405,{error:'Unsupported method.'})
        if(!/^application\/json(?:;|$)/i.test(req.headers['content-type']||''))
          return json(res,400,{error:'Expected application/json.'})
        const body=JSON.parse(await read())
        if(!body||typeof body!=='object'||!('value' in body))return json(res,400,{error:'Expected a value.'})
        const ok=field.kind==='freeform'?typeof body.value==='string':
          field.kind==='category'?isCategoryValue(field,body.value):isNumericValue(field,body.value)
        if(!ok)return json(res,400,{error:'Value does not fit '+field.kind+'.'})
        field.value=body.value
        return json(res,200,field)
      }catch(error){
        return json(res,error.message==='Intern body too large.'?413:400,{error:error.message})
      }
    })
  }
}
