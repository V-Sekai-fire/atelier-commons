// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Bake the content library into the web image. The library objects live in the
// `library-v1` GitHub release as an OCI image whose blobs are named by their
// content sha256 -- exactly the names deploy/web.mjs serves at /library/<sha>.
// Download that release asset, verify each catalogued object's blob, and lay it
// down under output/web/library/ so the static Fly image serves it from disk
// (no bucket signer needed). Idempotent; verifies every byte.
import {execFileSync} from 'node:child_process'
import {createHash} from 'node:crypto'
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises'
import {existsSync} from 'node:fs'
import {tmpdir} from 'node:os'
import {join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {libraryObjects} from '../services/content-catalog.mjs'

const tag = 'library-v1'
const repo = process.env.GITHUB_REPOSITORY || 'V-Sekai-fire/atelier-editor'
const token = process.env.GH_TOKEN || process.env.GITHUB_TOKEN
if (!token) throw new Error('bake-library: set GH_TOKEN or GITHUB_TOKEN to read the private release.')
const api = 'https://api.github.com'
const headers = {Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json', 'User-Agent': 'atelier-build'}
const out = fileURLToPath(new URL('../output/web/library/', import.meta.url))
const digest = bytes => createHash('sha256').update(bytes).digest('hex')

const release = await (await fetch(`${api}/repos/${repo}/releases/tags/${tag}`, {headers})).json()
const asset = (release.assets || []).find(a => a.name.endsWith('.oci.tar.gz'))
if (!asset) throw new Error('bake-library: no .oci.tar.gz asset on release ' + tag)

const work = await mkdtemp(join(tmpdir(), 'atelier-library-'))
try {
  const tgz = join(work, 'library.oci.tar.gz')
  const res = await fetch(`${api}/repos/${repo}/releases/assets/${asset.id}`,
    {headers: {...headers, Accept: 'application/octet-stream'}})
  if (!res.ok) throw new Error('bake-library: asset download failed (HTTP ' + res.status + ')')
  await writeFile(tgz, Buffer.from(await res.arrayBuffer()))
  // Extract from inside the work dir with a relative name: a Windows "C:\" path
  // as a tar argument is read as a remote host by GNU tar.
  execFileSync('tar', ['-xzf', 'library.oci.tar.gz'], {cwd: work, stdio: 'inherit'})

  // Unique set of catalogued object digests (manifests + files).
  const shas = [...new Set([...libraryObjects.values()].map(r => r.sha256))]
  await mkdir(out, {recursive: true})
  let written = 0, bytes = 0
  for (const sha of shas) {
    const blob = join(work, 'blobs', 'sha256', sha)
    if (!existsSync(blob)) throw new Error('bake-library: missing library blob ' + sha + ' in the OCI image')
    const data = await readFile(blob)
    if (digest(data) !== sha) throw new Error('bake-library: blob ' + sha + ' failed its integrity check')
    await writeFile(join(out, sha), data)
    written++; bytes += data.length
  }
  console.log(`bake-library: wrote ${written} objects (${(bytes / 1e6).toFixed(1)} MB) to output/web/library/`)
} finally {
  await rm(work, {recursive: true, force: true})
}
