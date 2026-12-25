// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Fit the editor's face sliders to the head views of a picture, with the
// editor's own landmark model and solver. The picture stays on this computer.
// crops: {Front:{x,y,size}, Left:{x,y,size}} in the picture's pixels.
import {readFile} from 'node:fs/promises'

export async function fitFace({page},file,crops){
  const type=file.endsWith('.webp')?'webp':'png'
  const source='data:image/'+type+';base64,'+(await readFile(file)).toString('base64')
  return page.evaluate(async({source,crops})=>{
    const {autoAlign}=await import('/src/app/auto-align/index.js')
    const image=new Image()
    image.src=source
    await image.decode()
    const notes=[],notify=forma.notify
    // Start every card from the same neutral head and an upright pose.
    forma.edit(s=>{
      s.pose='a';s.angles={}
      s.head.values={};s.head.edits={};s.head.transforms={}
      for(const angle of Object.keys(crops))
        s.attachments['faceReference'+angle]={id:'import',height:.3,x:0,y:0,rotation:0,flip:false}
    },'commit',{panel:false})
    const pairs=[]
    for(const [angle,{x,y,size}] of Object.entries(crops)){
      const canvas=document.createElement('canvas')
      canvas.width=canvas.height=768
      const g=canvas.getContext('2d')
      g.imageSmoothingQuality='high'
      g.drawImage(image,x,y,size,size,0,0,768,768)
      const img=new Image()
      img.src=canvas.toDataURL('image/png')
      await img.decode()
      const layer=document.createElement('div')
      layer.append(img)
      const key='faceReference'+angle
      pairs.push({angle,key,layer,item:()=>forma.s.attachments[key]})
    }
    try{
      forma.notify=(text,bad)=>notes.push((bad?'! ':'')+text)
      await autoAlign(forma,pairs,true,'shape')
    }finally{forma.notify=notify}
    const head=structuredClone(forma.s.head)
    forma.edit(s=>{for(const {key} of pairs)delete s.attachments[key]},'commit',{panel:false})
    return {values:head.values,preset:head.preset,edits:Object.keys(head.edits??{}).length,transforms:Object.keys(head.transforms??{}).length,notes}
  },{source,crops})
}
