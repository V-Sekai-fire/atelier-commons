// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The performers a character can borrow for a recording. The names are ours. scripts/speech/a2f.py bakes them
// by id. They are the five that real singers are closest to, most common first:
// 65 filmed songs were compared with everything the voice model can perform.
export const performances=Object.freeze([
  {id:'tender',name:'Nadia',hint:'Tender, a little fragile'},
  {id:'uplifting',name:'Theo',hint:'Uplifting, bright and wide open'},
  {id:'soulful',name:'Amara',hint:'Soulful, full of feeling'},
  {id:'playful',name:'Milo',hint:'Playful, a smile behind every word'},
  {id:'gritty',name:'Remy',hint:'Gritty, tense and raw'}
].map(Object.freeze))
export const defaultPerformance=performances[0].id
export const isPerformance=id=>performances.some(p=>p.id===id)
