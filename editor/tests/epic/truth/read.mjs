// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {Vector3} from 'three'
import {transfer} from '../../../src/epic/soft-body.js'

// The recorded file never changes. A new record is a new file and a reason.
export const hashes={'truth.txt':'ae6c0ee63768c075879cac060bdcdef6c410122185941dac5494db161955dd08'}

// The recording as a stand-in for soft-body.js, scene by scene.
export function recorded(file){
  // A checkout on Windows may add carriage returns.
  const text=readFileSync(new URL(file,import.meta.url),'utf8').replaceAll('\r','')
  const hash=createHash('sha256').update(text).digest('hex')
  if(hash!==hashes[file])throw Error(file+' is not the recorded file: '+hash)
  const lines=text.split('\n'),found=new Map()
  let at=0
  while(lines[at]){
    const [name,frames]=lines[at].split(' '),start=at+1
    at=start+Number(frames)
    found.set(name,{cageMotion(body,rest,all){
      let frame=0
      return {stats:()=>[],apply({positions}){
        const v=lines[start+frame++].split(' ').map(n=>n/1e6)
        all.forEach((c,n)=>transfer(c,positions,Array.from({length:27},(_,i)=>i<9?new Vector3():new Vector3().fromArray(v,54*n+3*(i-9)))))
      }}
    }})
  }
  return found
}
