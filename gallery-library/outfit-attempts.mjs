import {readFileSync,writeFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
const [root,W,out]=process.argv.slice(2),{dress,garments}=await import(pathToFileURL(root+'/scripts/gallery-import/clothing-terms.mjs')),j=f=>JSON.parse(readFileSync(W+'/'+f))
const en=j('cache/en-costumes.json'),people=j('cache/en-characters.json'),src=new Map([...j('cache/costume-zh.json').map(c=>[c.id,(en[c.id]??c.关键词).split('・')]),...j('cache/costume-anime-zh.json').map(c=>[c.id,c.关键词.split(/,\s*/)]),...Object.entries(people).map(([k,p])=>[k,p.summary.replace(/\.$/,'').split(/,\s*(?:and\s+)?/)])])
const rows=readFileSync(W+'/report/index.tsv','utf8').split(/\r?\n/).map(l=>l.split('\t')).filter(l=>l[0].startsWith('outfit')&&src.has(l[1])),seen=new Set(),list=[]
for(const [id,s] of rows){if(seen.has(id))continue;seen.add(id);const r=dress(src.get(s));list.push({id,reference:s,wearable:r.covered,pieces:garments(r.pieces),missing:r.missing,similarOnly:r.pieces.filter(p=>p.near).map(p=>p.preset)})}
writeFileSync(out,JSON.stringify(list));console.log(list.length,'outfit attempts,',list.filter(x=>x.wearable).length,'wearable')
