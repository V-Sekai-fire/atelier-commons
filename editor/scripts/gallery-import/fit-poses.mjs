// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fit poses from landmark readings and outlines, and transfer them to the Atelier body.
//   node scripts/gallery-import/fit-poses.mjs <work folder> <output.json> [--jobs n] [pose ids or prefixes]
// The work folder holds report/marks.json, report/outlines.json, report/rig.json, the MHR
// package path in mhr.txt and tools/rotation-star.wasm.
import {readFileSync,writeFileSync} from 'node:fs'
import {Worker,isMainThread,parentPort,workerData} from 'node:worker_threads'
import {fileURLToPath} from 'node:url'
import {availableParallelism} from 'node:os'
import {nearness,consensus,toJoints,level,pictureError,reproportion} from './fuse-views.mjs'
import {fitPose,skeleton} from './pose-fit.mjs'
import {settle,restKind} from './settle.mjs'
import {fitSilhouette,mhrModel,outline} from './mhr-fit.mjs'
import {rotationStar} from './rotation-star.mjs'

const views=['front','diag','side','high','low'],json=f=>JSON.parse(readFileSync(f))
if(isMainThread){
  const [work,out,...rest]=process.argv.slice(2),j=rest.indexOf('--jobs'),jobs=j<0?Math.max(1,availableParallelism()-3):Number(rest.splice(j,2)[1])
  const ids=[...new Set(Object.keys(json(work+'/report/marks.json')).map(k=>k.match(/^(.*_P\d+)/)[1]))].filter(id=>!id.startsWith('pair')&&(!rest.length||rest.some(r=>id===r||r.endsWith('*')&&id.startsWith(r.slice(0,-1)))))
  const started=Date.now(),result={},queue=ids.slice()
  await Promise.all(Array.from({length:Math.min(jobs,ids.length)},()=>new Promise((done,fail)=>{
    const w=new Worker(fileURLToPath(import.meta.url),{workerData:{work}})
    const next=()=>{const id=queue.shift();if(id)w.postMessage(id);else{w.terminate();done()}}
    w.on('message',m=>{if(m.id)result[m.id]=m.row;next()});w.on('error',fail)
  })))
  writeFileSync(out,JSON.stringify(Object.fromEntries(ids.filter(id=>result[id]).map(id=>[id,result[id]]))))
  const med=a=>a.sort((x,y)=>x-y)[a.length>>1]
  console.log(ids.length+' poses in '+((Date.now()-started)/1000).toFixed(0)+' s')
  for(const line of ['full_single','full_sexy','upper']){
    const rows=ids.filter(i=>i.startsWith(line)&&result[i]).map(i=>result[i])
    if(rows.length)console.log(line,rows.length,'outline gap, mean of the views: median '+med(rows.map(r=>r.gap)).toFixed(2)+'%','worst edge '+med(rows.map(r=>r.edge)).toFixed(1)+'%','| worst joint '+med(rows.map(r=>r.bar.worst?.percent??99)).toFixed(1)+'%','mean joint '+med(rows.map(r=>r.bar.mean)).toFixed(1)+'%','edge under 4%: '+rows.filter(r=>r.edge<4).length)
  }
}else{
  const {work}=workerData,star=await rotationStar(work+'/tools/rotation-star.wasm')
  const marks=json(work+'/report/marks.json'),outlines=json(work+'/report/outlines.json'),depths=json(work+'/report/depths.json'),bones=skeleton(json(work+'/report/rig.json'))
  const poses=new Map(json(work+'/cache/pose-zh.json').map(p=>[p.id.replace(/_[a-z]+$/,''),p]))
  const {loadBody}=await import('../../src/body/index.js'),bytes=new Uint8Array(readFileSync(readFileSync(work+'/mhr.txt','utf8').trim()))
  const model=mhrModel(await loadBody({bytes}))
  parentPort.on('message',id=>{
    const info=poses.get(id),name=info.姿势名称,kind=restKind(info.分类,name),upper=id.startsWith('upper')
    const lying=/倒立|翻|桥|前屈|劈叉|卧|四肢|猫|贴地/.test(name+info.分类)||info.分类==='前倾'
    const agreed=consensus(star,views.map(v=>marks[id+'_'+v]??[]),{upper,distance:8,away:/背向|回眸|回望/.test(name),inverted:lying,hold:Number(process.env.HOLD??.35),depth:Number(process.env.DEPTH??.12),near:Number(process.env.DEPTH??1)?views.map(v=>depths[id+'_'+v]&&nearness(depths[id+'_'+v])):[]})
    if(!agreed)return parentPort.postMessage({id,row:null})
    const front=agreed.from[0]===0,fused=level(star,agreed,agreed.from.indexOf(2),front),joints=toJoints(fused.points,{upper})
    const mhr=fitSilhouette(star,model,fused,joints,agreed.from.map(k=>outline(outlines[id+'_'+views[k]])),{upper,initial:{noseRest:[0,.05,1]}})
    // The fit may roll the figure and its cameras together. Find level again from the cameras.
    const names=Object.keys(mhr.points),list=names.map(n=>mhr.points[n])
    const again=level(star,{points:list,cameras:mhr.cameras,errors:mhr.gaps.map(g=>g?g.mean/20:.2)},agreed.from.indexOf(2),true)
    const points=Object.fromEntries(names.map((n,k)=>[n,again.points[k]])),T=again.turned,H=mhr.world.head
    const headTurn=[0,1,2].flatMap(r=>[0,1,2].map(c=>T[3*r]*H[c]+T[3*r+1]*H[3+c]+T[3*r+2]*H[6+c]))
    const raw=fitPose(star,bones,points,{upper,headTurn}),fit=upper?raw:settle(star,bones,raw,kind)
    const y=reproportion(fused,raw.at),bar=pictureError(fused,y.at,y.stature,{upper}),gaps=mhr.gaps.filter(Boolean)
    // Where each hand is in each picture, for the hand reader.
    const crops=agreed.chosen.flatMap((v,k)=>[['_l',15,17,19,13],['_r',16,18,20,14]].map(([side,w,p,i,e])=>{
      const [a,b,c,d]=[w,p,i,e].map(n=>v.uv[n]),far=Math.hypot(a[0]-d[0],a[1]-d[1]),knuckle=Math.max(Math.hypot(a[0]-b[0],a[1]-b[1]),Math.hypot(a[0]-c[0],a[1]-c[1]))
      const figure=fused.sized[k].size*3,size=Math.max(.17*figure,1.1*far,3.4*knuckle)
      return {view:views[agreed.from[k]],side,x:(a[0]+b[0]+c[0])/3+.35*((b[0]+c[0])/2-a[0]),y:-((a[1]+b[1]+c[1])/3+.35*((b[1]+c[1])/2-a[1])),size:Math.min(size,.3*figure)}
    }))
    parentPort.postMessage({id,row:{crops,points,head:headTurn,cameras:again.cameras.map(c=>c.R),turns:fit.turns,unsettled:raw.turns,kind,tilt:fit.tilt??0,moved:fit.moved??0,bar,gaps:mhr.gaps,gap:gaps.reduce((s,g)=>s+g.mean,0)/gaps.length,
      edge:Math.max(...gaps.map(g=>Math.max(g.over,g.short))),lengths:mhr.lengths,girth:mhr.girth,views:agreed.from.map(k=>views[k]),error:fused.error,effort:fused.effort,depth:fused.depth}})
  })
  parentPort.postMessage({})
}
