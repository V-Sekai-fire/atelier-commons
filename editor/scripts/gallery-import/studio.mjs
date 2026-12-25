// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Drive one headless editor against the development server. The importer uses
// the editor's own body, solvers and renderer through this page.
// Start the server first: npm run dev:backend
// Loading the character takes most of a minute, so keep one browser open:
//   node scripts/gallery-import/studio.mjs serve
// Later calls to studio() connect to it and reuse the loaded page.
import {chromium} from 'playwright-core'
import {writeFile} from 'node:fs/promises'
import {fileURLToPath} from 'node:url'
import {resolve} from 'node:path'

const debugPort=9335,address='http://127.0.0.1:'+debugPort
const flags=['--use-angle=d3d11','--enable-gpu','--ignore-gpu-blocklist','--disable-background-networking']
// Chrome, or the Edge that Windows carries.
async function launch(extra){
  const open=channel=>chromium.launch({channel,headless:true,args:[...flags,...extra]})
  return open('chrome').catch(()=>open('msedge'))
}

async function load(page,port){
  await page.goto('http://127.0.0.1:'+port+'/editor.html?preset=asian&qa=1',{waitUntil:'domcontentloaded'})
  await page.waitForFunction(()=>window.forma&&!forma.loading&&document.documentElement.dataset.ready==='true',null,{timeout:120000})
}
export async function studio({port=5848,reload=false,fresh=false}={}){
  const shared=await chromium.connectOverCDP(address).catch(()=>null)
  const browser=shared??await launch([])
  // A fresh page works beside the shared one.
  let page=fresh?null:shared?.contexts()[0]?.pages().find(p=>p.url().includes('/editor.html'))
  if(!page){
    page=await (shared?.contexts()[0]??browser).newPage()
    await page.setViewportSize({width:1100,height:1000})
    await load(page,port)
  }else if(reload)await load(page,port)
  const errors=[]
  page.on('pageerror',e=>errors.push(e.message))
  const settle=()=>page.evaluate(()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done))))
  return {page,errors,settle,
    // Disconnect from a shared browser and leave it running.
    close:()=>browser.close(),
    // view is one of the editor's named cameras: front, left, back and so on.
    async shot(file,view='front',crop='full'){
      // A page behind another draws no frames.
      await page.bringToFront()
      await page.evaluate(([v,c])=>forma.view.focus(c,v,false),[view,crop])
      await settle()
      await writeFile(file,await page.locator('canvas').first().screenshot())
    }}
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)&&process.argv[2]==='serve'){
  // Load through the same connection path as later callers, so they find this page.
  const browser=await launch(['--remote-debugging-port='+debugPort])
  await studio()
  console.log('Studio ready on '+address)
  await new Promise(done=>browser.on('disconnected',done))
}
