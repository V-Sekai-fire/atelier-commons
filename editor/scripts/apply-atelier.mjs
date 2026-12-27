// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Apply an .atelier project to the companion: its thumbnail goes to the
// VIS (the only modality the TUI cannot show), its identity goes into
// the intern freeform note, and its wardrobe is reported. Asset blobs
// are scene chunks (5IAH / FAC1), not GLBs, so they are listed, not
// rendered. Usage: node scripts/apply-atelier.mjs <file.atelier> [origin]
import {readFileSync} from 'node:fs'
import {inflateRawSync} from 'node:zlib'

const [path,originArg] = process.argv.slice(2)
if(!path) throw Error('Usage: node scripts/apply-atelier.mjs <file.atelier> [origin]')
const origin = originArg || 'https://atelier-tui.local'
const base = 'http://127.0.0.1:5868'

function unzip(buffer){
  const eocd = buffer.lastIndexOf(Buffer.from([0x50, 0x4b, 0x05, 0x06]))
  const count = buffer.readUInt16LE(eocd + 10)
  const offset = buffer.readUInt32LE(eocd + 16)
  const files = new Map()
  let cursor = offset
  for(let i = 0; i < count; i++){
    const nameLen = buffer.readUInt16LE(cursor + 28)
    const extraLen = buffer.readUInt16LE(cursor + 30)
    const commentLen = buffer.readUInt16LE(cursor + 32)
    const localOffset = buffer.readUInt32LE(cursor + 42)
    const name = buffer.toString('utf8', cursor + 46, cursor + 46 + nameLen)
    const method = buffer.readUInt16LE(cursor + 10)
    const size = buffer.readUInt32LE(cursor + 20)
    const dataOffset = localOffset + 30 + buffer.readUInt16LE(localOffset + 26) + buffer.readUInt16LE(localOffset + 28)
    files.set(name, method === 0 ? buffer.subarray(dataOffset, dataOffset + size) : inflateRawSync(buffer.subarray(dataOffset, dataOffset + size)))
    cursor += 46 + nameLen + extraLen + commentLen
  }
  return files
}

async function call(path, method = 'GET', body, headers = {}){
  const res = await fetch(base + path, {method, headers: {origin, 'content-type': 'application/json', ...headers}, body: body === undefined ? undefined : JSON.stringify(body)})
  if(!res.ok) throw Error('Companion answered ' + res.status + ' for ' + path)
  return res
}

const files = unzip(readFileSync(path))
const project = JSON.parse(files.get('project.json').toString('utf8'))
const wardrobe = JSON.parse(files.get('wardrobe.json').toString('utf8'))

const pair = await (await call('/v1/native-pair', 'POST', {origin})).json()
const token = pair.token
if(!token) throw Error('Companion did not pair.')

const thumb = files.get('thumbnail.jpg')
await fetch(base + '/api/vis/picked-image', {method: 'POST', headers: {origin, 'content-type': 'image/jpeg', authorization: 'Bearer ' + token, 'x-vis-name': 'Petite 07 thumbnail'}, body: thumb})
await call('/api/intern/freeform/note', 'POST', {value: `${project.name} · ${project.engine} · preset ${project.preset} · pose ${project.pose} · wardrobe ${wardrobe.items.length} items`}, {authorization: 'Bearer ' + token})
await call('/api/intern/project', 'POST', {detail: project.detail}, {authorization: 'Bearer ' + token})
const countNumbers = (node) => Object.values(node).reduce((n, v) => n + (typeof v === 'number' ? 1 : v && typeof v === 'object' ? countNumbers(v) : 0), 0)
console.log(`Loaded ${countNumbers(project.detail)} project parameters`)
// Visible wardrobe items become named fabric markers on the pattern plane.
let slot = 0
for(const item of wardrobe.items.filter(i => i.visible)){
  await call('/api/fabric', 'POST', {action: 'add', entity: {type: 'circle', name: item.name, center: {x: slot * 8, y: 0}, r: 2}}, {authorization: 'Bearer ' + token})
  slot++
}
console.log(`Wardrobe: ${slot} visible items marked on the fabric plane`)

console.log(`Applied ${project.name} (${project.engine}, preset ${project.preset}, pose ${project.pose})`)
console.log('VIS: thumbnail shown. Intern note updated.')
for(const item of wardrobe.items) console.log(`  wardrobe ${item.type}: ${item.name} (visible: ${item.visible})`)
for(const name of files.keys()) if(name.startsWith('assets/')) console.log(`  asset ${name} (${files.get(name).length} bytes, magic ${files.get(name).subarray(0, 4).toString('ascii')})`)
