// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Explicit setup only. The listener never installs software or runs this module.
import {spawnSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {existsSync, mkdirSync, mkdtempSync, renameSync, rmSync, writeFileSync} from 'node:fs'
import {dirname, join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {nativeRuntime, mingwVersion, mingwFolder, mingwSha256, mingwClang} from '../native.mjs'
import {installClothBase} from '../../services/cloth-python.mjs'

function execute(program, args, {capture = false, env = process.env} = {}) {
  const result = spawnSync(program, args, {
    env, encoding: 'utf8', stdio: capture ? ['ignore', 'pipe', 'inherit'] : 'inherit',
  })
  if (result.error?.code === 'ENOENT') throw new Error(`Could not find ${program}. Check the prerequisites in README.txt.`)
  if (result.error) throw result.error
  if (result.status !== 0) throw new Error(`${program} failed. Review the output above, then try setup again.`)
  return result.stdout?.trim()
}

// Keep a failed clone out of the live directory and never reset existing work.
function checkout(root, name, url, revision, run) {
  const dir = join(root, name)
  function verify(path) {
    const head = run('git.exe', ['-C', path, 'rev-parse', 'HEAD'], {capture: true})
    const changes = run('git.exe', ['-C', path, 'status', '--porcelain', '--untracked-files=no'], {capture: true})
    if (head !== revision || changes) throw new Error(`Expected a clean ${revision} checkout in ${path}. Your files were left in place.`)
  }
  if (existsSync(dir)) {
    verify(dir)
  } else {
    const temp = mkdtempSync(join(root, `.${name}-`))
    try {
      run('git.exe', ['clone', '--no-checkout', url, temp])
      run('git.exe', ['-C', temp, 'checkout', '--detach', revision])
      verify(temp)
      renameSync(temp, dir)
    } finally {
      rmSync(temp, {recursive: true, force: true})
    }
  }
  return dir
}

// A pinned llvm-mingw toolchain (clang targeting x86_64-w64-windows-gnu). The
// native accelerator is a stable-ABI (abi3) extension, so clang builds it with
// no Visual Studio or MSVC build tools, linking only against the environment's
// python3.dll and the UCRT. Downloaded and verified like the pixi binary, never
// taken from the host, and kept under the space-free cloth-bake root. The
// version and paths live in ./toolchain.mjs so native.mjs can reuse them.
async function ensureLlvmMingw(root, run = execute) {
  const home = join(root, 'llvm-mingw')
  const clang = mingwClang(root)
  if (existsSync(clang)) return clang
  mkdirSync(home, {recursive: true})
  const temp = mkdtempSync(join(home, '.download-'))
  try {
    const url = `https://github.com/mstorsjo/llvm-mingw/releases/download/${mingwVersion}/${mingwFolder}.zip`
    console.log('Downloading the llvm-mingw C toolchain (about 190 MB)...')
    const response = await fetch(url, {signal: AbortSignal.timeout(600000)})
    if (!response.ok) throw new Error('Could not download the llvm-mingw toolchain. Check your connection and try again.')
    const data = Buffer.from(await response.arrayBuffer())
    if (createHash('sha256').update(data).digest('hex') !== mingwSha256)
      throw new Error('The llvm-mingw toolchain failed its integrity check. Try setup again.')
    const zip = join(temp, 'llvm-mingw.zip')
    writeFileSync(zip, data)
    run(join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'tar.exe'), ['-xf', zip, '-C', temp])
    const extracted = join(temp, mingwFolder)
    if (!existsSync(join(extracted, 'bin', 'x86_64-w64-mingw32-clang.exe')))
      throw new Error('The llvm-mingw toolchain was incomplete after extraction.')
    rmSync(join(home, mingwFolder), {recursive: true, force: true})
    renameSync(extracted, join(home, mingwFolder))
  } finally {
    rmSync(temp, {recursive: true, force: true})
  }
  return clang
}

export async function installCloth({root, bakeCommand} = nativeRuntime(), run = execute,
  install = installClothBase, toolchain = ensureLlvmMingw) {
  run('git.exe', ['--version'])
  mkdirSync(root, {recursive: true})
  const source = checkout(root, 'source', 'https://github.com/Ni-zav/nedo-blender.git',
    '50feb2ca5fa6e9c20010ca0a78c32f7b3c757720', run)
  // The portable Warp kernels live in this checkout alongside the Mac backend.
  checkout(root, 'metal', 'https://github.com/eDeveloperOZ/NeDO-Metal.git',
    '6322482fb651c9f0c5016c982587b8d3acc442a2', run)
  // A pinned pixi install of NumPy, SciPy and Warp. The installer is verified.
  await install(root, {progress: ({message}) => console.log(message)})
  const cloth = bakeCommand(null)
  const garment = bakeCommand('auto')
  const python = cloth.program
  if (!existsSync(python)) throw new Error(`Incomplete Python environment under ${join(root, 'env')}. Move it aside and run setup again.`)
  // Build the stable-ABI native accelerator from the pinned checkout with the
  // pinned llvm-mingw clang -- no Visual Studio, no MSVC build tools. module.c
  // includes nedo_core.c, so it is one translation unit; it links against the
  // environment's python3.dll (the limited-ABI forwarder) and the UCRT, and
  // installs beside the interpreter where NeDO's wheel would have placed it.
  const clang = await toolchain(root, run)
  const prefix = dirname(python)
  run(clang, ['-shared', '-O2', '-std=c11', '-DPy_LIMITED_API=0x030B0000', '-fvisibility=hidden',
    '-I', join(source, 'nedo_sim', 'core', 'native'), '-I', join(prefix, 'include'),
    join(source, 'packaging', 'native', 'module.c'), join(prefix, 'python3.dll'),
    '-o', join(prefix, 'Lib', 'site-packages', '_nedo_blender_native.pyd')])
  run(python, [...cloth.args, '--probe'], cloth.options)
  run(garment.program, [...garment.args, '--probe'], garment.options)
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try {
    if (process.platform !== 'win32') throw new Error('Use this setup on Windows.')
    await installCloth()
    console.log('Cloth baking is ready. Restart Anime Atelier Companion and connect in the editor.')
  } catch (error) {
    console.error(error.message)
    process.exitCode = 1
  }
}
