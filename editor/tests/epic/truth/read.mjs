// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'
import {Quaternion,Vector3} from 'three'
import {transfer} from '../../../src/epic/soft-body.js'

// The recorded files never change. A new record is a new file and a reason.
export const hashes={
  'truth.txt':'0023b03cc4f239929241da895ddc81d0936eca24dc439e1e53f4209fd0acdf3c',
  'later.txt':'ebb2ffa5f3ddd9fd641ef8c29926eddfd9831a9542b34aa1164cf61e785d724b',
  'before.txt':'95804789c5cc933dadf34f2842ce82f4c378387bd034a8bee9cb393c0b32aab3'
}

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
    at=start+1+Number(frames)
    const cages=row=>{
      const v=lines[start+row].split(' ').map(n=>n/1e6)
      return Array.from({length:v.length/54},(_,c)=>Array.from({length:27},(_,i)=>i<9?new Vector3():new Vector3().fromArray(v,54*c+3*(i-9))))
    }
    found.set(name,{
      settleCages(p,all){
        const upright=cages(0),q=new Quaternion()
        all.forEach((c,n)=>{c.upright=upright[n];transfer(c,p,c.upright,q,true)})
        return all
      },
      cageMotion(body,rest,all){
        const q=new Quaternion()
        let frame=0
        return {stats:()=>[],apply({rotations,positions}){
          const now=cages(++frame)
          all.forEach((c,n)=>transfer(c,positions,now[n],q.fromArray(rotations),false))
        }}
      }
    })
  }
  return found
}
