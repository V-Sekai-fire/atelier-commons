// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The terminal verifies either the download or this installed entry point.
// cli-build.mjs embeds releaseFiles, the expected hashes of all other files.
import {createHash} from 'node:crypto'
import {existsSync,realpathSync} from 'node:fs'
import {cp,lstat,mkdir,mkdtemp,readFile,realpath,rename,rm,rmdir} from 'node:fs/promises'
import {homedir,tmpdir} from 'node:os'
import {basename,dirname,join,resolve} from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'

const windows=process.platform==='win32'
const quote=value=>"'"+value.replaceAll("'",windows?"''":"'\\''")+"'"

async function prepareTools(release){
  const load=name=>import(pathToFileURL(join(release,'services',name)))
  const [{companionPaths},{availableMountedFiles},{missingCharacter}]=await Promise.all([
    load('companion-install.mjs'),load('package-store.mjs'),load('character-catalog.mjs')
  ])
  const {pack,root}=companionPaths()
  if(!missingCharacter(await availableMountedFiles(pack,root)).length)return
  const {setupCharacterTools}=await load('character-tools/setup.mjs')
  console.log('Preparing local tools for the character editor…')
  await setupCharacterTools({progress:({message})=>console.log(message)})
  console.log('Choose Download in the editor to review and install the character files and decoder.')
}

// Install the FOSS local solvers (pixi) at first run, so a fresh Companion
// comes up with Tailored cloth and Pattern garments ready. Both are driven by
// the same NeDO native module that scripts/cloth-bake/setup.sh builds: a pinned
// pixi env (NumPy, SciPy, Warp) plus the native accelerator from the pinned
// checkout. Kept non-fatal — a missing compiler or offline host must not stop
// the Companion from starting; the feature stays installable from the editor.
// Licensed model downloads (voice, character files) are left to the editor's
// Download action, as the character tools already are.
async function setupSolvers(release){
  const {spawn}=await import('node:child_process')
  // Windows provisions through companion/windows/setup.mjs (git.exe plus the
  // Visual C++ toolchain, into a space-free cloth-bake root under LOCALAPPDATA);
  // POSIX runs the conda-toolchain shell script. Both build the same NeDO native
  // module and the same pinned pixi env.
  const [program,script]=windows
    ?[process.execPath,join(release,'companion','windows','setup.mjs')]
    :['sh',join(release,'scripts','cloth-bake','setup.sh')]
  if(!await existing(script))return
  // The build prints hundreds of lines from pixi, git and the compiler. Keep them
  // out of this window, where they bury the Companion's own lines, and in a log.
  const log=join(release,'cloth-setup.log')
  console.log('Installing the local cloth and pattern solver (pixi)… this can take a few minutes. Details go to '+log)
  const {openSync,closeSync}=await import('node:fs')
  const out=openSync(log,'a')
  const ok=await new Promise(resolve=>{
    const child=spawn(program,[script],{cwd:release,stdio:['ignore',out,out],windowsHide:true,
      env:{...process.env,PATH:dirname(process.execPath)+(windows?';':':')+(process.env.PATH||'')}})
    child.on('error',error=>{console.error('Cloth solver setup could not start: '+error.message);resolve(false)})
    child.on('exit',code=>resolve(code===0))
  }).finally(()=>closeSync(out))
  console.log(ok?'Local cloth and pattern solver ready.'
    :'Cloth solver setup did not finish. See '+log+'. You can install it later from the editor.')
}

// Install the Audio2Face-3D voice model and its pixi runtime at first run, so a
// fresh Companion comes up with Voice ready. NVIDIA publishes the model under the
// NVIDIA Open Model License; downloadVerified enforces its byte count and SHA-256. The pixi
// runtime (NumPy, ONNX Runtime) installs from the committed lock and self-tests
// by baking silence. Kept non-fatal — an offline host or a failed install must
// not stop the Companion from starting; the editor can install it on demand.
async function setupVoice(release){
  try{
    const load=name=>import(pathToFileURL(join(release,'services',name)))
    const [{managed},{companionPaths},{downloadVerified},{lipsyncModelPath,installLipsyncRuntime}]=await Promise.all([
      load('package-catalog.mjs'),load('companion-install.mjs'),load('package-download.mjs'),load('lipsync.mjs')
    ])
    const asset=managed.lipsync,{root}=companionPaths()
    let model=await lipsyncModelPath()
    if(!model){
      await mkdir(root,{recursive:true})
      model=join(root,asset.path)
      console.log('Downloading the voice model (NVIDIA Audio2Face-3D, about '+Math.round(asset.bytes/1e6)+' MB)…')
      let shown=-10
      await downloadVerified(model,asset,bytes=>{
        const pct=Math.floor(100*bytes/asset.bytes)
        if(pct>=shown+10){shown=pct;console.log('  voice model '+pct+'%')}
      })
    }
    console.log('Installing the voice runtime (pixi)…')
    await installLipsyncRuntime(model,{progress:({message})=>message&&console.log(message)})
    console.log('Local voice (Audio2Face-3D) ready.')
  }catch(error){
    console.error('Voice setup did not finish: '+error.message+' You can install it later from the editor.')
  }
}

// Install the vocal separation model (Mel-Band RoFormer, MIT, published by
// chibifire) and its pixi runtime, the same way as the voice model. It runs on
// an NVIDIA GPU only, so a computer without one skips the download: there is no
// CPU path. Non-fatal, like the voice setup.
const nvidiaGpu=async()=>{
  const {spawn}=await import('node:child_process')
  return new Promise(resolve=>{
    const child=spawn('nvidia-smi',['-L'],{stdio:'ignore',windowsHide:true})
    child.on('error',()=>resolve(false))
    child.on('exit',code=>resolve(code===0))
  })
}
async function setupSeparation(release){
  try{
    if(process.platform==='darwin'||!await nvidiaGpu()){
      console.log('Vocal separation needs an NVIDIA GPU. Skipped on this computer.')
      return
    }
    const load=name=>import(pathToFileURL(join(release,'services',name)))
    const [{managed},{companionPaths},{downloadVerified},{separationModelPath,installSeparationRuntime}]=await Promise.all([
      load('package-catalog.mjs'),load('companion-install.mjs'),load('package-download.mjs'),load('separation.mjs')
    ])
    const asset=managed.separation,{root}=companionPaths()
    let model=await separationModelPath()
    if(!model){
      await mkdir(root,{recursive:true})
      model=join(root,asset.path)
      console.log('Downloading the vocal separation model (Mel-Band RoFormer, about '+Math.round(asset.bytes/1e6)+' MB)…')
      let shown=-10
      await downloadVerified(model,asset,bytes=>{
        const pct=Math.floor(100*bytes/asset.bytes)
        if(pct>=shown+10){shown=pct;console.log('  vocal separation model '+pct+'%')}
      })
    }
    console.log('Installing the vocal separation runtime (pixi)…')
    await installSeparationRuntime(model,{progress:({message})=>message&&console.log(message)})
    console.log('Local vocal separation (Mel-Band RoFormer) ready.')
  }catch(error){
    console.error('Vocal separation setup did not finish: '+error.message+' Setup tries again when Companion is next updated.')
  }
}

// Install the local image model (Qwen-Image-Edit-2511 at 4 bits, Apache-2.0, from
// its publishers' own repositories) and its pixi runtime, the same way. It makes
// hair designs, portraits, mannequin views and lip relief. About 31 GB,
// and an NVIDIA GPU only. Non-fatal.
async function setupLocalImage(release){
  try{
    if(process.platform==='darwin'||!await nvidiaGpu()){
      console.log('The local image model needs an NVIDIA GPU. Skipped on this computer.')
      return
    }
    const load=name=>import(pathToFileURL(join(release,'services',name)))
    const [{localImageBytes},{localImagePresent,downloadLocalImage,installLocalImageRuntime,localImageRoot}]=await Promise.all([
      load('local-image-assets.mjs'),load('local-image.mjs')
    ])
    if(!localImagePresent())console.log('Downloading the local image model (Qwen-Image-Edit, about '+Math.round(localImageBytes/1e9)+' GB)…')
    let shown=-10
    await downloadLocalImage({progress:(bytes,total)=>{
      const pct=Math.floor(100*bytes/total)
      if(pct>=shown+10&&pct<100){shown=pct;console.log('  local image model '+pct+'%')}
    }})
    console.log('Installing the image runtime (pixi)…')
    await installLocalImageRuntime(localImageRoot(),{progress:({message})=>message&&console.log(message)})
    console.log('Local image model (Qwen-Image-Edit) ready.')
  }catch(error){
    console.error('Local image model setup did not finish: '+error.message+' Setup tries again when Companion is next updated.')
  }
}

// Install the Godot scene exporter. It needs a GPU with Vulkan, so a computer
// without one skips it: there is no CPU path. Non-fatal.
async function setupScene(release){
  try{
    const {installSceneRuntime,scenePlatforms}=await import(pathToFileURL(join(release,'services','scene.mjs')))
    if(!scenePlatforms.includes(process.platform+'-'+process.arch)){
      console.log('Godot scene export runs on Windows and Linux. Skipped on this computer.')
      return
    }
    console.log('Installing the Godot scene exporter (pixi)…')
    const gpu=await installSceneRuntime({progress:({message})=>message&&console.log(message)})
    console.log('Godot scene export ready on '+gpu+'.')
  }catch(error){
    console.error('Godot scene export setup did not finish: '+error.message+' Setup tries again when Companion is next updated.')
  }
}

// First-run setup after the server is already listening, so nothing here can
// block or fail the launch. Tools are essential, so a failure leaves the marker
// unset and the next launch retries them; the solver and voice are optional and
// non-fatal, and the editor can install any of them on demand.
async function prepareAll(release,marker,summary){
  try{
    await prepareTools(release)
  }catch(error){
    console.error('Tool setup did not finish: '+error.message+' You can install it from the editor.')
    summary()
    return
  }
  await setupSolvers(release)
  await setupVoice(release)
  await setupSeparation(release)
  await setupScene(release)
  await setupLocalImage(release)
  await mkdir(marker,{recursive:true}).catch(()=>{})
  console.log('First-run setup complete.')
  summary()
}

const digest=bytes=>createHash('sha256').update(bytes).digest('hex')
const entry=fileURLToPath(import.meta.url)
const source=dirname(entry)

function restartCommand(release,hash){
  const node=quote(process.execPath)
  if(windows)return "& { $entry="+quote(join(release,'install.mjs'))+
    "; if ((Get-FileHash -Algorithm SHA256 -LiteralPath $entry).Hash -ne '"+hash+
    "') { throw 'Companion changed. Use the command from the editor.' }; & "+node+" $entry }"
  const check=process.platform==='linux'?'sha256sum':'shasum -a 256'
  return "(cd "+quote(release)+" && echo '"+hash+"  install.mjs' | "+check+" -c - && exec "+node+" ./install.mjs)"
}

async function existing(path){
  try{return await lstat(path)}
  catch(error){if(error.code!=='ENOENT')throw error}
}

async function verifyExisting(release,installerHash){
  // Check the actual files before importing any installed module. Keep user
  // data and unrelated files untouched even if a check fails.
  try{
    const hashes={...releaseFiles,'install.mjs':installerHash}
    for(const [name,hash] of Object.entries(hashes)){
      const file=join(release,name)
      if(await realpath(file)!==file||!(await lstat(file)).isFile()||digest(await readFile(file))!==hash)
        throw Error('Changed file')
    }
  }catch{
    throw Error('The local copy has changed. Move '+release+' aside and try again.')
  }
}

async function install(root){
  const temp=dirname(source)
  if(basename(source)!=='Anime Atelier Companion'||!/^atelier\.[a-zA-Z0-9]{8,32}$/.test(basename(temp))||
    dirname(temp)!==await realpath(tmpdir()))throw Error('Use the install command from the editor.')
  const archive=join(temp,'companion.zip')
  const version=digest(await readFile(archive)).slice(0,16)
  await mkdir(root,{recursive:true,mode:0o700})
  const release=join(await realpath(root),version)
  if(!await existing(release)){
    const stage=await mkdtemp(join(root,'.install-'))
    try{
      await cp(source,stage,{recursive:true})
      // Another terminal can finish the same install first. Verify its files too.
      try{await rename(stage,release)}
      catch(error){if(!['EEXIST','ENOTEMPTY'].includes(error.code))throw error}
    }finally{await rm(stage,{recursive:true,force:true})}
  }
  process.chdir(release)
  await rm(source,{recursive:true})
  await rm(archive)
  await rmdir(temp).catch(()=>{}) // The shell or OS may still hold the directory open.
  return release
}

// Where the Companion keeps its installed releases. This MUST equal
// services/paths.mjs `dataHome()` joined with 'Companion', and the command the
// editor hands the user (src/platform/web/install-command.js, via
// companion-root.mjs) MUST resolve to the same place, or an installed release
// becomes invisible to the restart/reuse path. install.mjs cannot import either
// module (it runs from two layouts and must not load release code before
// verifyExisting), so the rule is duplicated here and locked by
// tests/companion/install-flow.test.mjs.
function companionDataHome(env=process.env,platform=process.platform){
  if(env.ATELIER_HOME)return resolve(env.ATELIER_HOME)
  const home=homedir()
  // Windows keeps the application's files with the application, in LOCALAPPDATA,
  // where the API keys and the solver already were, with a fallback to the old
  // profile location when an earlier build installed there. Everywhere else the
  // root stays in the home directory, as it has always been.
  if(platform==='win32'){
    const local=join(env.LOCALAPPDATA||join(home,'AppData','Local'),'Anime Atelier')
    if(!existsSync(local)&&existsSync(join(home,'Anime Atelier')))return join(home,'Anime Atelier')
    return local
  }
  return join(home,'Anime Atelier')
}

async function start(){
  const [major,minor]=process.versions.node.split('.').map(Number)
  if(major<22||major===22&&minor<12)throw Error('Install Node.js 22.12 or later and try again.')
  const root=join(companionDataHome(),'Companion')
  const restart=/^[a-f0-9]{16}$/.test(basename(source))&&dirname(source)===await realpath(root)
  const installerHash=digest(await readFile(entry))
  const release=restart?source:await install(root)
  await verifyExisting(release,installerHash)
  process.chdir(release)
  console.log((restart?'Starting Anime Atelier Companion from ':'Anime Atelier Companion installed in ')+release)
  // The release can already be present if setup was interrupted. Only a
  // completed tools pass earns the marker, independent of the editor files.
  const marker=join(release,'.setup-complete')
  const ready=await existing(marker)
  if(ready&&!ready.isDirectory())throw Error('Unexpected setup marker at '+marker)
  const guide=()=>{
    console.log('Keep this window open. Return to the editor and click Connect if prompted. Press Ctrl+C to stop.')
    console.log('To restart later, run '+restartCommand(release,installerHash))
  }
  guide()
  const {startCompanion}=await import(pathToFileURL(join(release,'companion/main.mjs')))
  const companion=startCompanion()
  // The setup below prints a great deal, from pixi and the solver build among
  // others, and pushes the lines above out of sight. Say them again at the end.
  const summary=()=>{
    console.log('')
    console.log(companion?.ready()?'Anime Atelier Companion is ready at http://127.0.0.1:5868'
      :'Anime Atelier Companion is still waiting for port 5868. Close the other Companion.')
    guide()
  }
  // The server is listening now; run first-run setup in the background so a slow
  // or failing tool, solver or voice install can never stop the Companion from
  // launching and letting the editor connect.
  if(!ready)prepareAll(release,marker,summary)
}
// Start only when this file is the entry point, so tests can import the path
// rule above without launching a server. The end-to-end tests run this file as
// main and assert that it starts, which catches any mistake in this guard.
function invokedDirectly(){
  try{return process.argv[1]&&import.meta.url===pathToFileURL(realpathSync(process.argv[1])).href}
  catch{return false}
}
if(invokedDirectly())
  start().catch(error=>{console.error('Companion setup failed. '+error.message);process.exitCode=1})

export {companionDataHome}
