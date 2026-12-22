// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
//
// Orchestrator for the Proton/Wine runner (nix/windows-test.nix). Runs under
// Linux node, drives a real Windows node.exe through Wine. It builds the actual
// CLI release, stages it where a win32 install lands it
// (%LOCALAPPDATA%\Anime Atelier\Companion\<ver>), then imports the staged
// companion/install.mjs under Wine and asks it to resolve its own release root.
// The point: prove install.mjs resolves %LOCALAPPDATA% on genuine win32 — the
// directory the editor's generated command (checked under pwsh in the sealed
// flake check) must agree with. If the two disagree, restart/reuse breaks, which
// is the bug this whole change fixes.
import {execFile} from 'node:child_process'
import {promisify} from 'node:util'
import {mkdir,readdir,readFile,rm,writeFile} from 'node:fs/promises'
import {join} from 'node:path'
import {unzipSync} from 'fflate'
import {buildCli} from '../../companion/cli-build.mjs'

const run=promisify(execFile)
const wineNode=process.env.NODE_WIN
const prefix=process.env.WINEPREFIX
if(!wineNode||!prefix){console.error('NODE_WIN and WINEPREFIX are required.');process.exit(2)}

function fail(message){console.error('FAIL: '+message);process.exit(1)}

const usersDir=join(prefix,'drive_c','users')
const user=(await readdir(usersDir)).find(n=>n!=='Public')
if(!user)fail('no Wine user directory under '+usersDir)
const unixHome=join(usersDir,user)

console.log('Building the Companion CLI release...')
const built=new Map()
await buildCli(({fileName,source})=>built.set(fileName,source))
const manifest=JSON.parse(built.get('companion/manifest.json'))
const [item]=manifest.downloads
const ver=item.sha256.slice(0,16)

// Stage the release exactly where companion/install.mjs installs it on win32.
const releaseUnix=join(unixHome,'AppData','Local','Anime Atelier','Companion',ver)
await rm(releaseUnix,{recursive:true,force:true})
await mkdir(releaseUnix,{recursive:true})
const files=unzipSync(new Uint8Array(built.get('companion/'+item.file)))
const zipPrefix='Anime Atelier Companion/'
for(const [name,bytes] of Object.entries(files)){
  if(!name.startsWith(zipPrefix)||name.endsWith('/'))continue
  const dest=join(releaseUnix,name.slice(zipPrefix.length))
  await mkdir(join(dest,'..'),{recursive:true})
  await writeFile(dest,bytes)
}

// Probe beside the staged install.mjs so a plain relative import works and we use
// a C: path (Wine's Z: mapping of /home gives EBADF on some hosts).
const winRelease='C:\\users\\'+user+'\\AppData\\Local\\Anime Atelier\\Companion\\'+ver
const probeUnix=join(releaseUnix,'probe.mjs')
await writeFile(probeUnix,
  "import {companionDataHome} from './install.mjs'\n"+
  "import {writeFileSync} from 'node:fs'\n"+
  "writeFileSync(String.raw`"+winRelease+"\\probe.json`,JSON.stringify("+
  "{platform:process.platform,arch:process.arch,root:companionDataHome(),localAppData:process.env.LOCALAPPDATA}))\n")

console.log('Running install.mjs root resolution under Wine (win32)...')
await run('wine',[wineNode,winRelease+'\\probe.mjs'],{cwd:releaseUnix}).catch(()=>{})
const probe=JSON.parse(await readFile(join(releaseUnix,'probe.json'),'utf8').catch(()=>fail('probe produced no output under Wine')))

console.log('  platform     = '+probe.platform)
console.log('  LOCALAPPDATA = '+probe.localAppData)
console.log('  install root = '+probe.root)
if(probe.platform!=='win32')fail('expected win32, got '+probe.platform)
const expected=probe.localAppData+'\\Anime Atelier'
if(probe.root!==expected)fail('install.mjs root '+probe.root+' is not under %LOCALAPPDATA% ('+expected+')')

console.log('PASS: install.mjs resolves its release root under %LOCALAPPDATA% on real win32 ('+probe.root+').')
console.log('      The editor command resolves the same base (verified under pwsh in checks.companion-linux).')
