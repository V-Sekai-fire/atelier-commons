// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// HAIR_BROWSER=1 node --test tests/hair-studio/hair-mesh-page.test.mjs
// Set HAIR_BROWSER_CHANNEL=msedge on a computer without Chrome, and
// HAIR_SHOTS to a folder to keep a picture of every step.
import test from 'node:test'
import assert from 'node:assert/strict'
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs'
import {join} from 'node:path'
import {unzipSync} from 'fflate'
import {knownLocks} from './truth/locks.mjs'

function objText(){
  const {positions,indices}=knownLocks(),lines=[]
  for(let i=0;i<positions.length;i+=3)lines.push('v '+Array.from(positions.subarray(i,i+3),x=>x.toFixed(5)).join(' '))
  for(let i=0;i<indices.length;i+=3)lines.push('f '+Array.from(indices.subarray(i,i+3),x=>x+1).join(' '))
  return lines.join('\n')
}
if(process.env.HAIR_BROWSER==='1')test('make, edit, save, reopen and export hair from a mesh, then the older way',{timeout:1800000},async t=>{
  const {chromium}=await import('playwright-core')
  const {start}=await import('./page/serve.mjs')
  const server=await start(0,process.env.HAIR_ISOLATED==='1')
  t.after(()=>server.close())
  const browser=await chromium.launch({channel:process.env.HAIR_BROWSER_CHANNEL||'chrome',headless:true,args:['--enable-gpu']})
  t.after(()=>browser.close())
  const page=await browser.newPage({viewport:{width:1260,height:920}}),errors=[]
  page.on('pageerror',e=>errors.push(e.message))
  await page.goto(server.url)
  await page.waitForSelector('html[data-ready=true]',{timeout:120000})
  const shots=process.env.HAIR_SHOTS
  if(shots)mkdirSync(shots,{recursive:true})
  const shot=async name=>{if(shots)await page.screenshot({path:join(shots,name+'.png')})}
  const press=name=>page.getByRole('button',{name,exact:true}).click()
  const method=()=>page.locator('.hair-modes button[aria-pressed=true]').innerText()
  const grow=async()=>{
    await press('Approve shape & grow hair')
    await page.getByRole('button',{name:'Apply hairstyle'}).waitFor({timeout:600000})
  }
  const digests=()=>page.evaluate(async()=>[await lab.digest(lab.studio.view.fibers.out),await lab.digest(lab.studio.styled.out)])
  const download=async label=>{
    const [file]=await Promise.all([page.waitForEvent('download',{timeout:300000}),press(label)])
    return readFileSync(await file.path())
  }

  // The first way is chosen, first in the row, and says that it needs a mesh.
  assert.deepEqual(await page.locator('.hair-modes button').allInnerTexts(),['Hair mesh','Library','Generate'])
  assert.equal(await method(),'Hair mesh')
  assert.match(await page.locator('#panel').innerText(),/It needs a GLB or OBJ file of the hair alone/)
  await shot('1-start')

  const [chooser]=await Promise.all([page.waitForEvent('filechooser'),press('Open a hair mesh')])
  await chooser.setFiles({name:'Known locks.obj',mimeType:'text/plain',buffer:Buffer.from(objText())})
  await page.getByRole('button',{name:'Approve shape & grow hair'}).waitFor({timeout:120000})
  assert.equal(await method(),'Hair mesh')
  // The height and depth of this mesh are nearly the same, so say which way is up.
  await page.getByLabel('Wig up axis').selectOption('y')
  await shot('2-fit')
  await grow()
  await shot('3-review')
  await press('Apply hairstyle')
  await press('Edit hairstyle')
  const length=page.getByRole('slider',{name:'Length',exact:true}).first()
  const before=await digests()
  await length.fill('72')
  await length.dispatchEvent('change')
  assert.equal(await page.evaluate(()=>ctx.s.look.groom.length),72)
  assert.notDeepEqual(await digests(),before)
  await shot('4-edited')

  // Reopening must neither solve again nor change a strand.
  const edited=await digests(),saved=await page.evaluate(()=>lab.save())
  await page.evaluate(()=>lab.start())
  assert.equal(await page.evaluate(()=>ctx.s.look.hair),'none')
  await page.evaluate(bytes=>lab.open(bytes),saved)
  assert.deepEqual(await digests(),edited)
  assert.equal(await method(),'Hair mesh')
  await shot('5-reopened')

  await press('Edit hairstyle')
  await press('Bake')
  const alembic=await download('Unreal groom · ABC')
  assert.equal(alembic.subarray(0,5).toString('latin1'),'Ogawa')
  const glb=await download('Hair cards · GLB')
  assert.equal(glb.subarray(0,4).toString(),'glTF')
  assert(unzipSync(await download('Save editable style'))['wig.bin'].length>1e6)
  const cards=unzipSync(await download('Textured hair cards · beta'))
  assert.deepEqual(Object.keys(cards).sort(),['hair-cards.glb','textures/color.png','textures/lock-depth.png','textures/normal-flow.png'])
  assert.equal(Object.keys(unzipSync(await download('Maya XGen · ZIP'))).length,4)
  // The cards must stand where the strands do.
  const placed=await page.evaluate(async bytes=>{
    const {GLTFLoader}=await import('/node_modules/three/examples/jsm/loaders/GLTFLoader.js')
    const {Box3,Vector3}=await import('three').catch(()=>import('/node_modules/three/build/three.module.js'))
    const {scene}=await new GLTFLoader().parseAsync(Uint8Array.from(bytes).buffer,'')
    const box=new Box3().setFromObject(scene),hair=new Box3().setFromArray(lab.studio.asset.fibers)
    lab.cards=scene
    return box.min.distanceTo(hair.min)+box.max.distanceTo(hair.max)
  },Array.from(cards['hair-cards.glb']))
  assert(placed<.06,'cards are '+placed+' m away')
  await shot('6-export')
  if(shots)await page.evaluate(()=>{const s=ctx.stage;lab.studio.root.visible=false;s.scene.add(lab.cards);s.render()})
  await shot('6-cards')
  if(shots)await page.evaluate(()=>{lab.cards.removeFromParent();lab.studio.root.visible=true})
  if(shots){writeFileSync(join(shots,'hair.abc'),alembic);writeFileSync(join(shots,'hair.glb'),glb)}

  // A beard is made the same way, from its own starting shape.
  await page.evaluate(()=>lab.start())
  await press('Beard')
  assert.equal(await page.getByLabel('Hair for').inputValue(),'face')
  await grow()
  await press('Apply hairstyle')
  const roots=await page.evaluate(()=>{const out=lab.studio.styled.out;let n=0;for(let i=0;i<out.length;i+=72)n+=out[i+1]<1.6&&out[i+2]>0;return n/(out.length/72)})
  assert(roots>.95,'beard roots on the lower face: '+roots)
  await shot('6-beard')

  // The older way: the practice wig in Generate, chosen and kept.
  await page.evaluate(()=>lab.start())
  await press('Generate')
  assert.equal(await page.evaluate(()=>ctx.s.look.hairMethod),'generate')
  await page.getByText('Legacy mesh tools').click()
  await press('Try a practice wig')
  assert.equal(await method(),'Generate')
  await shot('7-older-fit')
  await grow()
  await press('Apply hairstyle')
  assert.equal(await method(),'Generate')
  await press('Library')
  await press('Edit hairstyle')
  await shot('8-older-edit')
  const older=await digests(),project=await page.evaluate(()=>lab.save())
  await page.evaluate(()=>lab.start())
  await page.evaluate(bytes=>lab.open(bytes),project)
  assert.deepEqual(await digests(),older)
  assert.equal(await method(),'Library')
  await press('Edit hairstyle')
  await press('Bake')
  assert.equal((await download('Hair cards · GLB')).subarray(0,4).toString(),'glTF')
  assert.deepEqual(await page.evaluate(()=>ctx.errors),[])
  assert.deepEqual(errors,[])
})
