// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {attr,button,div,h,info,titleRow} from '../app/ui.js'
import {starters} from './starter.js'

const source=import.meta.env.BASE_URL+'hair-solver/NOTICE.txt'

// Start from a mesh, or from one of our own shapes when there is none.
export function meshPanel({open,start,current}){
  const link=attr(h('a','','AnyHair'),{href:source,target:'_blank',rel:'noopener'})
  const about=info('')
  about.append(link,' turns a 3D model of the hair into strands you can edit. It runs in this browser and sends nothing away.')
  const shapes=div('groom-row groom-starters',...Object.entries(starters).map(([id,{label}])=>
    button(label,()=>start(id),'Scissors','secondary')))
  return div('stack',...(current?[current]:[]),
    titleRow('Make hair from a mesh'),about,
    button('Open a hair mesh',open,'Upload','primary fill','Open a GLB or OBJ file of the hair alone'),
    info('It needs a GLB or OBJ file of the hair alone, without the head. Locks modelled as closed shapes work best. Flat hair cards do not have the volume it needs.'),
    titleRow('No mesh yet?'),
    info('Start from one of our shapes. It becomes strands in about a minute, ready to cut, comb and color.'),shapes)
}
