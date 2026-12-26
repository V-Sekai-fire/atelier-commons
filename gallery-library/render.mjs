// render.mjs <repo editor> <work> <fused.json> <out folder> <part> <parts>: front and three-quarter stills of each fitted pose
import {pathToFileURL} from 'node:url'
import {readFileSync,existsSync,mkdirSync,writeFileSync} from 'node:fs'
const [root,work,fused,out,part,parts]=process.argv.slice(2),load=f=>import(pathToFileURL(root+'/'+f))
const {studio}=await load('scripts/gallery-import/studio.mjs'),{sliderAngles}=await load('src/content/library-apply.js')
const rows=JSON.parse(readFileSync(fused)),ids=Object.keys(rows).filter((_,i)=>i%parts==part);mkdirSync(out,{recursive:true})
const s=await studio(),p=s.page;await p.bringToFront();await p.setViewportSize({width:1500,height:900})
await p.evaluate(()=>{forma.edit(s=>{s.targets={};s.head.values={};s.look.shade='clay';s.look.clothing=false;if(s.wardrobe)s.wardrobe.items.forEach(i=>{i.visible=false})},'commit',{panel:false})})
const t=Date.now();let n=0
for(const id of ids){
  if(existsSync(out+'/'+id+'_a.jpg'))continue
  // Draw and read back inside the page: no wait on the compositor.
  const shots=await p.evaluate(async a=>{
    forma.edit(s=>{s.pose='a';s.angles=a;s.translations={};s.poseOffsets=null},'commit',{panel:false})
    const c=document.querySelector('canvas'),take=async angle=>{forma.view.focus('full',angle,false);await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));forma.stage?.render?.();const o=new OffscreenCanvas(Math.round(c.width*480/c.height),480);o.getContext('2d').drawImage(c,0,0,o.width,o.height);const b=await o.convertToBlob({type:'image/jpeg',quality:.86});return Array.from(new Uint8Array(await b.arrayBuffer()))}
    return [await take('front'),await take('left')]},sliderAngles(rows[id].turns))
  writeFileSync(out+'/'+id+'_a.jpg',Buffer.from(shots[0]));writeFileSync(out+'/'+id+'_b.jpg',Buffer.from(shots[1]));n++
  if(Date.now()-t>50000)break
}
console.log(n,'poses in',((Date.now()-t)/1000).toFixed(0),'s',s.errors.slice(0,2));process.exit()
