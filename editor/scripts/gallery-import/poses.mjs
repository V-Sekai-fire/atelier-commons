// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Write the pose packs from the finished fits. A pose over its bar is blank: it keeps its
// name and its place, and carries no parameters.
//   node scripts/gallery-import/poses.mjs <work folder> <finished.json>
import {existsSync,readFileSync,rmSync,writeFileSync} from 'node:fs'
import {skeleton} from './pose-fit.mjs'
import {sourceLeak} from '../../src/content/library-packs.js'

// An outline cannot see an arm held in front of the body, so the upper-body poses, which
// are mostly arms, must also have every joint in place and stand upright.
export const bar={joint:6,upright:.09,gap:1.5,edge:6,views:3,agree:.13,balance:.11,score:4}
const [work,finished]=process.argv.slice(2),json=f=>JSON.parse(readFileSync(f))
const rows=json(finished),english=json(work+'/cache/en-poses.json'),bones=skeleton(json(work+'/report/rig.json'))
const scores=existsSync(work+'/report/scores.json')?json(work+'/report/scores.json'):{}
// Poses somebody has looked at beside their drawing and found nothing wrong with. The
// measures only choose what is worth looking at (operator, 2026-12-25: anything with a
// noticeable error is greyed out).
const seen=new Set(existsSync(work+'/report/approved-poses.json')?json(work+'/report/approved-poses.json'):[])
const poses=new Map(json(work+'/cache/pose-zh.json').map(p=>[p.id.replace(/_[a-z]+$/,''),p]))
const boldCategories=new Set(['挤胸・强调事业线系','性感・大胆系'])
const tags={站姿:'standing',坐姿:'sitting',跪立:'kneeling','侧坐・女孩坐':'side-sitting',趴卧:'lying',蹲姿:'squatting',前倾:'leaning-forward','后仰・挺背':'arched',扭身:'twisting',可爱系:'gesture','挤胸・强调事业线系':'bold','性感・大胆系':'bold','跪立・四肢着地':'kneeling',特殊:'special'}
const adult=id=>id.startsWith('full_sexy')||id.startsWith('pair')||boldCategories.has(poses.get(id).分类)

// Is the weight over what touches the floor? Measured on the posed Atelier skeleton.
function lean(row){
  const at=bones.forward(row.turns).at,low=['foot_l','foot_r','ball_l','ball_r','calf_l','calf_r','hand_l','hand_r','thigh_l','thigh_r'].map(n=>({n,p:at(n)})).sort((a,b)=>a.p[1]-b.p[1]),floor=low[0].p[1]
  const carry=low.filter(v=>v.p[1]-floor<.13).map(v=>v.p),mass=['thigh_l','thigh_r','upperarm_l','upperarm_r','spine_03','head'].map(at),mean=l=>[0,2].map(k=>l.reduce((s,p)=>s+p[k],0)/l.length),c=mean(mass)
  const x=carry.map(p=>p[0]),z=carry.map(p=>p[2]),out=(v,l)=>Math.max(0,Math.min(...l)-.05-v,v-Math.max(...l)-.05)
  return Math.hypot(out(c[0],x),out(c[1],z))
}
// How far the shoulders stand off the hips, sideways, in metres.
function sway(row){
  const at=bones.forward(row.turns).at,m=(a,b,k)=>(at(a)[k]+at(b)[k])/2
  return Math.hypot(...[0,2].map(k=>m('upperarm_l','upperarm_r',k)-m('foot_l','foot_r',k)))
}
const why={},entries=[],index=[]
let n=0
for(const id of [...poses.keys()].sort((a,b)=>adult(a)-adult(b)||a.localeCompare(b))){
  const info=poses.get(id),row=rows[id],pair=id.startsWith('pair'),score=scores[id]
  const reason=pair?'pair, not solved':!row?'no reading':score!==undefined&&score<bar.score?'scored '+score:score>=8?null:
    row.views.length<bar.views?'too few views':row.gap>bar.gap?'outline':row.edge>bar.edge?'outline edge':row.error>bar.agree?'views disagree':row.bar.worst===undefined?'no joints':id.startsWith('upper')&&row.bar.worst.percent>bar.joint?'arm out of place':id.startsWith('upper')&&sway(row)>bar.upright?'not upright':!id.startsWith('upper')&&!/壁|墙|倒立|桥|翻|一字|V字|单腿|劈叉|I字/.test(info.姿势名称)&&lean(row)>bar.balance?'out of balance':seen.has(id)?null:'not passed by eye'
  for(const half of pair?['A','B']:['']){
    const entry={id:'pose-'+String(++n).padStart(4,'0'),name:{zh:info.姿势名称+(half&&' '+half),en:(english[id]??info.姿势名称).slice(0,92)+(half&&' '+half)},tags:[pair?'pair':tags[info.分类]??'pose',...(id.startsWith('upper')?['upper-body']:[])],adult:adult(id)}
    entries.push(reason?{...entry,state:'blank'}:{...entry,state:'ready',base:'a',turns:row.turns,fit:'solved',residual:+row.gap.toFixed(2)})
    index.push([entry.id,id+half,reason??'ready',row?.gap?.toFixed(2)??'',row?.edge?.toFixed(1)??''])
  }
  if(reason)why[reason.replace(/\d+/,'')]=(why[reason.replace(/\d+/,'')]??0)+1
}
for(const gated of [false,true])for(const labs of [false,true]){
  const list=entries.filter(e=>e.adult===gated&&(e.state==='blank')===labs),name='poses'+(labs?'-labs':'')+(gated?'-adult':''),file=work+'/packs/poses'+(labs?'.labs':'')+(gated?'.adult':'')+'.json'
  rmSync(file,{force:true})
  if(!list.length)continue
  const pack={format:'atelier-poses-1',id:name,version:1,adult:gated,labs,entries:list},leak=sourceLeak(pack)
  if(leak)throw Error('A label names a source: '+leak)
  writeFileSync(file,JSON.stringify(pack))
  console.log(name+': '+list.length)
}
writeFileSync(work+'/report/poses.tsv',index.map(r=>r.join('\t')).join('\n'))
console.log('blank because',why)
