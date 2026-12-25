// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Build the library-v2 release assets from a folder of pack files kept outside
// the repository: node scripts/build-library.mjs <packs folder> <output folder>
// Every pack is checked against the editor's own registries first. Packs behind
// the 18+ gate go to an archive of their own.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {mkdir,mkdtemp,readFile,readdir,rename,rm,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join,relative,resolve,isAbsolute} from 'node:path'
import {fileURLToPath} from 'node:url'
import {packAssets} from '../services/library-packs.mjs'
import {packKind,packKinds,parsePack} from '../src/content/library-packs.js'
import {checkPack} from '../src/content/library-check.js'

const digest=bytes=>createHash('sha256').update(bytes).digest('hex')
const blobOf=(bytes,mediaType)=>({mediaType,digest:'sha256:'+digest(bytes),size:bytes.length})

// Read and check a whole set together: characters point at outfits and poses.
export function checkSet(inputs){
  const packs=inputs.map(({name,bytes})=>{
    let format
    try{format=JSON.parse(bytes).format}catch{throw Error(name+': not JSON')}
    const kind=packKind(format)
    if(!kind)throw Error(name+': unknown pack format')
    const pack=parsePack(kind,bytes)
    const adultFile=/(^|[.-])adult\.json$/.test(name)
    if(/(^|[.-])labs([.-]|$)/.test(name.replace(/\.json$/,''))!==pack.labs)throw Error(name+': the file name and the Labs flag disagree')
    if(adultFile!==pack.adult)throw Error(name+': the file name and the 18+ flag disagree')
    // Rewrite in one form, so the same entries always give the same digest.
    const data=Buffer.from(JSON.stringify(pack))
    return {name,kind,pack,data}
  })
  const ids=new Set(),known={}
  for(const kind of packKinds)known[kind]=new Map()
  for(const {name,kind,pack} of packs){
    if(ids.has(pack.id))throw Error(name+': duplicate pack id '+pack.id)
    ids.add(pack.id)
    for(const entry of pack.entries){
      if(known[kind].has(entry.id))throw Error(name+': '+entry.id+' is in two packs')
      known[kind].set(entry.id,entry)
    }
  }
  for(const {kind,pack} of packs)checkPack(kind,pack,known)
  return packs
}

async function archive(packs,file){
  const work=await mkdtemp(join(tmpdir(),'atelier-library-build-'))
  try{
    const blobs=join(work,'blobs','sha256')
    await mkdir(blobs,{recursive:true})
    const put=async bytes=>writeFile(join(blobs,digest(bytes)),bytes)
    const config=Buffer.from('{}')
    const layers=packs.map(({pack,data})=>({...blobOf(data,'application/json'),annotations:{'org.opencontainers.image.title':pack.id}}))
    const manifest=Buffer.from(JSON.stringify({schemaVersion:2,mediaType:'application/vnd.oci.image.manifest.v1+json',
      artifactType:'application/vnd.atelier.library',config:blobOf(config,'application/vnd.oci.empty.v1+json'),layers}))
    for(const bytes of [config,manifest,...packs.map(p=>p.data)])await put(bytes)
    await writeFile(join(work,'oci-layout'),'{"imageLayoutVersion":"1.0.0"}')
    await writeFile(join(work,'index.json'),JSON.stringify({schemaVersion:2,
      manifests:[blobOf(manifest,'application/vnd.oci.image.manifest.v1+json')]}))
    execFileSync('tar',['-czf','archive.tmp','oci-layout','index.json','blobs'],{cwd:work})
    const bytes=await readFile(join(work,'archive.tmp'))
    await writeFile(file+'.part',bytes)
    await rename(file+'.part',file)
    return bytes.length
  }finally{await rm(work,{recursive:true,force:true})}
}

async function main([source,out]){
  if(!source||!out)throw Error('Usage: node scripts/build-library.mjs <packs folder> <output folder>')
  const root=fileURLToPath(new URL('../',import.meta.url))
  const inside=relative(root,resolve(source))
  if(!inside.startsWith('..')&&!isAbsolute(inside))throw Error('Keep the packs outside the repository.')
  const names=(await readdir(source)).filter(name=>name.endsWith('.json')).sort()
  if(!names.length)throw Error('No pack files in '+source)
  const packs=checkSet(await Promise.all(names.map(async name=>({name,bytes:await readFile(join(source,name))}))))
  await mkdir(out,{recursive:true})
  for(const [key,adult] of [['main',false],['adult',true]]){
    const chosen=packs.filter(p=>p.pack.adult===adult)
    if(!chosen.length)continue
    const size=await archive(chosen,join(out,packAssets[key]))
    console.log(packAssets[key]+' · '+chosen.length+' packs · '+size+' bytes')
  }
  const pins=packs.map(({kind,pack,data})=>({id:pack.id,kind,version:pack.version,adult:pack.adult,labs:pack.labs,
    entries:pack.entries.length,ready:pack.entries.filter(e=>e.state==='ready').length,bytes:data.length,sha256:digest(data)}))
  await writeFile(new URL('../services/library-packs.json',import.meta.url),JSON.stringify({packs:pins},null,2)+'\n')
  for(const pin of pins)console.log(pin.id+' v'+pin.version+' · '+pin.ready+' of '+pin.entries+(pin.labs?' ready · Labs':' ready')+(pin.adult?' · 18+':''))
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url))await main(process.argv.slice(2))
