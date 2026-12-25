// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A pack that parses can still name a joint, garment or slider this editor
// does not have. Check every entry against the editor's own registries, and
// build each outfit the way the editor will.
import {profile} from '../motion/retarget-data.js'
import {semantics} from '../head/catalog.js'
import {fabrics,editRegion,setFabric,createWardrobe} from '../clothing/wardrobe.js'
import {addGarmentPreset,garmentPresets} from '../clothing/atelier.js'
import {isReady} from './library-packs.js'

export const jointNames=new Set(profile.source.map(([name])=>name))
const sliders=new Set(semantics.map(([,id])=>id))
const presets=new Set(garmentPresets.filter(p=>!p.accessory).map(p=>p.id))

// The same steps wear the outfit in the editor, so an outfit that builds here builds there.
export function buildOutfit(entry){
  const state={look:{},wardrobe:createWardrobe()}
  for(const {preset,fabric,edits} of entry.pieces){
    const item=addGarmentPreset(state,preset)
    if(fabric)setFabric(item,'whole',fabric)
    for(const {region,group,property,value} of edits)editRegion(item,region,group,property,value)
  }
  return state.wardrobe
}

export function checkPack(kind,pack,known={}){
  const fail=(entry,message)=>{throw Error(entry.id+': '+message)}
  for(const entry of pack.entries.filter(isReady)){
    if(kind==='poses'){
      for(const name of Object.keys(entry.turns))if(!jointNames.has(name))fail(entry,'unknown joint '+name)
      if(entry.partner){
        const other=pack.entries.find(e=>e.id===entry.partner)
        if(!other||other.partner!==entry.id)fail(entry,'partner '+entry.partner+' does not name it back')
      }
    }else if(kind==='outfits'){
      for(const {preset,fabric} of entry.pieces){
        if(!presets.has(preset))fail(entry,'unknown garment '+preset)
        if(fabric&&!Object.hasOwn(fabrics,fabric))fail(entry,'unknown fabric '+fabric)
      }
      try{buildOutfit(entry)}catch(error){fail(entry,error.message)}
    }else{
      for(const id of Object.keys(entry.face))if(!sliders.has(id))fail(entry,'unknown face slider '+id)
      for(const [field,ids] of [['outfit',known.outfits],['pose',known.poses]]){
        const ref=entry[field]
        if(!ref||!ids)continue
        const target=ids.get(ref)
        if(!target)fail(entry,field+' '+ref+' is not in the library')
        // A character open to everyone may not lead to an entry behind the gate.
        if(target.adult&&!entry.adult)fail(entry,field+' '+ref+' is behind the 18+ gate')
        if(target.state!=='ready')fail(entry,field+' '+ref+' is blank')
      }
    }
  }
}
