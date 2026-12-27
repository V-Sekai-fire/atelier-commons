// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The 3D preview datasource: viewport display and point controls only.
// Intern fields come from custom-intern-dom.js; this module renders no
// solver settings of its own.
import {h,div,span,select,attr,toggle} from './ui.js'
import {line,range,fold} from './custom-intern-dom.js'

function color(label,value,change){
  const input=attr(h('input'),{type:'color','aria-label':label})
  input.value=value
  input.oninput=()=>change(input.value)
  return h('label','scan-tint',input,span('',label))
}
export function viewFields(store,invalidate){
  const setter=key=>v=>{store[key]=v;invalidate()}
  return fold('Viewport display',
    line('Draw order',select('Draw order',[['depth','Surface depth'],['scan','Scan on top'],['guide','Model on top']],store.style,setter('style'),'slim')),
    div('scan-colors',color('Scan',store.scanColor,setter('scanColor')),color('Model',store.guideColor,setter('guideColor'))),
    range('Scan opacity',store.opacity,setter('opacity')),range('Model opacity',store.guideOpacity,setter('guideOpacity')),
    toggle('Show topology',store.wire,setter('wire')))
}
export function pointFields(store,invalidate){
  const setter=key=>v=>{store[key]=v;invalidate()}
  return div('scan-stack',
    toggle('Show all preset points',store.showAll,setter('showAll')),
    toggle('Show connecting lines',store.lines,setter('lines')),
    range('Marker size',store.pointSize,setter('pointSize'),{min:.1,max:5,step:.1,unit:'×'}),
    div('scan-colors',color('Scan points',store.pinColor,setter('pinColor')),color('Model points',store.markerColor,setter('markerColor'))))
}
