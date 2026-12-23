// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Metadata only. This never accepts terms, retrieves models or updates pins.
import {readFile} from 'node:fs/promises'
import {characterSourceUrl} from '../../services/character-download.mjs'
import {managed} from '../../services/package-catalog.mjs'
import {allowedRedirect} from '../../services/package-download.mjs'
import {anatomyArchive} from '../../services/anatomy-source.mjs'
import {localImageAssets} from '../../services/local-image-assets.mjs'
import {lipsyncShapes} from '../../services/lipsync.mjs'
import pins from '../../services/character-pins.json' with {type:'json'}
import {version,pythonTargets} from '../../services/managed-python.mjs'

const sources=new Map()
for(const item of Object.values(pins.inputs))
  sources.set(characterSourceUrl(item),item.compressed)
for(const item of Object.values(managed))
  sources.set(item.url,item.url===anatomyArchive.url?anatomyArchive.bytes:item.bytes)
for(const item of localImageAssets)sources.set(item.url,item.bytes)
for(const item of lipsyncShapes)sources.set(item.url,item.bytes)

// Follows a redirect only where the downloader does, so a source passes here exactly when it can be downloaded.
async function check(url,expected){
  const origin=new URL(url)
  let at=origin,response
  for(let hop=0;;hop++){
    response=await fetch(at,{method:'HEAD',redirect:'manual',headers:{'accept-encoding':'identity'},
      signal:AbortSignal.timeout(15000)})
    if(![301,302,303,307,308].includes(response.status)||!response.headers.has('location'))break
    if(hop===6)throw Error('Too many publisher redirects')
    at=new URL(response.headers.get('location'),at)
    if(!allowedRedirect(origin,at))throw Error('Unexpected publisher redirect to '+at.host)
  }
  if(response.status!==200)throw Error('HTTP '+response.status)
  const length=response.headers.get('content-length')
  if(expected!==null&&length!==null&&Number(length)!==expected)
    throw Error('Expected '+expected+' bytes, received '+length)
  if(url===anatomyArchive.url&&response.headers.get('accept-ranges')!=='bytes')
    throw Error('Anatomy ZIP does not advertise byte ranges')
}
const queue=[...sources]
async function worker(){
  while(queue.length){
    const [url,size]=queue.shift()
    try{await check(url,size)}
    catch{
      try{await check(url,size)}
      catch(error){
        console.error(url+' · '+error.message)
        process.exitCode=1
      }
    }
  }
}
await Promise.all(Array.from({length:4},worker))
console.log('Checked '+sources.size+' editor package URLs with HEAD.')

// The pinned pixi installer: a GitHub release asset that redirects to a CDN, so
// follow the redirect and confirm the exact byte count.
let pixiChecked=0
for(const target of Object.values(pythonTargets)){
  const url='https://github.com/prefix-dev/pixi/releases/download/v'+version+'/'+target.archive
  try{
    const response=await fetch(url,{method:'HEAD',signal:AbortSignal.timeout(15000)})
    const length=response.headers.get('content-length')
    if(response.status!==200)throw Error('HTTP '+response.status)
    if(length!==null&&Number(length)!==target.size)throw Error('Expected '+target.size+' bytes, received '+length)
    pixiChecked++
  }catch(error){console.error(url+' · '+error.message);process.exitCode=1}
}
console.log('Checked '+pixiChecked+' pixi installer archives with HEAD.')

// The committed pixi locks: every package must come from a trusted host and
// carry a sha256, so the installer verifies each download. The hashes are the
// real integrity check; this proves the pins resolve to allowed sources.
const sceneReleases='https://github.com/V-Sekai-fire/interactor-scene-bake-guest/releases/download/'
const hosts={conda:['https://conda.anaconda.org/conda-forge/',sceneReleases],
  pypi:['https://files.pythonhosted.org/','https://download.pytorch.org/','https://download-r2.pytorch.org/']}
const locks=['services/python/pixi.lock']
let packages=0
for(const path of locks){
  const text=await readFile(new URL('../../'+path,import.meta.url),'utf8')
  let kind=null
  for(const raw of text.split(/\r?\n/)){
    const m=raw.match(/^- (conda|pypi):\s+(\S+)/)  // top-level packages only
    if(m){
      kind=m[1]
      const url=m[2],ok=hosts[kind].some(h=>url.startsWith(h))
      if(!ok){console.error(path+' · unexpected '+kind+' host '+url);process.exitCode=1}
      if(url.startsWith(sceneReleases)){
        const response=await fetch(url,{method:'HEAD',signal:AbortSignal.timeout(15000)})
        if(response.status!==200){console.error(url+' · HTTP '+response.status);process.exitCode=1}
      }
      packages++
      continue
    }
    if(kind&&/^  sha256:\s+[0-9a-f]{64}$/.test(raw))kind=null  // paired its hash
    else if(/^[^ -]/.test(raw))kind=null                       // left the package block
  }
}
console.log('Checked '+packages+' locked conda and PyPI packages for trusted hosts.')
