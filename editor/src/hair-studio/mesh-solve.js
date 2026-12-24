// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Each solve owns one cancellable worker. On non-isolated hosts the solver
// runs single-threaded inside that worker, without opening another window.
// That can take minutes for a dense mesh, so only stop a solve that hangs.
// type 'solveCards' returns textured cards. Without one, the result is strands.
export async function meshSolve(mesh,params,progress,signal,type){
  if(signal.aborted)throw Error('Solve cancelled')
  const worker=new Worker(import.meta.env.BASE_URL+'hair-solver/solver-worker.js?v=140',{type:'module'})
  let timer,cancel
  try{
    return await new Promise((resolve,reject)=>{
      const fail=message=>reject(Error(message))
      cancel=()=>fail('Solve cancelled')
      signal.addEventListener('abort',cancel)
      window.addEventListener('pagehide',cancel)
      timer=setTimeout(()=>fail('Hair solve timed out. Try a simpler mesh.'),600000)
      worker.onmessage=({data})=>{
        if(data.type==='progress')progress(data.percent)
        if(data.type==='done')resolve(data.groom)
        if(data.type==='cardsDone')resolve(data.cards)
        if(data.type==='error')fail(data.error)
      }
      worker.onmessageerror=()=>fail('Could not transfer the hair mesh.')
      worker.onerror=e=>fail(e.message||'Could not start the hair solver. Check your connection and try again.')
      const transfers=[mesh.positions.buffer,mesh.indices.buffer]
      if(mesh.triangleUv)transfers.push(mesh.triangleUv.buffer,mesh.baseColorTex.rgba8.buffer)
      worker.postMessage({type,mesh,params},transfers)
    })
  }finally{
    clearTimeout(timer)
    signal.removeEventListener('abort',cancel)
    window.removeEventListener('pagehide',cancel)
    worker.terminate()
  }
}
