// review.mjs <work> <fused.json> <render folder> <desktop folder>: a page to flick through, and plain sheets
import {readFileSync,writeFileSync,existsSync,mkdirSync,copyFileSync} from 'node:fs'
import {createRequire} from 'node:module'
const [work,fused,renders,out,editor]=process.argv.slice(2),{chromium}=createRequire(editor+'/package.json')('playwright-core')
const rows=JSON.parse(readFileSync(fused)),en=JSON.parse(readFileSync(work+'/cache/en-poses.json')),zh=new Map(JSON.parse(readFileSync(work+'/cache/pose-zh.json')).map(p=>[p.id.replace(/_[a-z]+$/,''),p]))
mkdirSync(out+'/pictures',{recursive:true})
const gated=id=>id.startsWith('full_sexy')||id.startsWith('pair')||['挤胸・强调事业线系','性感・大胆系'].includes(zh.get(id)?.分类)
const b=await chromium.launch({channel:'msedge',headless:true}),p=await b.newPage()
const list=[],state=new Map(readFileSync(work+'/report/poses.tsv','utf8').split('\n').map(l=>l.split('\t')).map(l=>[l[1],l[2]]))
for(const [id,r] of Object.entries(rows)){
  if(!existsSync(renders+'/'+id+'_a.jpg'))continue
  for(const v of ['front','side']){const to=out+'/pictures/'+id+'_ref_'+v+'.jpg';if(!existsSync(to)){const u=await p.evaluate(async src=>{const i=new Image();i.src=src;await i.decode();const c=document.createElement('canvas');c.height=480;c.width=480*i.naturalWidth/i.naturalHeight;c.getContext('2d').drawImage(i,0,0,c.width,480);return c.toDataURL('image/jpeg',.82)},'data:image/png;base64,'+readFileSync(work+'/cache/img/'+id+'_'+v+'.png').toString('base64'));writeFileSync(to,Buffer.from(u.split(',')[1],'base64'))}}
  for(const v of 'ab')copyFileSync(renders+'/'+id+'_'+v+'.jpg',out+'/pictures/'+id+'_fit_'+v+'.jpg')
  list.push({id,name:en[id]??zh.get(id)?.姿势名称??id,gated:gated(id),worst:+(r.bar.worst?.percent??99).toFixed(1),joint:r.bar.worst?.joint,mean:+(r.bar.mean??99).toFixed(1),gap:+(r.gap??99).toFixed(1),edge:+(r.edge??99).toFixed(1),state:state.get(id)??'?'})
}
list.sort((x,y)=>x.gated-y.gated||x.worst-y.worst)
writeFileSync(out+'/review.html',`<!doctype html><meta charset=utf-8><title>Atelier pose review</title><style>
*{box-sizing:border-box}body{font:16px system-ui;margin:0;background:#1d1b1a;color:#eee;height:100vh;display:flex;flex-direction:column}
header{background:#2a2725;padding:10px 16px;display:flex;gap:14px;align-items:center;flex-wrap:wrap}main{flex:1;min-height:0;display:grid;grid-template-columns:repeat(4,1fr);gap:6px;padding:8px}
figure{margin:0;display:flex;flex-direction:column;min-height:0}figure img{flex:1;min-height:0;width:100%;object-fit:contain;background:#111}figcaption{padding:4px;text-align:center;color:#bbb}
footer{background:#2a2725;padding:12px 16px;display:flex;gap:8px;align-items:center;justify-content:center;flex-wrap:wrap}button,select{font:inherit;padding:6px 12px;border-radius:6px;border:1px solid #5b5550;background:#3a3633;color:#eee;cursor:pointer}
button.v{min-width:52px;font-size:20px;padding:10px}button.on{background:#c0663f;border-color:#e8906a}small{color:#aaa}h1{font-size:17px;margin:0}</style>
<header><h1 id=name></h1><small id=info></small><span style="flex:1"></span><select id=set aria-label="Which set"><option value=0>General</option><option value=1>18+</option></select>
<select id=order aria-label="Order"><option value=random>random order</option><option value=worst>furthest first</option><option value=best>closest first</option><option value=ready>only those marked ready</option><option value=grey>only the greyed ones</option><option value=low>my lowest scores first</option></select><button id=save>Save scores</button></header>
<main><figure><img id=a><figcaption>Reference, front</figcaption></figure><figure><img id=b><figcaption>Result, front</figcaption></figure><figure><img id=c><figcaption>Reference, side</figcaption></figure><figure><img id=d><figcaption>Result, left</figcaption></figure></main>
<footer><button id=prev>&larr; Back</button><span id=votes style="display:flex;gap:6px;flex-wrap:wrap"></span><button id=next>Skip &rarr;</button><small style="width:100%;text-align:center">0 = wrong pose or looks broken &middot; 5 = right idea, visibly off &middot; 10 = nothing to notice. Keys: 0 to 9, T for 10, arrows to move. Scores are optional and stay in this browser until you save them.</small></footer><script>
const list=${JSON.stringify(list)},key='poseScores3',votes=JSON.parse(localStorage[key]||'{}'),$=i=>document.getElementById(i);let l=[],k=0
for(let i=0;i<=10;i++){const b=document.createElement('button');b.className='v';b.textContent=i;b.onclick=()=>vote(i);$('votes').append(b)}
function sort(){l=list.filter(x=>+x.gated==$('set').value);const o=$('order').value;if(o==='ready')l=l.filter(x=>x.state==='ready');if(o==='grey')l=l.filter(x=>x.state!=='ready');if(o==='random'){l=l.map(x=>[Math.random(),x]).sort((a,b)=>a[0]-b[0]).map(x=>x[1]);l.sort((a,b)=>(a.id in votes)-(b.id in votes))}else l.sort((a,b)=>o==='worst'?b.edge-a.edge:o==='best'?a.edge-b.edge:(votes[a.id]??99)-(votes[b.id]??99));k=0;draw()}
function draw(){const x=l[k];if(!x)return;$('name').textContent=x.name+(x.state==='ready'?'':' · greyed: '+x.state);const n=l.filter(y=>y.id in votes).length;$('info').textContent=(k+1)+' of '+l.length+' · '+n+' scored · outline misses by '+x.gap+'% of height on average, '+x.edge+'% at worst · '+x.id;for(const [i,s] of [['a','ref_front'],['b','fit_a'],['c','ref_side'],['d','fit_b']])$(i).src='pictures/'+x.id+'_'+s+'.jpg';[...$('votes').children].forEach((b,i)=>b.classList.toggle('on',votes[x.id]===i))}
function vote(n){votes[l[k].id]=n;localStorage[key]=JSON.stringify(votes);draw();setTimeout(()=>go(1),160)}
function go(d){k=Math.max(0,Math.min(l.length-1,k+d));draw()}
$('prev').onclick=()=>go(-1);$('next').onclick=()=>go(1);$('set').onchange=$('order').onchange=sort
onkeydown=e=>{if(e.key==='ArrowLeft')go(-1);else if(e.key==='ArrowRight')go(1);else if(/^[0-9]$/.test(e.key))vote(+e.key);else if(e.key==='t'||e.key==='T')vote(10)}
$('save').onclick=()=>{const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([JSON.stringify(votes,null,1)]));a.download='atelier-pose-scores.json';a.click()};sort()</script>`)
// Plain sheets of the general set, for a look without the page.
const plain=list.filter(x=>!x.gated)
for(let k=0;k*12<plain.length;k++){
  await p.setViewportSize({width:1720,height:900})
  await p.setContent('<body style="margin:0;background:#1d1b1a;color:#eee;font:13px system-ui;display:grid;grid-template-columns:repeat(3,1fr);gap:8px;padding:8px;width:1704px">'+plain.slice(12*k,12*k+12).map(x=>'<div><div style="display:grid;grid-template-columns:repeat(4,1fr);gap:2px">'+['ref_front','fit_a','ref_side','fit_b'].map(q=>'<img style="width:100%;height:200px;object-fit:contain;background:#111" src="data:image/jpeg;base64,'+readFileSync(out+'/pictures/'+x.id+'_'+q+'.jpg').toString('base64')+'">').join('')+'</div>'+(x.state==='ready'?'':'<b style="color:#d98a6a">GREYED</b> ')+x.name.replace(/</g,'')+' · outline '+x.gap+'%</div>').join(''))
  await p.waitForFunction(()=>[...document.images].every(i=>i.complete))
  await p.screenshot({path:out+'/poses-sheet-'+String(k+1).padStart(2,'0')+'.png',fullPage:true})
}
console.log(list.length,'poses in the review;',plain.length,'general');await b.close()
