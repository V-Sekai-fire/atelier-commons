// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// SO(3) as the TUI describes it: a rotation is an axis and an angle in
// degrees, and the same rotation as a quaternion and as a 3x3 matrix.
// Vectors are three numbers. Pure: no DOM.
export const v3={
  add:(a,b)=>[a[0]+b[0],a[1]+b[1],a[2]+b[2]],
  scale:(a,s)=>[a[0]*s,a[1]*s,a[2]*s],
  dot:(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2],
  cross:(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],
  length:a=>Math.hypot(...a),
  normalize:a=>{const l=v3.length(a);return l>0?v3.scale(a,1/l):[0,0,0]}
}
export const identity=Object.freeze({axis:[0,1,0],angle:0,quaternion:[0,0,0,1],matrix:[[1,0,0],[0,1,0],[0,0,1]],vector:[0,0,0]})
export function axisAngleToQuaternion(axis,angleDeg){
  const [x,y,z]=v3.normalize(axis)
  const half=angleDeg*Math.PI/360
  return [x*Math.sin(half),y*Math.sin(half),z*Math.sin(half),Math.cos(half)]
}
export function quaternionToMatrix(q){
  const [x,y,z,w]=q
  return [
    [1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],
    [2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],
    [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]
  ]
}
export function matrixToAxisAngle(m){
  const trace=m[0][0]+m[1][1]+m[2][2]
  const angle=Math.acos(Math.min(1,Math.max(-1,(trace-1)/2)))*180/Math.PI
  if(angle<1e-6)return {axis:[0,1,0],angle:0}
  const s=2*Math.sin(angle*Math.PI/180)
  return {axis:[(m[2][1]-m[1][2])/s,(m[0][2]-m[2][0])/s,(m[1][0]-m[0][1])/s],angle}
}
export function eulerXYZToQuaternion(xDeg,yDeg,zDeg){
  const qx=axisAngleToQuaternion([1,0,0],xDeg)
  const qy=axisAngleToQuaternion([0,1,0],yDeg)
  const qz=axisAngleToQuaternion([0,0,1],zDeg)
  const multiply=(a,b)=>[
    a[3]*b[0]+a[0]*b[3]+a[1]*b[2]-a[2]*b[1],
    a[3]*b[1]-a[0]*b[2]+a[1]*b[3]+a[2]*b[0],
    a[3]*b[2]+a[0]*b[1]-a[1]*b[0]+a[2]*b[3],
    a[3]*b[3]-a[0]*b[0]-a[1]*b[1]-a[2]*b[2]
  ]
  return multiply(multiply(qz,qy),qx)
}
export function rotateVector(q,v){
  const [x,y,z,w]=q
  const t=v3.scale(v3.cross([x,y,z],v),2)
  return v3.add(v3.add(v,v3.scale(t,w)),v3.cross([x,y,z],t))
}
export function describeRotation(q){
  const {axis,angle}=matrixToAxisAngle(quaternionToMatrix(q))
  const m=quaternionToMatrix(q)
  const rows=m.map(r=>r.map(v=>v.toFixed(4)).join(' ')).join('\n  ')
  return `axis (${axis.map(v=>v.toFixed(4)).join(', ')}) ${angle.toFixed(2)}°\nquat (${q.map(v=>v.toFixed(4)).join(', ')})\nmatrix\n  ${rows}`
}
