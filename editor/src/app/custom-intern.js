// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The intern string category: freeform strings, categories and numerics,
// as data. Pure: no DOM, no framework. The datasource in
// custom-intern-dom.js renders these; transports never touch it directly.
export const freeform=(label,value)=>({kind:'freeform',label,value})
export const category=(label,options,value)=>({kind:'category',label,options,value})
export const numeric=(label,value,{min=0,max=1000,step='any',integer=false}={})=>
  ({kind:'numeric',label,value,min,max,step,integer})
export function isNumericValue(field,value){
  return Number.isFinite(value)&&value>=field.min&&value<=field.max&&(!field.integer||Number.isInteger(value))
}
// The last accepted value, or the field's value when the new one is refused.
export function clampNumeric(field,value){
  return isNumericValue(field,value)?value:field.value
}
export function isCategoryValue(field,id){
  return field.options.some(([key])=>String(key)===String(id))
}
// The editor's tab order (frame.js), left to right. Intern fields belong
// to a tab by their label: body and face settings, refinement under Pose,
// and the shared schedule categories under Body.
export const TABS=['Body','Face','Eyes','Hair','Hands','Feet','Style','Clothing','Pose','Dynamics','Animation']
export function tabOf(label){
  if(label.startsWith('body:'))return 'Body'
  if(label.startsWith('face:'))return 'Face'
  if(label.startsWith('refinement:'))return 'Pose'
  return 'Body'
}
