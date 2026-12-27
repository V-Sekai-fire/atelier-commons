// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The intern datasource: the DOM rendering of the intern string category
// (custom-intern.js). Freeform strings as text inputs, categories as
// selects, numerics as number inputs and sliders. Transports call these;
// they never build the widgets themselves.
import {customDefaults,refinementDefaults,scheduleKeys,faceDefaults,faceScheduleKeys} from '../conform/custom/index.js'
import {h,div,span,select,attr,button,toggle,info,fmt} from './ui.js'
import {numeric as numericField,isNumericValue} from './custom-intern.js'

export function freeform(label,initial,change,{maxlength}={}){
  const input=attr(h('input','scan-num'),{type:'text','aria-label':label,...(maxlength?{maxlength}:{})})
  input.value=initial
  input.onchange=()=>{change(input.value);initial=input.value}
  input.onkeydown=e=>{
    if(e.key==='Enter')input.blur()
    if(e.key==='Escape'){e.preventDefault();input.value=initial;input.blur()}
  }
  return input
}
export const line=(name,el)=>div('scan-row',span('',name),el)
export function category(label,options,value,change,cls=''){
  return select(label,options,value,change,cls)
}
export function numeric(label,initial,change,opts={}){
  const field=numericField(label,initial,opts)
  const input=attr(h('input','scan-num'),{type:'number','aria-label':label,step:field.step,min:field.min,max:field.max})
  input.value=initial
  input.onchange=()=>{
    const value=input.valueAsNumber
    if(!isNumericValue(field,value)){input.value=field.value;return}
    field.value=value;change(value)
  }
  input.onkeydown=e=>{
    if(e.key==='Enter')input.blur()
    if(e.key==='Escape'){e.preventDefault();input.value=field.value;input.blur()}
  }
  return input
}
export function range(label,value,change,{min=0,max=1,step=.01,unit='%'}={}){
  const input=attr(h('input','track'),{type:'range','aria-label':label,min,max,step})
  input.value=value
  const text=v=>unit==='%'?Math.round(v*100)+unit:fmt(v,1)+unit
  const reading=span('scan-reading',text(value))
  input.oninput=()=>{reading.textContent=text(+input.value);change(+input.value)}
  return div('scan-range',span('',label),input,reading)
}
export const fold=(name,...children)=>h('details','scan-fold',h('summary','',name),div('scan-stack',children))
const schedules={icp:'Surface',icpTol:'Match threshold',normalCompat:'Normal match',keypoint:'Landmarks',regGlobal:'Global shape',regLocal:'Local shape',regProportions:'Proportions',regPose:'Pose',modelRegularization:'Face model',patchSmoothness:'Patch smoothness'}
const curves=[['0','Fixed'],['1','Linear'],['2','Quadratic'],['3','Log']]
const refineLabels={iterations:'Iterations',vertexWeight:'Surface weight',keypoint:'Landmark weight',laplacian:'Laplacian smoothing',strain:'Strain',bending:'Bending',vertexReg:'Vertex regularization',icpTol:'Match threshold'}
const int={integer:true,max:100,step:1}
const iteration=(label,model,key,changed,opts)=>line(label,numeric(label,model[key],v=>{model[key]=v;changed()},opts))
function weights(settings,keys,changed,prefix=''){
  const table=div('scan-table',span('','Weight'),span('','Start'),span('','End'),span('','Curve'))
  for(const key of keys){
    const max=key==='normalCompat'?1:10000,name=prefix+schedules[key]
    const num=(suffix,label)=>numeric(name+' '+label,settings[key+suffix],v=>{settings[key+suffix]=v;changed()},{max})
    const end=num('End','end')
    const curve=category(name+' curve',curves,settings[key+'Curve'],value=>{
      settings[key+'Curve']=+value;end.disabled=!+value;changed()
    },'slim')
    end.disabled=!settings[key+'Curve']
    table.append(span('',schedules[key]),num('','start'),end,curve)
  }
  return table
}
export function faceFields(store,changed,redraw){
  const f=store.faceSettings
  return fold('Face solver',
    iteration('Face iterations',f,'iterations',changed,int),
    iteration('Damping',f,'lmDamping',changed,{max:100}),
    weights(f,faceScheduleKeys,changed,'Face '),
    button('Reset face settings',()=>{store.faceSettings={...faceDefaults};changed();redraw()},'RotateCcw','link'))
}
export function manualFields(store,changed,redraw){
  const settings=store.settings
  const table=weights(settings,scheduleKeys,changed)
  const field=(label,key,opts)=>iteration(label,settings,key,changed,opts)
  return div('scan-stack',field('Body iterations','iterations',int),field('Pose chain','poseChain',{max:100}),
    toggle('Symmetric solution',settings.symmetry,on=>{settings.symmetry=on;changed()}),
    table,
    fold('Neck seam',toggle('Smooth neck seam',settings.applyNeckSeamSmoothing,v=>{settings.applyNeckSeamSmoothing=v;changed()}),
      field('Seam iterations','seamIterations',int),field('Smoothing strength','seamLaplacian',{max:2}),field('Seam rings','seamRings',int)),
    button('Reset manual settings',()=>{store.settings={...customDefaults};changed();redraw()},'RotateCcw','link'))
}
export function refinementFields(store,changed,redraw){
  return fold('Vertex refinement',
    Object.keys(refineLabels).map(k=>iteration(refineLabels[k],store.refinement,k,changed,k==='iterations'?int:{})),
    info('Refine keeps the current shape and pose controls. It recomputes surface offsets from the scan.'),
    button('Reset refinement',()=>{store.refinement={...refinementDefaults};changed();redraw()},'RotateCcw','link'))
}
