// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {attr,button,div,h,info,span,titleRow,toggle} from './ui.js'
import {adultOn,hasAdultPacks,libraryEntries,setAdult,visiblePacks} from '../content/pack-library.js'
import './library-section.css'

const shown=48
// A blank entry keeps its card, greyed, so the library shows what is missing.
function entryCard(entry,apply,error){
  const blank=entry.state==='blank'
  const label=entry.name.en+(blank?' · Not ready':entry.partial?' · Some pieces missing':'')
  const card=button('',async()=>{
    card.disabled=true
    try{await apply(entry)}catch(e){error(e)}finally{card.disabled=false}
  },'','pack-entry',label)
  attr(card,{'aria-label':label})
  card.disabled=blank
  const swatches=(entry.style?.palette??[]).map(value=>{const dot=span('pack-swatch');dot.style.background=value;return dot})
  card.append(span('pack-name',entry.name.en),blank?span('hint','Not ready'):div('pack-swatches',swatches))
  return card
}

export function librarySection(ctx,kind,title,apply){
  const root=div('stack pack-section')
  if(!visiblePacks(kind).length){root.hidden=true;return root}
  const status=attr(info('Loading…'),{role:'status'})
  const grid=div('pack-grid')
  const search=attr(h('input'),{type:'search',placeholder:'Search '+title.toLowerCase(),'aria-label':'Search '+title.toLowerCase(),autocomplete:'off'})
  let entries=[]
  function draw(){
    const words=search.value.trim().toLowerCase().split(/\s+/).filter(Boolean)
    const found=entries.filter(e=>{
      const text=[e.name.en,e.name.zh??'',...e.tags,e.style?.family??''].join(' ').toLowerCase()
      return words.every(word=>text.includes(word))
    })
    grid.replaceChildren(...found.slice(0,shown).map(e=>entryCard(e,apply,error=>ctx.error(error))))
    const waiting=entries.filter(e=>e.state==='blank').length
    status.textContent=(found.length>shown?shown+' of '+found.length+' shown. Search to narrow the list.':found.length+' found.')+
      (waiting?' '+waiting+' not ready yet.':'')
  }
  search.oninput=draw
  root.append(titleRow(title),search,status,grid)
  libraryEntries(kind).then(list=>{entries=list;if(root.isConnected)draw()}).catch(error=>{status.textContent=error.message})
  return root
}

// Off for everyone until they confirm. The choice stays in this browser.
export function adultSetting(changed=()=>{}){
  if(!hasAdultPacks)return null
  const box=toggle('Show 18+ content',adultOn(),on=>{
    if(on&&!window.confirm('This shows adult poses, outfits and characters. Are you 18 or older, and of legal age for adult content where you live?')){
      const input=box.querySelector('input')
      if(input)input.checked=false
      return
    }
    setAdult(on)
    changed(on)
  })
  return div('setting-check',box,info('Adds the adult part of the library in this browser. Off by default.'))
}
