// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Record the samples that the soft tissue is judged against:
//   node tests/epic/truth/record.mjs truth <file>          about ten minutes
//   node tests/epic/truth/record.mjs later <file>          two minutes
//   node tests/epic/truth/record.mjs before <file> <folder>
// `before` plays the solver that AVBD replaced; put soft-body.js and tissue.js
// of commit 43dac2eb, unchanged, in <folder> below editor/ so that they find
// three.js. The README tells what the files hold.
import {readFile,writeFile,rm} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {scenes,later,settings,play} from '../torso-scenes.mjs'
import {build} from './solve.mjs'

const [kind,file,folder]=process.argv.slice(2)
const familiar=['hips-walk','chest-walk','chest-bounce']

async function former(record){
  const source=await readFile(join(folder,'soft-body.js'),'utf8')
  const line='for(let i=0;i<cages.length;i++)transfer('
  if(!source.includes(line))throw Error('Not the solver of 43dac2eb')
  const copy=resolve(folder,'soft-body-recorded.js')
  await writeFile(copy,source.replace(line,'globalThis.recordCages(sim.map(s=>s.offsets()));'+line))
  globalThis.recordCages=record
  const module=await import(pathToFileURL(copy))
  await rm(copy)
  return module
}

const flat=cages=>cages.flatMap(c=>c.slice(9).flatMap(v=>v.toArray()))
// The resting shape must not depend on the size of the steps to it.
function check_rest(s){
  const [a,b]=[200,1600].map(n=>{
    const {cages,positions}=s.make(settings[s.config])
    build(n).settleCages(positions,cages)
    return flat(cages.map(c=>c.upright))
  })
  const apart=Math.max(...a.map((v,i)=>Math.abs(v-b[i])))
  if(apart>1e-8)throw Error(s.name+' rests in two places, '+apart+' m apart')
}

// Whole micrometres as plain text.
const line=values=>values.map(v=>Math.round(v*1e6)||0).join(' ')+'\n'
let text=''
for(const s of kind==='later'?later:scenes){
  if(kind==='before'&&!familiar.includes(s.name))continue
  if(kind!=='before')check_rest(s)
  const frames=[]
  let upright
  const record=all=>frames.push(flat(all))
  const solver=kind!=='before'?build(1600,record):await former(record)
  play(solver,settings=>{
    const scene=s.make(settings)
    upright=scene.cages
    return scene
  },s.config,s.motion)
  text+=s.name+' '+frames.length+'\n'+line(flat(upright.map(c=>c.upright)))+frames.map(line).join('')
  console.log(s.name,frames.length)
}
await writeFile(file,text)
