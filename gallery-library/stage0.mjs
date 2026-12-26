// Stage 0: one hand-made entry of each kind, plus one gated pose.
import {readFileSync,writeFileSync} from 'node:fs'
const at=f=>new URL(f,import.meta.url),json=f=>JSON.parse(readFileSync(at(f)))
const palette=['#e8e1d6','#8c6147','#4a342b','#b6a293','#373330']
const color=(region,value)=>({region,group:'material',property:'color',value})
const write=(name,format,id,adult,entries)=>writeFileSync(at('packs/'+name),JSON.stringify({format,id,version:1,adult,entries},null,1))
write('poses.json','atelier-poses-1','poses',false,[{id:'pose-0001',state:'ready',name:{zh:'站立・双手扶腰',en:'Standing, both hands on hips'},tags:['standing'],adult:false,base:'a',turns:json('report/p018.json'),fit:'hand'}])
write('poses.adult.json','atelier-poses-1','poses-adult',true,[{id:'pose-0101',state:'ready',name:{en:'S-curve stance, hips to the side'},tags:['standing'],adult:true,base:'a',turns:json('report/fused.json').full_sexy_P001.turns,fit:'solved'}])
write('outfits.json','atelier-outfits-1','outfits',false,[{id:'outfit-0001',state:'ready',name:{zh:'焦糖百褶裙・针织套装',en:'Cream knit and brown pleated skirt'},tags:['autumn','winter','knit','pleated-skirt'],adult:false,style:{rendering:'atelier',family:'everyday',palette},partial:true,
  pieces:[{preset:'tights',edits:[color('whole','#373330')]},{preset:'pleats',fabric:'wool',edits:[color('whole','#614a3d')]},{preset:'knitCrew',edits:[color('whole',palette[0]),{region:'whole',group:'fit',property:'height',value:100}]},{preset:'eyeletBelt',edits:[color('whole',palette[2])]}]}])
write('characters.json','atelier-characters-1','characters',false,[{id:'character-0001',state:'ready',name:{zh:'林清禾',en:'Lin Qinghe'},tags:['everyday'],adult:false,style:{rendering:'atelier',family:'everyday',palette},height:166,face:json('report/face_001.json'),look:{hairColor:'#3d2b26'},outfit:'outfit-0001',pose:'pose-0001'}])
