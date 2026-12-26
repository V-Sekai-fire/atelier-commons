// documentation_server.mjs <old editor directory> <new editor directory>
//
// The editor's server before and after it learned the three paths of the documents. Each directory holds
// deploy/*.mjs and output/web/ with the same files: a small stand-in for the editor's build, and the
// bundle of the documents. Every path of the editor must answer with the same status, type and bytes from
// both servers. The new server must answer a directory of the documents with its index.html and a missing
// page with that set's 404.html. The planted control asks the old server for the same and must not get it.
import {spawn} from 'node:child_process'
import {readFile} from 'node:fs/promises'

const [oldDirectory, newDirectory] = process.argv.slice(2)
const findings = []

async function start(directory, port) {
  const child = spawn(process.execPath, ['deploy/web.mjs'], {cwd: directory, env: {...process.env, PORT: String(port), ANIME_ATELIER_WEB_HOST: '127.0.0.1'}})
  await new Promise((resolve, reject) => {
    child.stdout.on('data', (data) => { if (String(data).includes('static editor at')) resolve() })
    child.on('exit', (code) => reject(new Error('the server stopped with ' + code)))
    setTimeout(() => reject(new Error('the server did not start')), 20000)
  })
  return child
}
async function ask(port, path) {
  const answer = await fetch('http://127.0.0.1:' + port + path, {redirect: 'manual'})
  return {status: answer.status, type: answer.headers.get('content-type'), location: answer.headers.get('location'),
    cache: answer.headers.get('cache-control'), body: Buffer.from(await answer.arrayBuffer())}
}
const same = (a, b) => a.status === b.status && a.type === b.type && a.cache === b.cache && a.body.equals(b.body)

const before = await start(oldDirectory, 18561)
const after = await start(newDirectory, 18562)
try {
  const editorPaths = ['/', '/editor', '/index.html', '/editor.html', '/assets/app.js', '/companion/manifest.json', '/no_such_page',
    '/assets/', '/assets', '/.hidden', '/library/nothing', '/style', '/commonsense', '/documentsx']
  for (const path of editorPaths) {
    const [one, two] = [await ask(18561, path), await ask(18562, path)]
    if (!same(one, two)) findings.push('the editor path ' + path + ' answers differently: ' + one.status + ' then ' + two.status)
  }
  const file = async (path) => readFile(newDirectory + '/output/web/' + path)
  const expectations = async (port) => {
    const missed = []
    for (const section of ['style-guide', 'commons', 'documents']) {
      const bare = await ask(port, '/' + section)
      if (bare.status !== 308 || bare.location !== '/' + section + '/') missed.push('/' + section + ' does not go to /' + section + '/')
      const index = await ask(port, '/' + section + '/')
      if (index.status !== 200 || !index.body.equals(await file(section + '/index.html'))) missed.push('/' + section + '/ is not its index.html')
      const missing = await ask(port, '/' + section + '/no_such_page.html')
      if (missing.status !== 404 || !missing.body.equals(await file(section + '/404.html'))) missed.push('a missing page under /' + section + '/ is not its 404.html')
    }
    const types = {'/style-guide/Documentation-style-guide.pdf': 'application/pdf', '/style-guide/Documentation-style-guide.epub': 'application/epub+zip',
      '/documents/design/fonts/IBMPlexSans.ttf': 'font/ttf', '/documents/glossary/index.html': 'text/html; charset=utf-8',
      '/documents/mascot/fox.json': 'application/json', '/documents/mascot/fox.svg': 'image/svg+xml',
      '/documents/glossary/V-Sekai-glossary.pdf': 'application/pdf', '/documents/glossary/V-Sekai-glossary.epub': 'application/epub+zip', '/documents/design/dist/css/tokens.css': 'text/css'}
    for (const [path, type] of Object.entries(types)) {
      const answer = await ask(port, path)
      if (answer.status !== 200 || answer.type !== type) missed.push(path + ' is ' + answer.status + ' ' + answer.type + ', not ' + type)
    }
    return missed
  }
  findings.push(...await expectations(18562))
  const control = await expectations(18561)
  console.log(control.length ? 'caught  the server before the change, asked for the same: ' + control[0] : 'NOT CAUGHT  the server before the change passes the same questions')
  if (!control.length) findings.push('the planted control was not caught')
  console.log('server: ' + editorPaths.length + ' paths of the editor compared, 3 document paths asked')
} finally {
  before.kill()
  after.kill()
}
for (const finding of findings) console.log('  ' + finding)
console.log(findings.length + ' finding(s)')
process.exit(findings.length ? 1 : 0)
