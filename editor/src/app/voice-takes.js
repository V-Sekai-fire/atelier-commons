// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Takes of one song. A recording keeps its original audio, so another performer
// can take it over without a new upload. Every version stays in the project.
import {performances} from '../../services/performances.mjs'

export const performerName=id=>performances.find(p=>p.id===id)?.name??''
// The first take of a song names it; its other versions point back to that take.
export const sourceOf=item=>item.source??item.id
export function versionOf(takes,item,performance){
  return takes.find(([,take])=>sourceOf(take)===sourceOf(item)&&take.performance===performance)?.[0]
}
// The upload again, from the audio that is stored after a take's animation.
export const originalFile=(clip,item)=>new File([clip.audioBytes],item.name,{type:item.mime})
