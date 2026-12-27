// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Emit the intern catalog as atelierd's seed document. The catalog is
// data for the generic store; the rules that validate it stay client-side.
//   node editor/scripts/emit-intern-seed.mjs <output.json>
import {writeFileSync} from 'node:fs'
import {internService} from '../services/intern.mjs'

const out = process.argv[2]
if(!out) throw Error('Usage: node editor/scripts/emit-intern-seed.mjs <output.json>')
const layers=[]
internService.configureServer({middlewares:{use:(path,handler)=>layers.push({path,handler})}})
// Drive the GET / handler through a stub response to capture the seed.
const handler = layers.find(l=>l.path==='/api/intern').handler
let captured=''
const res = {setHeader(){}, set statusCode(code){}, end(body){captured=body}}
const req = {method:'GET', url:'/'}
await handler(req,res)
writeFileSync(out,captured)
console.log('seed written to',out)
