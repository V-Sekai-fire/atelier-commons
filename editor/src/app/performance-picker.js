// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Swatches for how a recording is performed. Shared by the lip sync panel
// (Momentum Human Rig) and the voice panel (MetaHuman).
import {attr,div,h,pressed,span} from './ui.js'
import {defaultPerformance,performances} from '../../services/performances.mjs'

// Each face shows the brows, lids and mouth that the performance is known by.
const faces={
  tender:['M9 13q4-4 8-4M31 9q4 0 8 4','M11 19h5M32 19h5','M19 32q5-4 10 0q-5 6-10 0z'],
  uplifting:['M9 10q4-5 8-3M31 7q4-2 8 3','M13.5 17v3M34.5 17v3','M15 28h18q-2 12-9 12t-9-12z'],
  soulful:['M9 14q3-1 8-5M31 9q5 4 8 5','M11 19q2.5 2 5 0M32 19q2.5 2 5 0','M18 34q0-6 6-6t6 6t-6 6t-6-6z'],
  playful:['M9 12q4-3 8-1M31 8q4-3 8 0','M11 19q2.5-3 5 0M32 19q2.5-3 5 0','M13 29q11 4 22 0q-3 9-11 9t-11-9z'],
  gritty:['M9 9l8 5M31 14l8-5','M11 19h5M32 19h5','M14 31h20l-2 6H16zM20 31v6M24 31v6M28 31v6']
}
const svg='http://www.w3.org/2000/svg'
function face(id){
  const el=attr(document.createElementNS(svg,'svg'),{viewBox:'0 0 48 48','aria-hidden':'true'})
  for(const d of faces[id])el.append(attr(document.createElementNS(svg,'path'),{d}))
  return el
}

// One per panel owner, so the choice for the next upload outlives a panel redraw.
// With a take, the swatches show who performs it and `pick` hands it to another.
export function performancePicker(){
  let chosen=defaultPerformance
  function element(take,pick){
    if(take?.performance)chosen=take.performance
    const hint=span('hint')
    const swatches=performances.map(({id,name,hint:about})=>{
      const el=h('button','performance-swatch',face(id),span('',name))
      el.type='button'
      el.title=about
      el.onclick=()=>{
        if(take?.performance===id)return
        chosen=id
        if(take)pick(id)
        else apply()
      }
      return [id,el]
    })
    function apply(){
      const shown=take?take.performance:chosen
      for(const [id,el] of swatches)pressed(el,id===shown)
      hint.textContent=performances.find(p=>p.id===shown)?.hint??'Baked by an earlier version. Choose a performer to move the whole face.'
    }
    apply()
    return div('performance-picker',h('h4','','Performer'),
      attr(div('performance-swatches',swatches.map(([,el])=>el)),{role:'group','aria-label':'Performer'}),hint)
  }
  return {element,get value(){return chosen}}
}
