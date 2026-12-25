// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Record the samples that the soft tissue is judged against:
//   node tests/epic/truth/record.mjs <file>          about four minutes
// The README tells what the file holds and when it may be made again.
import {writeFile} from 'node:fs/promises'
import {Quaternion,Vector3} from 'three'
import {scenes,later,settings,play} from '../torso-scenes.mjs'
import {build,world} from './solve.mjs'

const [file]=process.argv.slice(2)
const flat=cages=>cages.flatMap(c=>c.slice(9).flatMap(v=>v.toArray()))
// The resting shape must not depend on the size of the steps to it. Lying on
// the side, since standing is the sculpt itself.
function check_rest(s){
  const side=new Quaternion().setFromAxisAngle(new Vector3(0,0,1),Math.PI/2),still=new Vector3()
  const [a,b]=[1/12000,1/48000].map(h=>{
    const {cages}=s.make(settings[s.config]),w=world(cages)
    w.settle(side,still,h)
    return flat(cages.map((_,n)=>w.offsets(n)))
  })
  const apart=Math.max(...a.map((v,i)=>Math.abs(v-b[i])))
  if(apart>1e-7)throw Error(s.name+' rests in two places, '+apart+' m apart')
}

// Whole micrometres as plain text.
const line=values=>values.map(v=>Math.round(v*1e6)||0).join(' ')+'\n'
let text=''
for(const s of [...scenes,...later]){
  check_rest(s)
  const frames=[]
  play(build(6400,all=>frames.push(flat(all))),s.make,s.config,s.motion)
  text+=s.name+' '+frames.length+'\n'+frames.map(line).join('')
  console.log(s.name,frames.length)
}
await writeFile(file,text)
