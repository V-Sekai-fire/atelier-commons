import {pathToFileURL} from 'node:url'
import {readFileSync,writeFileSync} from 'node:fs'
const [root,work,out]=process.argv.slice(2),load=f=>import(pathToFileURL(root+'/'+f))
const {studio}=await load('scripts/gallery-import/studio.mjs'),{sheet}=await load('scripts/gallery-import/sheet.mjs')
const idx=new Map(readFileSync(work+'/report/index.tsv','utf8').split('\n').map(l=>l.split('\t')).filter(l=>l[0].startsWith('character')).map(l=>[l[0],l[1]]))
const all=JSON.parse(readFileSync(work+'/packs/characters.json')).entries.filter(e=>e.state==='ready'),pick=Array.from({length:8},(_,i)=>all[Math.floor((i+.5)*all.length/8)])
const s=await studio({fresh:true}),p=s.page;await p.bringToFront();const rows=[[],[],[],[]]
for(const [n,e] of pick.entries()){
  const card='data:image/webp;base64,'+readFileSync(work+'/cache/img/character/'+idx.get(e.id)+'.webp').toString('base64')
  const [a,b]=await p.evaluate(async([card,e])=>{
    const bytes=async o=>Array.from(new Uint8Array(await (await o.convertToBlob({type:'image/png'})).arrayBuffer()))
    const i=new Image();i.src=card;await i.decode();const o=new OffscreenCanvas(300,300);o.getContext('2d').drawImage(i,i.naturalWidth*.02,i.naturalHeight*.02,i.naturalWidth*.2,i.naturalWidth*.2,0,0,300,300)
    const {applyCharacter}=await import('/src/content/library-apply.js');forma.edit(s=>{s.pose='a';s.angles={};applyCharacter(s,e)},'commit',{panel:false,measure:true,resetFit:true})
    await new Promise(r=>setTimeout(r,1500));forma.view.focus('head','front',false);await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));forma.stage.render()
    const c=document.querySelector('canvas'),k=Math.min(c.width,c.height*.62),q=new OffscreenCanvas(300,300);q.getContext('2d').drawImage(c,(c.width-k)/2,c.height*.3,k,k,0,0,300,300);return [await bytes(o),await bytes(q)]},[card,e])
  const f=work+'/report/face_look_'+n;writeFileSync(f+'a.png',Buffer.from(a));writeFileSync(f+'b.png',Buffer.from(b));rows[n>>1].push(f+'a.png',f+'b.png');console.log(e.id,idx.get(e.id),e.name.en,JSON.stringify(e.face).slice(0,110))
}
await sheet(p,rows,out,230);console.log(s.errors.slice(0,2));await p.close();process.exit()
