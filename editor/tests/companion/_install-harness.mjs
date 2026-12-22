// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
//
// Shared machinery for the end-to-end Companion install suite
// (install-flow.test.mjs). Not a test file itself (no `.test.` in the name), so
// the runner never executes it directly. The mechanics mirror the proven
// sequence in install-command.test.mjs: build the real CLI release, serve the
// ZIP over loopback, run the editor's generated command in a throwaway HOME with
// the real install.mjs, and stub the two things a sandbox cannot have — the
// network listener and the character-tools Python.
import {createHash} from 'node:crypto'
import {spawn} from 'node:child_process'
import {once} from 'node:events'
import {createServer} from 'node:http'
import {mkdtemp,readFile,realpath,rm,symlink,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {pathToFileURL} from 'node:url'
import {buildCli} from '../../companion/cli-build.mjs'

export const onWindows=process.platform==='win32'
export const shell=process.platform==='darwin'?'/bin/zsh':'/bin/sh'
export const hashTool=process.platform==='linux'?'sha256sum':'shasum -a 256'

// Build the real release once per call. Deterministic: cli-build pins mtimes, so
// the ZIP digest (hence the release folder name) is stable across runs.
export async function buildRelease(){
  const built=new Map()
  await buildCli(({fileName,source})=>built.set(fileName,source))
  const manifest=JSON.parse(built.get('companion/manifest.json'))
  const [item]=manifest.downloads
  return {manifest,item,zip:built.get('companion/'+item.file),built}
}

// A tiny deterministic PRNG (mulberry32) so fuzz cases are reproducible from a
// printed seed.
export function seeded(seed){
  let a=seed>>>0
  return()=>{
    a|=0;a=a+0x6D2B79F5|0
    let t=Math.imul(a^a>>>15,1|a)
    t=t+Math.imul(t^t>>>7,61|t)^t
    return((t^t>>>14)>>>0)/4294967296
  }
}
export function freshSeed(){
  return(process.env.INSTALL_FUZZ_SEED?Number(process.env.INSTALL_FUZZ_SEED):(Math.random()*2**31)|0)>>>0
}

export const sha256=bytes=>createHash('sha256').update(bytes).digest('hex')

export async function tempHome(t,label='atelier home-'){
  // A space in the path exercises the quoting; realpath so comparisons against
  // the command's own realpath of HOME line up.
  const home=await realpath(await mkdtemp(join(tmpdir(),label)))
  t.after(()=>rm(home,{recursive:true,force:true}))
  return home
}

// Serve the given bytes (or a per-request status) over loopback. `hits` counts
// how many times the body was actually requested, so a test can prove the reuse
// path did not download again.
export function serveBytes(t,bytes,{status=200}={}){
  let hits=0
  const server=createServer((req,res)=>{
    hits++
    if(status!==200){res.writeHead(status);res.end('nope');return}
    res.end(bytes)
  })
  server.listen(0,'127.0.0.1')
  t.after(()=>server.close())
  return once(server,'listening').then(()=>({
    origin:'http://127.0.0.1:'+server.address().port,
    hits:()=>hits,
    close:()=>server.close()
  }))
}

// Prepare a HOME that can run install.mjs for real but never binds a port or
// shells out to a real Python. Returns `run(commandText)` and knobs for the
// Python stub.
export async function installRunner(t,home,{env:extra={},symlinkNode=true}={}){
  // startCompanion() binds 127.0.0.1:5868; replace listen() so it announces the
  // port and returns without holding a socket open.
  const hook=join(home,'offline.mjs')
  await writeFile(hook,"import {Server} from 'node:net'\nServer.prototype.listen=function(port){console.log('BOOT '+port);return this}\n")
  // The private Node the command would download is replaced by a symlink to the
  // test runner's own node, so a compatible runtime is already on PATH. Tests
  // that exercise the runtime-bootstrap branch pass symlinkNode:false and place
  // their own stub, so they never write through this symlink onto the real node.
  if(symlinkNode)await symlink(process.execPath,join(home,'node'))
  const python=join(home,'character-python')
  const env={
    HOME:home,TMPDIR:home,PATH:home+':'+process.env.PATH,
    ANIME_ATELIER_CHARACTER_PYTHON:python,
    NODE_OPTIONS:'--import='+pathToFileURL(hook).href,
    ...extra
  }
  const setPython=async ok=>writeFile(python,'#!/bin/sh\nexit '+(ok?0:1)+'\n',{mode:0o700})
  const run=text=>new Promise(resolve=>{
    const child=spawn(shell,['-c',text],{cwd:home,env,timeout:30000})
    let stdout='',stderr=''
    child.stdout.on('data',c=>{stdout+=c})
    child.stderr.on('data',c=>{stderr+=c})
    child.on('close',code=>resolve({code,stdout,stderr}))
  })
  return {env,python,setPython,run}
}

// Resolve a base-directory shell expression (companionBaseStatement) under a
// real shell with a given environment, returning the directory it prints.
export async function resolvePosixBase(statement,env){
  const {promisify}=await import('node:util')
  const {execFile}=await import('node:child_process')
  const {stdout}=await promisify(execFile)(shell,['-c',statement+'; printf %s "$base"'],{env:{...process.env,...env}})
  return stdout
}

export const readTextMaybe=async p=>{try{return await readFile(p,'utf8')}catch{return null}}
