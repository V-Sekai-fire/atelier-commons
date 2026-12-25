// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Upload the built library archives to the library-v2 release, then read them back.
//   GH_TOKEN=... node scripts/publish-library.mjs <release folder> [--dry-run]
// It refuses a public repository, and archives that differ from the committed pins.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {mkdtemp,readFile,rm,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {libraryPacks,packAssets,packRepository,packTag} from '../services/library-packs.mjs'

const [folder,flag,...extra]=process.argv.slice(2),dry=flag==='--dry-run'
if(!folder||extra.length||flag&&!dry)throw Error('Usage: node scripts/publish-library.mjs <release folder> [--dry-run]')
const digest=bytes=>createHash('sha256').update(bytes).digest('hex')

// Every pinned pack must be in its archive, and the two sets must not mix.
async function inspect(bytes,adult){
  const work=await mkdtemp(join(tmpdir(),'atelier-publish-'))
  try{
    await writeFile(join(work,'a.tar.gz'),bytes)
    execFileSync('tar',['-xzf','a.tar.gz'],{cwd:work})
    for(const pack of libraryPacks){
      const blob=await readFile(join(work,'blobs','sha256',pack.sha256)).catch(()=>null)
      if(pack.adult===adult&&(!blob||digest(blob)!==pack.sha256))throw Error('Archive lacks the pinned pack '+pack.id+'. Build it again.')
      if(pack.adult!==adult&&blob)throw Error('Pack '+pack.id+' is in the wrong archive.')
    }
  }finally{await rm(work,{recursive:true,force:true})}
}
const files=await Promise.all([['main',false],['adult',true]].map(async([key,adult])=>{
  const bytes=await readFile(join(folder,packAssets[key]))
  await inspect(bytes,adult)
  return {name:packAssets[key],bytes}
}))
for(const f of files)console.log(f.name+' · '+f.bytes.length+' bytes · '+digest(f.bytes).slice(0,16)+' · matches the pins')

const token=process.env.GH_TOKEN
if(!token)throw Error('Set GH_TOKEN.')
const headers={Authorization:'Bearer '+token,Accept:'application/vnd.github+json','User-Agent':'atelier-build'},api='https://api.github.com/repos/'+packRepository
async function call(url,options={}){
  const r=await fetch(url,{...options,headers:{...headers,...options.headers}})
  if(!r.ok&&!options.missing)throw Error('GitHub answered '+r.status+' to '+(options.method??'GET')+' '+new URL(url).pathname)
  return r
}
if((await (await call(api)).json()).private!==true)throw Error('The repository is not private.')
const found=await call(api+'/releases/tags/'+packTag,{missing:true})
if(found.status!==200&&found.status!==404)throw Error('GitHub answered '+found.status)
let release=found.status===200?await found.json():null
if(dry)console.log((release?'Would replace the files of':'Would create')+' release '+packTag+'. No changes made.')
else{
  release??=await (await call(api+'/releases',{method:'POST',body:JSON.stringify({tag_name:packTag,name:'Parametric library',
    body:'Poses, outfits and characters as parameters. The 18+ set is a separate archive. Sources: licenses/Parametric-Library.txt.'})})).json()
  for(const {name,bytes} of files){
    const old=release.assets?.find(a=>a.name===name)
    if(old)await call(api+'/releases/assets/'+old.id,{method:'DELETE'})
    const asset=await (await call('https://uploads.github.com/repos/'+packRepository+'/releases/'+release.id+'/assets?name='+encodeURIComponent(name),
      {method:'POST',headers:{'Content-Type':'application/gzip'},body:bytes})).json()
    const back=Buffer.from(await (await call(api+'/releases/assets/'+asset.id,{headers:{Accept:'application/octet-stream'}})).arrayBuffer())
    if(digest(back)!==digest(bytes))throw Error(name+' came back changed.')
    console.log(name+' uploaded and read back')
  }
}
