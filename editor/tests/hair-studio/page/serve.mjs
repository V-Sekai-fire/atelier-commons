// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// node tests/hair-studio/page/serve.mjs [port], or start() from a test.
// Serves the sources with no Companion and no character data.
import {resolve} from 'node:path'
import {createServer} from 'vite'
import {previewVersionPlugin} from '../../../services/preview-version.mjs'

export async function start(port=0,isolated=false){
  const root=resolve(import.meta.dirname,'../../..')
  const headers=isolated?{'Cross-Origin-Opener-Policy':'same-origin','Cross-Origin-Embedder-Policy':'require-corp'}:{}
  const server=await createServer({configFile:false,root,base:'/',mode:'web',cacheDir:'node_modules/.vite-hair-page',
    esbuild:{jsx:'automatic'},plugins:[previewVersionPlugin(true)],worker:{format:'es'},
    resolve:{alias:{'@/editor':resolve(root,'src/app/nixie/vfx-editor/editor'),'@/lib':resolve(root,'src/app/nixie/vfx-editor/lib')}},
    server:{host:'127.0.0.1',port,hmr:false,headers}})
  await server.listen()
  return {url:'http://127.0.0.1:'+server.httpServer.address().port+'/tests/hair-studio/page/index.html',close:()=>server.close()}
}
if(process.argv[1]&&resolve(process.argv[1])===import.meta.filename)console.log((await start(Number(process.argv[2])||5899)).url)
