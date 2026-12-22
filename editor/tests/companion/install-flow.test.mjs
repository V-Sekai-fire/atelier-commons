// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
//
// End-to-end coverage for the Companion install/restart flow, organised feature
// by feature, each as GOLD (exact happy path), control (must fail safe),
// invariant (holds over many inputs) and fuzz (seeded random inputs). The
// execution features run the REAL editor-generated command against the REAL
// companion/install.mjs in a throwaway HOME; they are {skip:onWindows} because
// they need a POSIX shell, and the Windows side is driven through Wine by
// nix/windows-test.nix. Features 1 and 2 are platform-independent and run
// everywhere, including on the Windows dev host.
import {describe,test} from 'node:test'
import assert from 'node:assert/strict'
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {mkdir,readdir,readFile,stat,unlink,writeFile} from 'node:fs/promises'
import {join,resolve} from 'node:path'
import {companionCommand,maxCompanionBytes} from '../../src/platform/web/install-command.js'
import {companionBaseStatement,productName} from '../../src/platform/web/companion-root.mjs'
import {dataHome} from '../../services/paths.mjs'
import {companionDataHome} from '../../companion/install.mjs'
import {
  buildRelease,installRunner,onWindows,readTextMaybe,resolvePosixBase,
  seeded,freshSeed,serveBytes,tempHome
} from './_install-harness.mjs'

const platform=process.platform==='darwin'?'macos':'linux'
const run=promisify(execFile)
const hex=(rng,n)=>Array.from({length:n},()=>'0123456789abcdef'[Math.floor(rng()*16)]).join('')
const manifestFor=(sha,extra={})=>({protocol:1,downloads:[
  {platform:'cli',arch:'any',size:15000,sha256:sha,file:'atelier-companion-cli-'+sha.slice(0,16)+'.zip',...extra}]})
const sampleSha='0123456789abcdef'.repeat(4)
const origin='https://anime-atelier.fly.dev'

// Where the command finally runs the (verified) entry point.
const executeAt=(command,p)=>p==='windows'?command.indexOf('& $runtime $entry'):command.indexOf('exec "$runtime"')

let pwsh
async function havePwsh(){
  if(pwsh!==undefined)return pwsh
  try{await run('pwsh',['-NoProfile','-Command','$PSVersionTable.PSVersion.Major']);pwsh=true}
  catch{pwsh=false}
  return pwsh
}

// ─── Feature 1: command generation & pinning ────────────────────────────────
describe('feature: command generation and pinning',()=>{
  test('GOLD: one locally built command per platform, pinned to editor + digest',()=>{
    for(const p of ['windows','macos','linux']){
      const {command,terminal,size}=companionCommand(manifestFor(sampleSha,{installerSha256:'a'.repeat(64)}),origin,p)
      assert.equal(terminal,p==='windows'?'PowerShell':'Terminal')
      assert.equal(size,15000)
      assert(command.includes(origin+'/companion/atelier-companion-cli-'+sampleSha.slice(0,16)+'.zip'))
      assert(command.includes('Companion/'+sampleSha.slice(0,16)))
    }
  })

  test('control: malformed origin, manifest or package is rejected',()=>{
    for(const host of ['https://x/path','http://editor.example',"https://x';exit",origin+'\n','file:///tmp','ftp://x'])
      assert.throws(()=>companionCommand(manifestFor(sampleSha),host,'macos'),undefined,'origin '+host)
    for(const extra of [{file:'../bad'},{file:'wrong.zip'},{sha256:sampleSha+"';exit"},{sha256:'a'.repeat(63)},
      {sha256:[sampleSha]},{size:0},{size:-1},{size:maxCompanionBytes+1},
      {installerSha256:"';exit"},{installerSha256:[sampleSha]},{installerSha256:null}])
      assert.throws(()=>companionCommand(manifestFor(sampleSha,extra),origin,'macos'),undefined,JSON.stringify(extra))
    for(const bad of [{protocol:2,downloads:[]},{protocol:1,downloads:[]},{protocol:1,downloads:'x'},null,{}])
      assert.throws(()=>companionCommand(bad,origin,'macos'))
  })

  test('invariant: every generated command is single-line, ordered and quiet',()=>{
    for(const p of ['windows','macos','linux']){
      for(const extra of [{},{installerSha256:'b'.repeat(64)}]){
        const {command}=companionCommand(manifestFor(sampleSha,extra),origin,p)
        const run=executeAt(command,p)
        assert(!/[\r\n]/.test(command),'single line')
        assert(run>0,'has an execute step')
        assert(command.indexOf('curl')<command.indexOf(sampleSha),'download before its digest check')
        assert(command.indexOf(sampleSha)<run,'downloaded copy verified before it runs')
        if(extra.installerSha256)assert(command.indexOf(extra.installerSha256)<run,'local copy verified before it runs')
        assert(command.includes('--max-filesize '+maxCompanionBytes),'download capped')
        assert(!/sudo|\bwinget\b|\bbrew\b|Invoke-Expression|\biex\b/i.test(command),'no privilege escalation / eval')
        assert(command.includes(p==='windows'?'$base = if ($env:ATELIER_HOME)':'base="${ATELIER_HOME:-'),'base defined once')
      }
    }
  })

  test('fuzz: well-formed manifests build, corrupted ones throw, invariants hold',()=>{
    const seed=freshSeed();const rng=seeded(seed)
    try{
      for(let i=0;i<400;i++){
        const sha=hex(rng,64)
        const extra={size:1+Math.floor(rng()*maxCompanionBytes)}
        if(rng()<0.5)extra.installerSha256=hex(rng,64)
        const p=['windows','macos','linux'][Math.floor(rng()*3)]
        const {command}=companionCommand(manifestFor(sha,extra),origin,p)
        assert(!/[\r\n]/.test(command))
        assert(command.includes(sha.slice(0,16)),'pins the digest-named download')
        // The reuse/restart branch (and its Companion/<ver> path) exists only
        // when the manifest pins the installer digest.
        if(extra.installerSha256)assert(command.includes('Companion/'+sha.slice(0,16)))
        const run=executeAt(command,p)
        assert(command.indexOf(sha)<run,'downloaded copy verified before it runs')
        // Corrupt exactly one field and require rejection.
        const broke=[{file:'atelier-companion-cli-'+sha.slice(0,16)+'.zipX'},{sha256:sha.slice(0,63)},
          {size:maxCompanionBytes+1+Math.floor(rng()*1000)},{size:0}][Math.floor(rng()*4)]
        assert.throws(()=>companionCommand(manifestFor(sha,{...extra,...broke}),origin,p))
      }
    }catch(error){error.message='[seed '+seed+'] '+error.message;throw error}
  })
})

// ─── Feature 2: install-root resolution (the Windows bug) ────────────────────
describe('feature: install-root resolution',()=>{
  const envMatrix=[
    {},
    {LOCALAPPDATA:'/tmp/LA'},
    {ATELIER_HOME:'/tmp/AH'},
    {ATELIER_HOME:'/tmp/AH',LOCALAPPDATA:'/tmp/LA'},
    {LOCALAPPDATA:''},
  ]

  test('GOLD: ATELIER_HOME overrides on every platform',()=>{
    for(const p of ['win32','darwin','linux']){
      const env={ATELIER_HOME:resolve('/srv/atelier')}
      assert.equal(companionDataHome(env,p),dataHome(env,p))
      assert.equal(companionDataHome(env,p),resolve('/srv/atelier'))
    }
  })

  test('invariant: install.mjs and paths.mjs resolve identically (anti-drift lock)',()=>{
    for(const p of ['win32','darwin','linux'])
      for(const env of envMatrix)
        assert.equal(companionDataHome(env,p),dataHome(env,p),p+' '+JSON.stringify(env))
  })

  test('control: on Windows the root lives under LOCALAPPDATA, not the profile',async t=>{
    // Create the LOCALAPPDATA copy so the migration fallback (which prefers an
    // existing profile dir) does not fire; then the result must be under it.
    const localAppData=await tempHome(t,'atelier LA-')
    await mkdir(join(localAppData,productName),{recursive:true})
    const env={LOCALAPPDATA:localAppData}
    const got=companionDataHome(env,'win32')
    assert.equal(got,join(localAppData,productName))
    assert.equal(got,dataHome(env,'win32'))
  })

  test('invariant: the Windows base expression names LOCALAPPDATA and never a bare-$HOME release',()=>{
    const stmt=companionBaseStatement('windows')
    assert(stmt.includes('$env:LOCALAPPDATA'),'reads LOCALAPPDATA')
    assert(stmt.includes("Join-Path $HOME 'AppData/Local'"),'falls back to AppData/Local')
    assert(stmt.includes('$env:ATELIER_HOME'),'honours ATELIER_HOME')
    const {command}=companionCommand(manifestFor(sampleSha,{installerSha256:'a'.repeat(64)}),origin,'windows')
    assert(!command.includes("Join-Path $HOME 'Companion/"),'release not under bare $HOME')
    assert(!command.includes("Join-Path $HOME 'Anime Atelier/Companion"),'no legacy profile release path')
  })

  test('posix: the base expression resolves to the intended directory under a real shell',{skip:onWindows},async()=>{
    // dataHome() reads the process homedir(), not env.HOME, so compare the
    // expression against the environment it is actually handed.
    for(const extra of [{},{ATELIER_HOME:'/tmp/atelier home '+process.pid}]){
      const env={HOME:'/tmp/home '+process.pid,...extra}
      const expected=env.ATELIER_HOME??join(env.HOME,productName)
      assert.equal(await resolvePosixBase(companionBaseStatement(platform),env),expected)
    }
  })

  test('windows: the PowerShell base expression resolves as intended under pwsh',async t=>{
    if(!await havePwsh())return t.skip('pwsh not installed')
    // pwsh runs this Windows expression on Linux too; Join-Path uses the host
    // separator, so compare normalised to forward slashes. Use paths that do not
    // exist so the migration fallback does not fire (LOCALAPPDATA branch wins).
    const cases=[
      {env:{LOCALAPPDATA:'/nonesuch/AppData/Local',HOME:'/nonesuch/home'},expect:'/nonesuch/AppData/Local/Anime Atelier'},
      {env:{ATELIER_HOME:'/srv/atelier',LOCALAPPDATA:'/x/AppData/Local',HOME:'/nonesuch/home'},expect:'/srv/atelier'},
    ]
    for(const {env,expect} of cases){
      const {stdout}=await run('pwsh',['-NoProfile','-Command',
        companionBaseStatement('windows')+'; [Console]::Out.Write($base)'],{env:{...process.env,...env}})
      assert.equal(stdout.replaceAll('\\','/'),expect,JSON.stringify(env))
    }
  })

  test('windows: pwsh migration fallback prefers an existing profile copy',async t=>{
    if(!await havePwsh())return t.skip('pwsh not installed')
    const home=await tempHome(t,'atelier mig-')
    await mkdir(join(home,productName),{recursive:true}) // profile copy exists
    const env={HOME:home,LOCALAPPDATA:join(home,'AppData','Local')} // LOCALAPPDATA copy does not
    const {stdout}=await run('pwsh',['-NoProfile','-Command',
      companionBaseStatement('windows')+'; [Console]::Out.Write($base)'],{env:{...process.env,...env}})
    assert.equal(stdout.replaceAll('\\','/'),join(home,productName).replaceAll('\\','/'))
  })
})

// ─── Feature 3: fresh install → start ────────────────────────────────────────
describe('feature: fresh install then start',{skip:onWindows},()=>{
  test('GOLD: download, verify, unpack, install under the root, and boot',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t)
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    const first=await r.run(command)
    assert.match(first.stdout,/Anime Atelier Companion installed in /,first.stderr)
    assert.match(first.stdout,/BOOT 5868/)
    const releases=await readdir(join(home,'Anime Atelier','Companion'))
    assert.deepEqual(releases,[item.sha256.slice(0,16)])
    assert((await stat(join(home,'Anime Atelier','Companion',item.sha256.slice(0,16),'companion','main.mjs'))).isFile())
  })

  test('control: a corrupt download or a 404 never reaches unpack and leaves nothing',async t=>{
    const {manifest}=await buildRelease()
    for(const mode of [{bytes:Buffer.from('not a zip')},{status:404}]){
      const home=await tempHome(t,'atelier corrupt-')
      const srv=await serveBytes(t,mode.bytes??Buffer.alloc(0),{status:mode.status??200})
      const {command}=companionCommand(manifest,srv.origin,platform)
      const r=await installRunner(t,home);await r.setPython(true)
      const out=await r.run(command)
      assert.notEqual(out.code,0)
      assert.doesNotMatch(out.stdout,/BOOT /)
      assert.equal(await readTextMaybe(join(home,'Anime Atelier')),null)
      assert(!(await readdir(home)).includes('Anime Atelier'))
    }
  })

  test('invariant: the installed release folder is named by the ZIP digest',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t)
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    await r.run(command)
    assert.deepEqual(await readdir(join(home,'Anime Atelier','Companion')),[item.sha256.slice(0,16)])
  })
})

// ─── Feature 4: reuse / offline restart (where the bug bit) ──────────────────
describe('feature: reuse and offline restart',{skip:onWindows},()=>{
  test('GOLD: a second run starts the verified copy with the server down and no re-download',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t)
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    const first=await r.run(command)
    assert.match(first.stdout,/installed in /,first.stderr)
    const main=join(home,'Anime Atelier','Companion',item.sha256.slice(0,16),'companion','main.mjs')
    const before=await stat(main)
    const downloads=srv.hits()
    srv.close()
    const second=await r.run(command)
    assert.match(second.stdout,/Starting Anime Atelier Companion from /,second.stderr)
    assert.match(second.stdout,/BOOT 5868/)
    assert.doesNotMatch(second.stdout,/installed in|Preparing local tools/)
    assert.equal(srv.hits(),downloads,'no extra download on reuse')
    assert.equal((await stat(main)).ino,before.ino,'same installed file, not reinstalled')
  })

  test('control: with no installed release and the server down, it fails cleanly',async t=>{
    const {manifest}=await buildRelease()
    const home=await tempHome(t)
    const srv=await serveBytes(t,Buffer.alloc(0))
    const {command}=companionCommand(manifest,srv.origin,platform)
    srv.close()
    const r=await installRunner(t,home);await r.setPython(true)
    const out=await r.run(command)
    assert.notEqual(out.code,0)
    assert.doesNotMatch(out.stdout,/BOOT /)
  })

  test('invariant: repeated restarts stay on the same release and never re-download',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t)
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    await r.run(command)
    const downloads=srv.hits();srv.close()
    for(let i=0;i<3;i++){
      const out=await r.run(command)
      assert.match(out.stdout,/Starting Anime Atelier Companion from /)
    }
    assert.equal(srv.hits(),downloads)
    assert.deepEqual(await readdir(join(home,'Anime Atelier','Companion')),[item.sha256.slice(0,16)])
  })
})

// ─── Feature 5: private Node runtime bootstrap ───────────────────────────────
describe('feature: private Node runtime bootstrap',{skip:onWindows},()=>{
  // Force the private-runtime branch by making the on-PATH node fail the probe,
  // and keep the publisher request offline with a curl stub.
  async function offlineNode(t){
    const {manifest,zip}=await buildRelease()
    const home=await tempHome(t,'atelier node-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home,{symlinkNode:false})
    await r.setPython(true)
    await writeFile(join(home,'node'),'#!/bin/sh\nexit 1\n',{mode:0o700})
    r.env.SYSTEM_PATH=process.env.PATH
    await writeFile(join(home,'curl'),['#!/bin/sh','case "$*" in','*nodejs.org/dist/*) echo invalid > node.tgz;;',
      '*) PATH="$SYSTEM_PATH" exec curl "$@";;','esac'].join('\n'),{mode:0o700})
    return {home,command,run:r.run}
  }

  test('control: a corrupt publisher archive fails verification and never installs',async t=>{
    const {home,command,run:go}=await offlineNode(t)
    const out=await go(command)
    assert.notEqual(out.code,0)
    assert.match(out.stdout,/node\.tgz: FAILED/)
    assert.doesNotMatch(out.stdout,/BOOT /)
    assert(!(await readdir(home)).includes('Anime Atelier'))
  })

  test('control: an unverified cached runtime is rejected and does not run',async t=>{
    const {manifest,zip}=await buildRelease()
    const home=await tempHome(t,'atelier node2-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home,{symlinkNode:false});await r.setPython(true)
    await writeFile(join(home,'node'),'#!/bin/sh\nexit 1\n',{mode:0o700})
    const arch=(await run('uname',['-m'])).stdout.trim()
    const pkg=command.match(/pkg=(node-[^;]+)/g).find(v=>v.endsWith(/arm64|aarch64/.test(arch)?'-arm64':'-x64')).slice(4)
    const bin=join(home,'Anime Atelier','Tools',pkg,'bin')
    await mkdir(bin,{recursive:true})
    await writeFile(join(bin,'node'),'#!/bin/sh\necho UNVERIFIED\n',{mode:0o700})
    const out=await r.run(command)
    assert.notEqual(out.code,0)
    assert.match(out.stderr,/Check the cached runtime/)
    assert.doesNotMatch(out.stdout,/UNVERIFIED/)
  })

  test('GOLD: download the publisher runtime, verify, reuse',{skip:process.env.COMPANION_FETCH_NODE!=='1'},async t=>{
    const {manifest,zip}=await buildRelease()
    const home=await tempHome(t,'atelier nodedl-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home,{symlinkNode:false});await r.setPython(true)
    await writeFile(join(home,'node'),'#!/bin/sh\nexit 1\n',{mode:0o700})
    const first=await r.run(command)
    assert.match(first.stdout,/node\.tgz: OK/)
    assert.match(first.stdout,/BOOT 5868/)
    const second=await r.run(command)
    assert.doesNotMatch(second.stdout,/node\.tgz/)
  })
})

// ─── Feature 6: integrity / tamper controls ──────────────────────────────────
describe('feature: integrity controls',{skip:onWindows},()=>{
  async function installed(t){
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t,'atelier tamper-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    await r.run(command);srv.close()
    const release=join(home,'Anime Atelier','Companion',item.sha256.slice(0,16))
    return {release,command,run:r.run}
  }

  test('control: a changed install.mjs or release file is refused with the original left intact',async t=>{
    const {release,command,run:go}=await installed(t)
    for(const file of [join(release,'install.mjs'),join(release,'companion','main.mjs')]){
      const original=await readFile(file,'utf8')
      await writeFile(file,'console.log("UNVERIFIED")')
      const out=await go(command)
      assert.match(out.stderr+out.stdout,/changed|FAILED|did NOT match/)
      assert.doesNotMatch(out.stdout,/UNVERIFIED/)
      assert.doesNotMatch(out.stdout,/BOOT /)
      assert.equal(await readFile(file,'utf8'),'console.log("UNVERIFIED")')
      await writeFile(file,original)
    }
  })

  test('invariant: a single flipped byte anywhere in the entry point is detected',async t=>{
    const {release,command,run:go}=await installed(t)
    const seed=freshSeed();const rng=seeded(seed)
    const entry=join(release,'install.mjs')
    const original=await readFile(entry)
    try{
      for(let i=0;i<5;i++){
        const buf=Buffer.from(original)
        const at=Math.floor(rng()*buf.length)
        buf[at]^=1+Math.floor(rng()*254)
        await writeFile(entry,buf)
        const out=await go(command)
        assert.match(out.stderr+out.stdout,/changed|FAILED|did NOT match/)
        assert.doesNotMatch(out.stdout,/BOOT /)
      }
    }catch(error){error.message='[seed '+seed+'] '+error.message;throw error}
    finally{await writeFile(entry,original)}
  })

  test('control: path-escape and injection in the manifest are rejected before any shell runs',()=>{
    for(const extra of [{file:'../../etc/passwd'},{file:'a/../../b.zip'},{sha256:sampleSha+'$(touch pwned)'}])
      assert.throws(()=>companionCommand(manifestFor(sampleSha,extra),origin,platform))
  })
})

// ─── Feature 7: restart shortcut printed by install.mjs ──────────────────────
describe('feature: restart shortcut',{skip:onWindows},()=>{
  test('GOLD: the printed shortcut restarts the verified copy with the server down',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t,'atelier shortcut-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    const first=await r.run(command)
    const shortcut=first.stdout.match(/^To restart later, run (.+)$/m)?.[1]
    assert(shortcut,'shortcut printed')
    assert(shortcut.includes(item.installerSha256),'shortcut pins installer digest')
    srv.close()
    const out=await r.run(shortcut)
    assert.match(out.stdout,/Starting Anime Atelier Companion from /,out.stderr)
    assert.match(out.stdout,/BOOT 5868/)
  })

  test('control: the shortcut refuses to run a tampered entry point',async t=>{
    const {manifest,item,zip}=await buildRelease()
    const home=await tempHome(t,'atelier shortcut2-')
    const srv=await serveBytes(t,zip)
    const {command}=companionCommand(manifest,srv.origin,platform)
    const r=await installRunner(t,home);await r.setPython(true)
    const first=await r.run(command)
    const shortcut=first.stdout.match(/^To restart later, run (.+)$/m)?.[1]
    srv.close()
    const entry=join(home,'Anime Atelier','Companion',item.sha256.slice(0,16),'install.mjs')
    await writeFile(entry,'console.log("UNVERIFIED")')
    const out=await r.run(shortcut)
    assert.doesNotMatch(out.stdout,/UNVERIFIED|BOOT /)
  })
})
