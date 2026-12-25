// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Bake the content library into the web image. The library objects live in the
// `library-v1` GitHub release as an OCI image whose blobs are named by their
// content sha256 -- exactly the names deploy/web.mjs serves at /library/<sha>.
// Download that release asset, verify each catalogued object's blob, and lay it
// down under output/web/library/ so the static Fly image serves it from disk
// (no bucket signer needed). Idempotent; verifies every byte.
// The parametric packs come from the `library-v2` release the same way. Its 18+
// archive is laid down under library/adult/, which the web host gates.
// --packs <folder> reads locally built v2 archives instead, without v1 or a token.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises'
import {existsSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {dirname, join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {libraryObjects} from '../services/content-catalog.mjs'
import {libraryPacks, packAssets, packPath, packRepository, packTag} from '../services/library-packs.mjs'

const localPacks = process.argv[2] === '--packs' ? process.argv[3] : null
if (process.argv.length > 2 && !localPacks) throw new Error('bake-library: expected --packs <folder> or no arguments.')
const token = process.env.GH_TOKEN || process.env.GITHUB_TOKEN
if (!token && !localPacks) throw new Error('bake-library: set GH_TOKEN or GITHUB_TOKEN to read the private release.')
const api = 'https://api.github.com'
const headers = {Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'User-Agent': 'atelier-build'}
const web = fileURLToPath(new URL('../output/web/', import.meta.url))
const digest = bytes => createHash('sha256').update(bytes).digest('hex')

async function fromRelease(repo, tag, matches) {
  const response = await fetch(`${api}/repos/${repo}/releases/tags/${tag}`, {headers})
  if (!response.ok) throw new Error('bake-library: release ' + tag + ' unavailable (HTTP ' + response.status + ')')
  const asset = ((await response.json()).assets || []).find(a => matches(a.name))
  if (!asset) throw new Error('bake-library: no matching .oci.tar.gz asset on release ' + tag)
  const res = await fetch(`${api}/repos/${repo}/releases/assets/${asset.id}`,
    {headers: {...headers, Accept: 'application/octet-stream'}})
  if (!res.ok) throw new Error('bake-library: asset download failed (HTTP ' + res.status + ')')
  return Buffer.from(await res.arrayBuffer())
}

// Lay down each wanted [web path, sha256] from one OCI archive.
async function bake(label, archive, wanted) {
  const work = await mkdtemp(join(tmpdir(), 'atelier-library-'))
  try {
    await writeFile(join(work, 'library.oci.tar.gz'), archive)
    // Extract from inside the work dir with a relative name: a Windows "C:\" path
    // as a tar argument is read as a remote host by GNU tar.
    execFileSync('tar', ['-xzf', 'library.oci.tar.gz'], {cwd: work, stdio: 'inherit'})
    let bytes = 0
    for (const [path, sha] of wanted) {
      const blob = join(work, 'blobs', 'sha256', sha)
      if (!existsSync(blob)) throw new Error('bake-library: missing library blob ' + sha + ' in the OCI image')
      const data = await readFile(blob)
      if (digest(data) !== sha) throw new Error('bake-library: blob ' + sha + ' failed its integrity check')
      await mkdir(dirname(join(web, path)), {recursive: true})
      await writeFile(join(web, path), data)
      bytes += data.length
    }
    console.log(`bake-library: ${label}: wrote ${wanted.length} objects (${(bytes / 1e6).toFixed(1)} MB)`)
  } finally {
    await rm(work, {recursive: true, force: true})
  }
}

if (!localPacks) {
  // Unique set of catalogued object digests (manifests + files).
  const shas = [...new Set([...libraryObjects.values()].map(r => r.sha256))]
  const archive = await fromRelease(process.env.GITHUB_REPOSITORY || 'V-Sekai-fire/atelier-editor', 'library-v1',
    name => name.endsWith('.oci.tar.gz'))
  await bake('library-v1', archive, shas.map(sha => ['library/' + sha, sha]))
}
for (const [key, adult] of [['main', false], ['adult', true]]) {
  const wanted = libraryPacks.filter(pack => pack.adult === adult).map(pack => [packPath(pack), pack.sha256])
  if (!wanted.length) continue
  const archive = localPacks ? await readFile(join(localPacks, packAssets[key]))
    : await fromRelease(packRepository, packTag, name => name === packAssets[key])
  await bake(packTag + ' ' + key, archive, wanted)
}
