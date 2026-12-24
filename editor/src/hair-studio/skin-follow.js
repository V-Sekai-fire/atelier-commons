// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Hair on the scalp moves with the skull. A beard grows on skin that the jaw
// moves, so each strand turns and travels with the place it is rooted at.
import {projector} from '../portrait/attachment.js'
import {stride} from './curves.js'

const unit=v=>{const l=Math.hypot(...v)||1;return v.map(x=>x/l)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
// An upright frame at a place on the skin, from two others beside it.
function frame(p,i){
  const at=k=>[p[i+k]-p[i],p[i+k+1]-p[i+1],p[i+k+2]-p[i+2]]
  const x=unit(at(3)),z=unit(cross(x,at(6)))
  return [x,cross(z,x),z]
}
// The rotation between two frames, as a quaternion.
function turn(a,b,out,o){
  const m=(r,c)=>b[0][r]*a[0][c]+b[1][r]*a[1][c]+b[2][r]*a[2][c]
  const xx=m(0,0),yy=m(1,1),zz=m(2,2)
  const q=[Math.max(0,1+xx-yy-zz),Math.max(0,1-xx+yy-zz),Math.max(0,1-xx-yy+zz),Math.max(0,1+xx+yy+zz)].map(v=>Math.sqrt(v)/2)
  out[o]=Math.sign(m(2,1)-m(1,2))*q[0];out[o+1]=Math.sign(m(0,2)-m(2,0))*q[1];out[o+2]=Math.sign(m(1,0)-m(0,1))*q[2];out[o+3]=q[3]
}

/**
 * @param roots places of the strands on the template head, three numbers each
 * @param guides the guides on the template head and @param ids the guide of each strand
 * @param head the head that the strands were fitted to
 */
export function skinFollow({anchor,triangles},roots,guides,ids,head){
  const project=projector({anchor,triangles},true,true,true),bind=project(roots)
  const places=new Float32Array(guides.length/stride*9),step=.004
  for(let i=0;i<places.length;i+=9){
    const p=[...guides.subarray(i/9*stride,i/9*stride+3)]
    const side=unit(cross([0,1,0],[p[0],0,p[2]-.01]))
    for(let d=0;d<3;d++){places[i+d]=p[d];places[i+3+d]=p[d]+step*side[d];places[i+6+d]=p[d]+(d===1?step:0)}
  }
  const bindFrames=project(places),still=new Float32Array(places.length),now=new Float32Array(places.length)
  const rest=new Float32Array(roots.length),at=new Float32Array(roots.length),turns=new Float32Array(places.length/9*4)
  bind(rest,head);bindFrames(still,head)
  // Three texels a strand: its root when fitted, its root now, its rotation.
  const count=roots.length/3,data=new Float32Array(Math.ceil(count/200)*200*12)
  for(let i=0;i<count;i++)data.set(rest.subarray(3*i,3*i+3),12*i)
  return function follow(next){
    bind(at,next);bindFrames(now,next)
    for(let i=0;i<places.length;i+=9)turn(frame(still,i),frame(now,i),turns,i/9*4)
    for(let i=0;i<count;i++){
      for(let d=0;d<3;d++)data[12*i+4+d]=at[3*i+d]
      for(let d=0;d<4;d++)data[12*i+8+d]=turns[4*ids[i]+d]
    }
    return data
  }
}
