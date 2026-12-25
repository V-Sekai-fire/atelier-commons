// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Library packs hold many small entries in one verified file. An entry is
// parameters only: no geometry, code, URL or picture. A blank entry keeps its
// place in the library and carries no parameters at all.
import {z} from 'zod'

export const packFormats={poses:'atelier-poses-1',outfits:'atelier-outfits-1',characters:'atelier-characters-1'}
export const packKinds=Object.keys(packFormats)
export const maxPackBytes=8*1024*1024
export const poseBases=['a','t','relaxed','stride','squat','contrapposto','reach']

const number=(min,max)=>z.number().min(min).max(max)
const label=z.string().trim().min(1).max(96).regex(/^[^\x00-\x1f\x7f]+$/)
const names=z.strictObject({zh:label.optional(),en:label})
const tag=z.string().regex(/^[a-z0-9][a-z0-9-]{0,39}$/)
const color=z.string().regex(/^#[\da-f]{6}$/)
const entryId=prefix=>z.string().regex(new RegExp('^'+prefix+'-[0-9]{4}$'))
const style=z.strictObject({rendering:z.literal('atelier'),family:tag,palette:z.array(color).max(8).default([])})
// A joint's turn is a unit quaternion [x,y,z,w] in its own rest frame, one sign only.
const turn=z.tuple([number(-1,1),number(-1,1),number(-1,1),number(0,1)])
  .refine(q=>Math.abs(Math.hypot(...q)-1)<1e-4,'A joint turn must be a unit quaternion.')
const joint=z.string().regex(/^[a-z][a-z0-9_]{1,39}$/)
const common={name:names,tags:z.array(tag).max(16).default([]),adult:z.boolean()}
const blank=id=>z.strictObject({id,state:z.literal('blank'),...common})
const either=(id,ready)=>z.discriminatedUnion('state',[z.strictObject({id,state:z.literal('ready'),...common,...ready}),blank(id)])

const pose=either(entryId('pose'),{
  base:z.enum(poseBases),
  turns:z.record(joint,turn).refine(map=>Object.keys(map).length>0&&Object.keys(map).length<=160,'Give 1 to 160 joints.'),
  fit:z.enum(['solved','ground','hand']),residual:number(0,1000).optional(),
  // A pair pose names the other half and where that half stands, in metres and degrees about the vertical.
  partner:entryId('pose').optional(),placement:z.tuple([number(-3,3),number(-3,3),number(-3,3),number(-180,180)]).optional()
})
const edit=z.strictObject({region:z.string().regex(/^[a-zA-Z][a-zA-Z0-9]{0,31}$/),group:z.enum(['material','fit','physical','contact']),
  property:z.string().regex(/^[a-zA-Z][a-zA-Z0-9]{0,31}$/),value:z.union([number(-1e4,1e4),z.string().max(32),z.boolean()])})
const piece=z.strictObject({preset:z.string().regex(/^[a-zA-Z][a-zA-Z0-9]{0,31}$/),fabric:z.string().regex(/^[a-z]{2,16}$/).optional(),
  edits:z.array(edit).max(32).default([])})
const outfit=either(entryId('outfit'),{style,pieces:z.array(piece).min(1).max(32),partial:z.boolean().default(false)})
const character=either(entryId('character'),{
  style,height:number(120,220),targets:z.record(z.string().regex(/^[0-9]{1,2}$/),number(-1000,1000)).default({}),
  face:z.record(z.string().regex(/^[a-zA-Z][a-zA-Z0-9]{0,31}$/),number(-100,100)),
  look:z.strictObject({skin:color.optional(),hairColor:color.optional()}).default({}),
  outfit:entryId('outfit').optional(),pose:entryId('pose').optional()
})
const entries={poses:pose,outfits:outfit,characters:character}
const packSchema=Object.fromEntries(packKinds.map(kind=>[kind,z.strictObject({
  format:z.literal(packFormats[kind]),id:z.string().regex(/^[a-z0-9][a-z0-9-]{0,63}$/),version:z.int().positive(),adult:z.boolean(),labs:z.boolean().default(false),
  entries:z.array(entries[kind]).min(1).max(4096)
}).superRefine((pack,ctx)=>{
  const fail=message=>ctx.addIssue({code:'custom',message})
  const seen=new Set()
  for(const entry of pack.entries){
    if(seen.has(entry.id))return fail('Duplicate entry '+entry.id+'.')
    seen.add(entry.id)
    // The gated set is a separate file, so one flag out of place would ship it to everyone.
    if(entry.adult!==pack.adult)return fail('Entry '+entry.id+' does not belong in this pack.')
    // Finished and unfinished work never share a file.
    if((entry.state==='blank')!==pack.labs)return fail('Entry '+entry.id+(pack.labs?' is finished and does not belong in Labs.':' is not finished. Put it in Labs.'))
    if(entry.partial)return fail('Entry '+entry.id+' lacks pieces and cannot ship as finished.')
    if(entry.partner&&(entry.partner===entry.id||!entry.placement))return fail('Pair pose '+entry.id+' needs a partner and a placement.')
  }
})]))

// Entries are remade here, so nothing on a label may name where a reference came from.
const leak=/charadb|anhao|giaaibusi|taki[_ ]?auto|shisei|gallery|ギア|たき|\b[a-z]{3}-[0-9]{4}\b|char_[0-9]+|\b[po][0-9]{3}\b|https?:/i
// Ai is also a given name.
const machine=/\bAI\b/
export function sourceLeak(pack){
  const texts=[pack.id,...pack.entries.flatMap(entry=>[entry.id,entry.name.en,entry.name.zh??'',...entry.tags,entry.style?.family??''])]
  return texts.find(text=>leak.test(text)||machine.test(text))??null
}

export function readPack(kind,input){
  if(!Object.hasOwn(packSchema,kind))throw Error('Unknown library pack kind.')
  const result=packSchema[kind].safeParse(input)
  if(!result.success){
    const issue=result.error.issues[0]
    throw Error('Invalid library pack '+(issue.path.join('.')||kind)+'. '+issue.message)
  }
  const found=sourceLeak(result.data)
  if(found)throw Error('Library pack label names a source: '+found)
  return result.data
}
export function parsePack(kind,bytes){
  if(bytes.byteLength>maxPackBytes)throw Error('Library pack is too large.')
  let data
  try{data=JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes))}catch{throw Error('Library pack is not valid JSON.')}
  return readPack(kind,data)
}
export const packKind=format=>packKinds.find(kind=>packFormats[kind]===format)??null
export const isReady=entry=>entry.state==='ready'
