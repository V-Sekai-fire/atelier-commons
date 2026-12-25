// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// What the page's own build of the solver makes of hair on moving bones, for
// another program to repeat (client/tests/avbd_hair/parity_test.gd):
//   node tests/physics/hang_tape.mjs OUT [HAIR]
// HAIR is a file of a hairstyle that moves; without it, straight hair round a
// ball of a head is used, which may go anywhere. The head turns, nods and goes
// about, the push swings, and the frames are not all as long.
import {readFileSync,writeFileSync} from 'node:fs'
import {pathToFileURL} from 'node:url'
import {hang,knots,numbers,packed,version} from '../../src/physics/strands/hang.js'
import {read_arrays,write_arrays} from '../../src/physics/strands/file.js'
import {core} from '../../src/physics/avbd_core.js'

const frames=180
export function ball(){
  const radius=.09,count=60,guides=new Float32Array(3*knots*count)
  for(let g=0;g<count;g++)for(let j=0;j<knots;j++){
    const around=2*Math.PI*g/count,away=radius+.012
    guides.set([away*Math.cos(around),.02-.25*j/(knots-1),away*Math.sin(around)],3*(g*knots+j))
  }
  const rests=[[1,0,0,0, 0,1,0,1.5, 0,0,1,0],[1,0,0,0, 0,1,0,1.3, 0,0,1,0]]
  const hair=hang({guides,holds:new Float32Array(count).fill(.05),bones:rests.flat(),numbers:numbers({stiffness:53,damping:16}),every:2,rate:240,
    shapes:[[0,0,1.5,0,radius,0,1.44,0,radius],[1,-.15,1.3,0,.05,.15,1.3,0,.05]]})
  return {settings:{motion:{version,bones:['head','chest'],rests,bone:0,metre:1,timing:[240,.1,.5],gravity:5,air:12,air_most:15},replaces:{materials:['Hair'],chains:['Hair.Root']},skin_size:[1,1],
    tint:[.1,.1,.1],accent:[.1,.1,.1],sun:[0,1,0],skull:[0,0,0],finish:[.0001,1,.3,.1],power:1},
  arrays:{fibers:guides,guides,ids:Uint16Array.from({length:count},(_,g)=>g),shade:new Float32Array(count).fill(1),skin:new Uint8Array(1),...packed(hair)}}
}
// Every frame of the recording. before and after are called about each run of
// each solver with its number and its memory, integers and reals.
export function play({settings,arrays},before=()=>{},after=()=>{}){
  const {rests,timing}=settings.motion,bones=rests.length

  // The page's core on the memory as the file has it.
  const memory=new WebAssembly.Memory({initial:2,maximum:32768}),page=65536
  const {exports}=new WebAssembly.Instance(new WebAssembly.Module(Buffer.from(core,'base64')),{env:{memory}})
  let end=exports.__heap_base.value+15&~15,i_from=0,d_from=0
  const solvers=[]
  for(let s=0;s<arrays.solver_sizes.length;s+=2){
    const [ni,nd]=arrays.solver_sizes.subarray(s,s+2),i_at=end,d_at=i_at+4*ni+15&~15
    end=d_at+8*nd+15&~15
    if(end>memory.buffer.byteLength)memory.grow(Math.ceil((end-memory.buffer.byteLength)/page))
    new Int32Array(memory.buffer,i_at,ni).set(arrays.solver_integers.subarray(i_from,i_from+ni));i_from+=ni
    new Float64Array(memory.buffer,d_at,nd).set(arrays.solver_reals.subarray(d_from,d_from+nd));d_from+=nd
    solvers.push({ni,nd,i_at,d_at})
  }
  // Rotation about y by a and then x by b, as a unit quaternion's matrix.
  const pose=(a,b,to)=>{const [c,s,k,l]=[Math.cos(a),Math.sin(a),Math.cos(b),Math.sin(b)];return [c,s*l,s*k,to[0], 0,k,-l,to[1], -s,c*l,c*k,to[2]]}
  const times=new Float64Array(frames),pushes=new Float64Array(3*frames),poses=new Float64Array(12*bones*frames),knot_count=arrays.guides.length/3,moved=new Float32Array(4*knot_count*frames)
  for(let f=0;f<frames;f++){
    const t=f/60,turn=pose(.6*Math.sin(5*t),.25*Math.sin(3*t),[0,0,0]),go=[.1*Math.sin(2*t),.03*Math.sin(7*t),.05*Math.sin(3*t)]
    times[f]=f%7===3?1/45:f%11===5?1/90:1/60
    pushes.set([t>1&&t<2?12*Math.sin(12*t):0,0,t>2?3:0],3*f)
    rests.forEach((rest,b)=>{
      // Turned about the hair's bone, so nothing is pulled apart.
      const about=[3,7,11].map(k=>rests[0][k]),m=b?[1,0,0,0, 0,1,0,0, 0,0,1,0]:turn
      for(let r=0;r<3;r++){
        const row=m.slice(4*r,4*r+3)
        for(let c=0;c<3;c++)poses[12*(bones*f+b)+4*r+c]=row[0]*rest[c]+row[1]*rest[4+c]+row[2]*rest[8+c]
        poses[12*(bones*f+b)+4*r+3]=[0,1,2].reduce((a,k)=>a+row[k]*(rest[4*k+3]-about[k]),about[r]+go[r])
      }
    })
    let k=4*knot_count*f
    for(const solver of solvers){
      const {ni,nd,i_at,d_at}=solver,N=new Int32Array(memory.buffer,i_at,ni),D=new Float64Array(memory.buffer,d_at,nd),frame=N[14]
      D.set(poses.subarray(12*bones*f,12*bones*(f+1)),N[frame+1]+12*bones)
      D.set([times[f],...timing,0,-settings.motion.gravity/settings.motion.metre,0,...pushes.subarray(3*f,3*f+3),
        settings.motion.air,settings.motion.air_most/settings.motion.metre],N[frame+10])
      N[0]=2
      before(solvers.indexOf(solver),N,D)
      exports.avbd_run(i_at,ni,d_at,nd)
      after(solvers.indexOf(solver),N,D)
      const at=N[frame+9]+N[1]+N[frame+7]
      for(let o=0;o<N[frame+7];o++,k+=4)for(let c=0;c<3;c++)moved[k+c]=D[at+3*o+c]
    }
  }
  const last=new Float64Array(solvers.reduce((a,s)=>a+s.nd,0))
  solvers.reduce((a,{nd,d_at})=>(last.set(new Float64Array(memory.buffer,d_at,nd),a),a+nd),0)
  return {times,pushes,poses,moved,last}
}

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const [,,out,from]=process.argv,hair=from?read_arrays(new Uint8Array(readFileSync(from))):ball()
  writeFileSync(out,write_arrays(hair.settings,{...hair.arrays,...play(hair)}))
}
