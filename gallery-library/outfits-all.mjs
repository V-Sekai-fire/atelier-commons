import {pathToFileURL} from 'node:url'
import {readFileSync,writeFileSync,mkdirSync} from 'node:fs'
const [root,work,out,...ids]=process.argv.slice(2),load=f=>import(pathToFileURL(root+'/'+f))
const {studio}=await load('scripts/gallery-import/studio.mjs'),{buildOutfit}=await load('src/content/library-check.js'),{packWardrobe}=await load('src/clothing/wardrobe.js')
const all=JSON.parse(readFileSync(work+'/report/look.json')),s=await studio(),p=s.page;await p.bringToFront();await p.setViewportSize({width:1500,height:900});mkdirSync(out,{recursive:true})
await p.evaluate(()=>forma.edit(s=>{s.pose='relaxed';s.angles={};s.look.shade='studio';s.look.clothing=true},'commit',{panel:false}))
const start=Date.now();ids.push(...all.map(e=>e.id));const {existsSync}=await import('node:fs')
for(const id of ids){
  if(existsSync(out+'/'+id+'.jpg'))continue
  const e=all.find(x=>x.id===id),data=packWardrobe(buildOutfit(e))
  const b=await p.evaluate(async data=>{const {wearOutfit}=await import('/src/clothing/outfits.js');forma.edit(s=>wearOutfit(s,data),'commit',{panel:false});for(let i=0;i<40&&(forma.pending||forma.clothing?.fitting);i++)await new Promise(r=>setTimeout(r,100));await new Promise(r=>setTimeout(r,1300));forma.view.focus('full','front',false);await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));forma.stage.render();const c=document.querySelector('canvas'),o=new OffscreenCanvas(Math.round(c.width*560/c.height),560);o.getContext('2d').drawImage(c,0,0,o.width,o.height);return Array.from(new Uint8Array(await (await o.convertToBlob({type:'image/jpeg',quality:.88})).arrayBuffer()))},data)
  writeFileSync(out+'/'+id+'.jpg',Buffer.from(b));if(Date.now()-start>85000)break
}
console.log(((Date.now()-start)/1000).toFixed(0)+' s',s.errors.slice(0,3));process.exit()
