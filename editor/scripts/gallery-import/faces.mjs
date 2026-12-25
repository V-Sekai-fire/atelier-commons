// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fit the face sliders of every character sheet. Safe to stop and start again.
//   node scripts/gallery-import/faces.mjs <work folder> [pages] [limit]
// Reads cache/img/character/<id>.webp and writes report/faces.json after each card.
import {existsSync,readFileSync,renameSync,writeFileSync} from 'node:fs'
import {studio} from './studio.mjs'
import {fitFace} from './face-fit.mjs'

const [work,lanes='4',limit='9999']=process.argv.slice(2),out=work+'/report/faces.json'
const roster=JSON.parse(readFileSync(work+'/cache/roster.json')).filter(c=>c.性别!=='男').map(c=>c.id)
const done=existsSync(out)?JSON.parse(readFileSync(out)):{}
const todo=roster.filter(id=>!done[id]&&existsSync(work+'/cache/img/character/'+id+'.webp')).slice(0,Number(limit))
const first=await studio()

// The first figure from the left faces the viewer. Find its head: the first run of columns that
// differs from the paper, at the height where the figure begins.
const locate=source=>first.page.evaluate(async src=>{
  const i=new Image();i.src=src;await i.decode()
  const w=i.naturalWidth,h=i.naturalHeight,c=new OffscreenCanvas(w,h),g=c.getContext('2d',{willReadFrequently:true});g.drawImage(i,0,0)
  const x0=Math.round(w*.015),x1=Math.round(w*.3),y0=Math.round(h*.02),y1=Math.round(h*.96),d=g.getImageData(0,0,x1,h).data
  const paper=[0,1,2].map(k=>{const v=[];for(let y=y0;y<h*.5;y+=7)v.push(d[4*(y*x1+x0+4)+k]);return v.sort((a,b)=>a-b)[v.length>>1]})
  const inked=(x,y)=>{const o=4*(y*x1+x);return Math.abs(d[o]-paper[0])+Math.abs(d[o+1]-paper[1])+Math.abs(d[o+2]-paper[2])>70}
  const rows=[];for(let y=y0;y<y1;y++){let n=0,a=1e9,b=0;for(let x=x0+6;x<x1;x++)if(inked(x,y)){n++;a=Math.min(a,x);b=x}rows.push([n,a,b])}
  // A frame line fills a row at once and is thin. A crown grows over many rows.
  let top=-1;for(let k=0;k<rows.length-30;k++)if(rows.slice(k,k+30).every(r=>r[0]>4&&r[0]<w*.16)){top=k+y0;break}
  let foot=top;for(let k=rows.length-1;k>0;k--)if(rows[k][0]>4&&rows[k][0]<w*.2){foot=k+y0;break}
  if(top<0||foot-top<h*.4)return null
  const tall=foot-top,xs=[];for(let y=top+tall*.03;y<top+tall*.09;y++)for(let x=x0+6;x<x1;x+=2)if(inked(x,Math.round(y)))xs.push(x)
  xs.sort((a,b)=>a-b)
  const mid=xs[xs.length>>1],size=tall*.165
  return {x:mid-size/2,y:top-size*.06,size}
},source)
const pages=[first,...await Promise.all(Array.from({length:Number(lanes)-1},()=>studio({fresh:true})))]
const started=Date.now()
let count=0
await Promise.all(pages.map(async s=>{
  for(let id;(id=todo.shift());){
    const file=work+'/cache/img/character/'+id+'.webp'
    try{
      const head=await locate('data:image/webp;base64,'+readFileSync(file).toString('base64'))
      if(!head){done[id]={error:'no head found'};continue}
      const r=await Promise.race([fitFace(s,file,{Front:head}),new Promise((_,no)=>setTimeout(()=>no(Error('timed out')),150000))])
      // No slider at its end stop, and an unsure face stays nearer to neutral.
      const worked=Object.keys(r.values).length>0
      done[id]=worked?{values:Object.fromEntries(Object.entries(r.values).map(([k,v])=>[k,Math.max(-70,Math.min(70,Math.round(v*.85)))]).filter(([,v])=>v))}:{error:r.notes.join(' ').slice(0,120)}
    }catch(error){done[id]={error:error.message.slice(0,120)}}
    count++
    writeFileSync(out+'.part',JSON.stringify(done));renameSync(out+'.part',out)
    if(count%10===0)console.log(count+' faces in '+((Date.now()-started)/60000).toFixed(1)+' min, '+todo.length+' to go')
  }
}))
console.log(count+' faces, '+Object.values(done).filter(d=>d.values).length+' fitted in all')
process.exit()
