// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Read the parametric packs beside the editor. Packs behind the 18+ gate are
// neither requested nor listed until the reader has confirmed their age here.
import {libraryPacks,packPath,adultHeader,adultValue} from '../../services/library-packs.mjs'
import {parsePack} from './library-packs.js'
import {pref,setPref} from '../app/preferences.js'
import {digest} from '../platform/web/projects.js'

const adultKey='library.adult'
export const adultOn=()=>pref(adultKey,false)===true
export function setAdult(on){
  setPref(adultKey,on===true)
  // Do not keep gated entries in memory after the setting is turned off.
  if(!on)for(const pack of libraryPacks)if(pack.adult)loaded.delete(pack.sha256)
}
// Finished packs only, unless Labs is asked for by name.
export const visiblePacks=(kind,adult=adultOn(),labs=false)=>
  libraryPacks.filter(pack=>pack.kind===kind&&(adult||!pack.adult)&&!!pack.labs===labs)
export const hasAdultPacks=libraryPacks.some(pack=>pack.adult)

const loaded=new Map()
export async function fetchPack(pack,{adult=adultOn(),get=fetch,base=import.meta.env?.BASE_URL||'./'}={}){
  if(pack.adult&&!adult)throw Error('Turn on 18+ content in Settings first.')
  const response=await get(base+packPath(pack),{mode:'same-origin',redirect:'error',
    headers:pack.adult?{[adultHeader]:adultValue}:{}})
  if(!response.ok)throw Error('Library pack is unavailable.')
  const bytes=await response.arrayBuffer()
  if(bytes.byteLength!==pack.bytes||await digest(bytes)!==pack.sha256)throw Error('Library pack failed verification.')
  return parsePack(pack.kind,new Uint8Array(bytes))
}
export async function libraryEntries(kind,{labs=false}={}){
  const packs=visiblePacks(kind,adultOn(),labs)
  const read=await Promise.all(packs.map(pack=>{
    if(!loaded.has(pack.sha256))loaded.set(pack.sha256,fetchPack(pack).catch(error=>{loaded.delete(pack.sha256);throw error}))
    return loaded.get(pack.sha256)
  }))
  return read.flatMap(pack=>pack.entries)
}
