// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The host of strands.c, and the strands and movements that try it.
import {readFileSync} from 'node:fs'
import {scalpOrigin} from '../../../src/hair-studio/scalp-field.js'
import {shakeForce,dt} from '../../../src/hair-studio/dynamics.js'

export {dt}
export const count=24,cells=48,cell=.006,drag=28.8
export const ball={center:scalpOrigin,radius:.1,stiffness:1e7}
const lengths={long:.32,short:.07,curled:.2}

// Strands that lie on a round head, then hang. `turn` is the way each one
// faces. A curled one waves away from the head, never into it.
export function styled(name,turn){
  const shape=new Float64Array(3*count),clear=ball.radius+.002,first=.45
  for(let j=0;j<count;j++){
    const s=lengths[name]*j/(count-1),on=Math.min(s/clear,Math.PI/2-first),angle=first+on,hang=s-on*clear
    const out=name==='curled'?.007*(1-Math.cos(9*j/(count-1)*2)):0,r=clear+out
    const across=r*Math.sin(angle),side=name==='curled'?.005*Math.sin(9*j/(count-1)*2):0
    shape[3*j]=scalpOrigin[0]+across*Math.cos(turn)-side*Math.sin(turn)
    shape[3*j+1]=scalpOrigin[1]+r*Math.cos(angle)-hang
    shape[3*j+2]=scalpOrigin[2]+across*Math.sin(turn)+side*Math.cos(turn)
  }
  return shape
}
export const pulls=Array.from({length:count},(_,j)=>(.002+.36*.056+.002*(1-j/(count-1)))/dt**2)
export const bending=name=>9.4e-4/(lengths[name]/(count-1))

// A turn of the head by about a radian in 0.35 s, there and back, in the
// numbers that preview.js hands on: minus the angular acceleration, less air
// drag, and never over 60.
function head_turn(time){
  const swing=(start,sign)=>{
    const t=(time-start)/.35
    return t<=0||t>=1?[0,0]:[sign*2/.35*Math.sin(Math.PI*t)**2,sign*2*Math.PI/.35**2*Math.sin(2*Math.PI*t)]
  }
  const [a,b]=[swing(.1,1),swing(.8,-1)]
  return Math.max(-60,Math.min(60,-a[1]-b[1]-12*(a[0]+b[0])))
}
export const movements={
  shake:time=>({shake:shakeForce(time),wind:0,turn:0}),
  wind:()=>({shake:0,wind:1,turn:0}),
  'head turn':time=>({shake:0,wind:0,turn:head_turn(time)})
}
// The same load for the reference, a point at a time. The phase of the wind
// goes by the styled place, so that no sine is taken in the kernel.
export function load(movement,shape,id=0){
  return (time,j,place)=>{
    const {shake,wind,turn}=movements[movement](time),phase=.002*(id*count+j)
    return [shake*(.6+2*j/(count-1))+wind*(13+5*Math.sin(4*time+9*shape[3*j+1]))+turn*(place[2]-scalpOrigin[2]),-5,
      wind*4*Math.sin(6*time+phase)-turn*(place[0]-scalpOrigin[0])]
  }
}
export function instantiate(file,strands,name){
  const {exports:e}=new WebAssembly.Instance(new WebAssembly.Module(readFileSync(file)),{})
  const Real=e.real_size()===4?Float32Array:Float64Array,view=(at,n,Type=Real)=>new Type(e.memory.buffer,at,n)
  const shape=view(e.shape_at(),3*count*strands),input=view(e.input_at(),24),output=view(e.output_at(),3*count*strands)
  const pull=view(e.pulls_at(),count*strands),waves=view(e.waves_at(),4*count*strands),head=view(e.head_at(),4*cells**3,Float32Array)
  const shapes=Array.from({length:strands},(_,i)=>styled(name,2*Math.PI*i/strands))
  shapes.forEach((s,i)=>{
    shape.set(s,3*count*i);pull.set(pulls,count*i)
    for(let j=0;j<count;j++){
      const a=9*s[3*j+1],b=.002*(i*count+j)
      waves.set([Math.sin(a),Math.cos(a),Math.sin(b),Math.cos(b)],4*(i*count+j))
    }
  })
  view(e.bending_at(),strands).fill(bending(name))
  for(let k=0,n=0;k<cells;k++)for(let j=0;j<cells;j++)for(let i=0;i<cells;i++,n+=4){
    const p=[i,j,k].map(v=>(v+.5-cells/2)*cell),l=Math.hypot(...p)
    head.set([p[0]/l,p[1]/l,p[2]/l,l-ball.radius],n)
  }
  e.start(strands)
  let steps=0,pulled=1
  return {shapes,output,exports:e,
    // One of the editor's steps, in `parts`.
    step(movement,parts,sweeps,{pulling=1,contact=1}={}){
      if(pulling!==pulled){
        for(let i=0;i<pull.length;i++)pull[i]=pulling*pulls[i%count]
        pulled=pulling
        e.start(strands)
      }
      const h=dt/parts
      for(let part=0;part<parts;part++){
        const time=++steps*h,{shake,wind,turn}=movements[movement](time)
        input.set([h,drag,1e9,contact*ball.stiffness,shake,0,-5,0,0,turn,0,wind,
          Math.sin(4*time),Math.cos(4*time),Math.sin(6*time),Math.cos(6*time),...scalpOrigin,cell])
        e.step(strands,sweeps)
      }
    },
    // Places of one strand, in metres.
    place(i){
      e.write(strands)
      return shapes[i].map((v,k)=>v+output[3*count*i+k])
    }}
}
