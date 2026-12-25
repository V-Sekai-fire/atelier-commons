// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Turn the costume lists and character sheets into outfit and character packs.
//   node scripts/gallery-import/costumes.mjs <work folder>
// Reads cache/, writes packs/ and report/. Both stay outside the repository.
import {existsSync,readFileSync,rmSync,writeFileSync} from 'node:fs'
import {dress,garments,colours} from './clothing-terms.mjs'
import {buildOutfit} from '../../src/content/library-check.js'
import {sourceLeak} from '../../src/content/library-packs.js'

const work=process.argv[2],json=f=>JSON.parse(readFileSync(work+'/'+f))
const real=json('cache/costume-zh.json'),anime=json('cache/costume-anime-zh.json'),roster=json('cache/roster.json'),english=json('cache/en-costumes.json'),people=json('cache/en-characters.json')
const faces=existsSync(work+'/report/faces.json')?json('report/faces.json'):{}
// The solver leans the same way on every sheet, often to a slider's end: that is the drawing
// style against this head, and no likeness. Take out the common part, keep what sets a face
// apart, and stay well inside the sliders.
export function unbias(list){
  const rows=Object.values(list).filter(r=>r.values),keys=[...new Set(rows.flatMap(r=>Object.keys(r.values)))]
  const common=Object.fromEntries(keys.map(k=>{const v=rows.map(r=>r.values[k]??0).sort((a,b)=>a-b);return [k,v[v.length>>1]]}))
  return values=>Object.fromEntries(keys.map(k=>[k,Math.max(-38,Math.min(38,Math.round(((values[k]??0)-common[k])*.6)))]).filter(([,v])=>v))
}
const plain=unbias(faces)
const approved=f=>new Set(existsSync(work+'/report/'+f)?json('report/'+f):[]),seen=approved('approved-outfits.json'),seenFaces=approved('approved-characters.json')
const families={春季穿搭:'spring',夏季穿搭:'summer',秋季穿搭:'autumn',冬季穿搭:'winter','内衣・睡衣':'lingerie',性感穿搭:'glamour','泳装・度假':'beach','派对・礼服':'party',
  制服与校园风:'school',偶像与舞台:'stage',军事与科幻:'science-fiction',和服:'kimono',奇幻:'fantasy',居家与睡衣:'home',春夏休闲:'spring',泳装:'beach',洛丽塔与地雷系:'lolita',礼服与派对:'party',秋冬休闲:'autumn',职业与角色扮演:'work',节庆与季节:'festive',运动:'sport',通勤与职场:'office',
  日韩日常:'everyday',都市职场:'office',法式复古:'french-vintage',礼服派对:'party',学院制服:'school',国风雅韵:'chinese-classical',街头潮酷:'street',运动休闲:'sport',甜美哥特:'sweet-gothic',幻想立绘:'fantasy',纯欲辣妹:'glamour',泳装度假:'beach',甜美少女:'sweet'}
const gatedReal=new Set(['内衣・睡衣','性感穿搭','泳装・度假']),gatedCards=new Set(['纯欲辣妹','泳装度假'])
// Nothing that reads as a school or a child's outfit goes in the 18+ set.
const young=/school|serafuku|sailor|gym uniform|student|randoseru|kindergarten|child|loli|学院|校园|制服/i
const clean=s=>s.replace(/[・]+/g,', ').replace(/[<>|]/g,' ').replace(/\s+/g,' ').trim()
const fit=(s,n=96)=>{if(s.length<=n)return s;const cut=s.slice(0,n),k=cut.lastIndexOf(',');return cut.slice(0,k>30?k:n).trim()}
const capital=s=>s.charAt(0).toUpperCase()+s.slice(1)
const tagsOf=(family,read)=>[...new Set([family,...read.pieces.map(p=>p.kind),...read.missing])].filter(t=>/^[a-z0-9-]+$/.test(t)&&t!=='look').slice(0,16)

const outfits=[],index=[],missing=new Map(),dropped=[]
function add(source,name,zh,family,adult,texts){
  if(adult&&young.test(name+' '+texts.join(' ')+' '+family)){dropped.push(source);return null}
  const read=dress(texts),id='outfit-'+String(outfits.length+1).padStart(4,'0')
  for(const m of read.missing)missing.set(m,(missing.get(m)??0)+1)
  const common={id,name:{...(zh?{zh:fit(clean(zh))}:{}),en:capital(fit(clean(name)))},tags:tagsOf(family,read),adult}
  const palette=[...new Set(read.pieces.map(p=>p.colour).filter(Boolean))].slice(0,8)
  let entry={...common,state:'blank'}
  // A missing or merely similar piece is a visible error, so only a whole outfit is ready, and
  // only once it has been looked at on the body.
  if(read.covered&&!read.partial){
    const ready={...common,state:'ready',style:{rendering:'atelier',family,palette},pieces:garments(read.pieces),partial:read.partial}
    // Dress a wardrobe with it here. One that cannot be built is not ready.
    try{buildOutfit(ready);if(seen.has(source))entry=ready;else index.push([id,source,'not passed by eye'])}catch(error){index.push([id,source,'does not build: '+error.message])}
  }
  outfits.push(entry);index.push([id,source,entry.state,read.partial?'partial':'complete',read.pieces.map(p=>p.preset).join('+'),read.missing.join('+')])
  return entry
}
for(const c of real){const en=english[c.id]??c.关键词;add(c.id,en,c.服装名称,families[c.分类],gatedReal.has(c.分类),en.split('・'))}
for(const c of anime){const words=c.关键词.split(/,\s*/);add(c.id,english[c.id]&&!/[\u3040-\u30ff\u4e00-\u9fff]/.test(english[c.id])?english[c.id]:words.slice(0,5).join(', '),c.服装名称,families[c.分类],!!c.敏感,words)}

// Designs of our own, in the places of four school swimsuits that are not imported: what
// adults wear on college teams and in college clubs (operator, 2026-12-25).
for(const [name,zh,texts] of [
  ['College swim team racing swimsuit, navy, racerback','大学游泳队竞速泳衣・藏青・工字背',['navy racerback one-piece swimsuit']],
  ['College swim club training swimsuit, burgundy, open back','大学游泳社训练泳衣・酒红・露背',['burgundy open-back one-piece swimsuit']],
  ['College water polo club suit, royal blue, zip back','大学水球社泳衣・宝蓝・背拉链',['blue high-neck water polo swimsuit']],
  ['College diving club swimsuit, black, high neck','大学跳水社泳衣・黑色・高领',['black high-neck one-piece swimsuit']]
])add('own design',name,zh,'sport',true,texts)

const characters=[]
const hairWords=[...colours,[/\bblonde?\b|golden/i,'#d9b878'],[/\bplatinum\b/i,'#e3dccb'],[/\bchestnut\b/i,'#5a3626'],[/\bbrunette\b/i,'#4a3025'],[/\bash\b/i,'#8a8078'],[/\bjet black\b|\braven\b/i,'#17161a'],[/\bhoney\b/i,'#b07f45'],[/\bauburn\b/i,'#6e3524']]
// An English spelling that belongs to somebody else's character gets the name's own reading.
const respell={'Ai Hoshino':'Aii Hoshino'}
roster.forEach((c,n)=>{
  const p=people[c.id],family=families[c.分类],id='character-'+String(n+1).padStart(4,'0'),name=respell[p?.name]??p?.name??c.id
  // Every card is of an adult. A person described as childlike still has no place in the 18+
  // set, whatever the body. Such a character is in the general set and comes without the card's
  // revealing outfit. The clothes alone say nothing of a person, so the outfit stays gated.
  const revealing=gatedCards.has(c.分类),childlike=revealing&&(/幼态|幼齿|童颜|萝莉|稚嫩|少女感|学生|学院|校园/.test(c.外貌描述+c.标题+c.标签.join())||/child|loli|school|student|teen/i.test(p?.title+p?.summary))
  const adult=revealing&&!childlike
  if(childlike)dropped.push(c.id)
  const common={id,name:{zh:c.姓名,en:fit(clean(name))},tags:[childlike?'everyday':family,c.画风==='二次元'?'anime-reference':'everyday-reference',c.性别==='男'?'man':'woman'],adult}
  const age=Number(c.年龄),height=parseFloat(c.身高)
  const outfit=p&&add(c.id,p.title,c.标题,family,revealing,p.summary.replace(/\.$/,'').split(/,\s*(?:and\s+)?/))
  const face=faces[c.id]?.values&&plain(faces[c.id].values)
  // The Atelier body is a woman's. The ten men wait for a base of their own.
  const why=c.性别==='男'?'no body base':!(age>=18)?'age':!face?'no face yet':!(height>=120&&height<=220)?'height':!seenFaces.has(c.id)?'not passed by eye':null
  if(why){characters.push({...common,state:'blank'});index.push([id,c.id,'blank',why]);return}
  const hair=p?.hair??'',colour=[...hairWords].map(([re,v])=>[hair.search(re),v]).filter(([i])=>i>=0).sort((a,b)=>a[0]-b[0])[0]?.[1]
  characters.push({...common,state:'ready',style:{rendering:'atelier',family:childlike?'everyday':family,palette:childlike?[]:outfit?.style?.palette??[]},height,face,look:colour?{hairColor:colour}:{},...(outfit?.state==='ready'&&!childlike?{outfit:outfit.id}:{})})
  index.push([id,c.id,'ready'])
})
for(const [kind,list] of [['outfits',outfits],['characters',characters]])for(const adult of [false,true])for(const labs of [false,true]){
  const entries=list.filter(e=>e.adult===adult&&(e.state==='blank')===labs),name=kind+(labs?'-labs':'')+(adult?'-adult':''),file=work+'/packs/'+kind+(labs?'.labs':'')+(adult?'.adult':'')+'.json'
  rmSync(file,{force:true})
  if(!entries.length)continue
  const pack={format:'atelier-'+kind+'-1',id:name,version:1,adult,labs,entries},leak=sourceLeak(pack)
  if(leak)throw Error('A label names a source: '+leak)
  writeFileSync(file,JSON.stringify(pack))
  console.log(name+': '+entries.length)
}
writeFileSync(work+'/report/index.tsv',index.map(r=>r.join('\t')).join('\n'))
const ranked=[...missing].sort((a,b)=>b[1]-a[1])
writeFileSync(work+'/report/unmapped.tsv',ranked.map(r=>r.join('\t')).join('\n'))
console.log('not made yet: '+ranked.slice(0,24).map(([k,n])=>k+' '+n).join(', '))
if(dropped.length)console.log('left out of the 18+ set: '+dropped.filter(d=>d.startsWith('char_')).length+' characters described as childlike (in the general set, without the outfit), '+dropped.filter(d=>!d.startsWith('char_')).length+' school swimsuits, replaced by 4 college team and club swimsuits')
