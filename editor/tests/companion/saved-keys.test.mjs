// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {spawn} from 'node:child_process'
import {mkdtemp,readdir,rm,writeFile} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {removeSavedKeys} from '../../companion/main.mjs'

const line='Removed saved API keys for services Anime Atelier no longer uses.'
// A temporary data folder with a made-up key file. No real key is read or written.
async function home(t,planted){
  const dir=await mkdtemp(join(tmpdir(),'saved-keys-'))
  t.after(()=>rm(dir,{recursive:true,force:true}))
  await writeFile(join(dir,'other.json'),'{}')
  if(planted)await writeFile(join(dir,'api-keys.json'),'{"gemini":"made-up","tripo":"made-up"}',{mode:0o600})
  return dir
}

test('saved API keys in the data folder are deleted and reported in one line',async t=>{
  const dir=await home(t,true)
  const previous=process.env.ATELIER_HOME
  process.env.ATELIER_HOME=dir
  t.after(()=>{if(previous===undefined)delete process.env.ATELIER_HOME;else process.env.ATELIER_HOME=previous})
  const lines=[],warnings=[]
  const options={log:text=>lines.push(text),warn:text=>warnings.push(text)}
  assert.equal(removeSavedKeys(options),true)
  assert.deepEqual(lines,[line])
  assert.deepEqual(await readdir(dir),['other.json'])
  // Once: with the file gone the next start says nothing.
  assert.equal(removeSavedKeys(options),false)
  assert.deepEqual(lines,[line])
  assert.deepEqual(warnings,[])
})

test('a data folder without saved keys is left alone and nothing is printed',async t=>{
  const dir=await home(t,false)
  const lines=[]
  assert.equal(removeSavedKeys({dir,log:text=>lines.push(text),warn:text=>lines.push(text)}),false)
  assert.equal(removeSavedKeys({dir:join(dir,'absent'),log:text=>lines.push(text),warn:text=>lines.push(text)}),false)
  assert.deepEqual(lines,[])
  assert.deepEqual(await readdir(dir),['other.json'])
})

// The Companion itself, started as the installer starts it. It either binds its
// port or reports that another Companion holds it; both come after the key check.
function start(dir){
  const child=spawn(process.execPath,[fileURLToPath(new URL('../../companion/main.mjs',import.meta.url))],
    {env:{...process.env,ATELIER_HOME:dir},stdio:['ignore','pipe','pipe']})
  let output=''
  const up=new Promise((resolve,reject)=>{
    const read=chunk=>{output+=chunk;if(/Companion ready at|Port 5868 is in use/.test(output))resolve()}
    child.stdout.on('data',read)
    child.stderr.on('data',read)
    child.once('error',reject)
    child.once('exit',code=>reject(Error('Companion exited with '+code+': '+output)))
  })
  const stop=()=>new Promise(resolve=>{
    if(child.exitCode!==null||child.signalCode)return resolve()
    child.once('exit',resolve)
    child.kill('SIGKILL')
  })
  return {up,stop,text:()=>output}
}

test('starting the Companion removes a planted key file, and says nothing when there is none',{timeout:120000},async t=>{
  const planted=await home(t,true)
  const first=start(planted)
  t.after(first.stop)
  await first.up
  await first.stop()
  assert.equal(first.text().split(line).length-1,1)
  assert.ok(first.text().indexOf(line)<first.text().search(/Companion ready at|Port 5868 is in use/))
  assert.ok(!(await readdir(planted)).includes('api-keys.json'))

  const clean=await home(t,false)
  const second=start(clean)
  t.after(second.stop)
  await second.up
  await second.stop()
  assert.doesNotMatch(second.text(),/API keys/)
  assert.ok((await readdir(clean)).includes('other.json'))
})
