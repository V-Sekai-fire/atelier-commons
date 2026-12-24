// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A second, separate check of the settled shape: Newton's method on the
// conditions of rest (forces balanced by the pressure that keeps the volume
// and by the limits that are touched), with a dense numeric Jacobian.
import {world} from './solve.mjs'

function solve_dense(A,b){
  const n=b.length
  for(let c=0;c<n;c++){
    let r=c
    for(let i=c+1;i<n;i++)if(Math.abs(A[i][c])>Math.abs(A[r][c]))r=i
    ;[A[c],A[r]]=[A[r],A[c]];[b[c],b[r]]=[b[r],b[c]]
    for(let i=c+1;i<n;i++){
      const f=A[i][c]/A[c][c]
      if(!f)continue
      for(let j=c;j<n;j++)A[i][j]-=f*A[c][j]
      b[i]-=f*b[c]
    }
  }
  for(let c=n-1;c>=0;c--){
    for(let j=c+1;j<n;j++)b[c]-=A[c][j]*b[j]
    b[c]/=A[c][c]
  }
  return b
}

// Start from `x` (a settled shape), find the exact rest shape near it.
export function equilibrium(cages,x,q,t){
  const w=world(cages),{free}=w,n=free.length
  w.x.set(x);w.place(q,t)
  // The limits touched at `x`; their number and sign are checked at the end.
  const touched=[]
  const limits=[
    ...cages.map((_,c)=>()=>{
      let v=0,rest=0
      for(const e of w.elements)if(e.cage===c){
        const p=e.ids.map(i=>[...w.x.subarray(3*i,3*i+3)]),r=e.ids.map(i=>cages[c].rest[i%27].toArray())
        const det=m=>{const [a,b,d]=[1,2,3].map(k=>m[k].map((s,j)=>s-m[0][j]))
          return (a[0]*(b[1]*d[2]-b[2]*d[1])-a[1]*(b[0]*d[2]-b[2]*d[0])+a[2]*(b[0]*d[1]-b[1]*d[0]))/6}
        v+=det(p)*Math.sign(det(r));rest+=Math.abs(det(r))
      }
      return (v/rest-1)*.1
    }),
    ...w.walls.map(({i,kind})=>()=>{
      const p=w.planes[Math.floor(i/27)][kind]
      return p[0]*w.x[3*i]+p[1]*w.x[3*i+1]+p[2]*w.x[3*i+2]-p[3]
    }),
    ...w.pairs.map(({a,b,r})=>()=>Math.hypot(w.x[3*a]-w.x[3*b],w.x[3*a+1]-w.x[3*b+1],w.x[3*a+2]-w.x[3*b+2])-r)
  ]
  limits.forEach((f,k)=>{if(k<cages.length||f()<1e-6)touched.push(f)})
  const at=k=>3*free[Math.floor(k/3)]+k%3,m=touched.length,lambda=new Float64Array(m),h=1e-6
  const scale=1000                                    // newtons per unit residual
  function gradients(){
    return touched.map(f=>Array.from({length:3*n},(_,k)=>{
      const o=at(k),s=w.x[o]
      w.x[o]=s+h;const a=f();w.x[o]=s-h;const b=f();w.x[o]=s
      return (a-b)/(2*h)
    }))
  }
  const residual=G=>{
    w.forces()
    return [...Array.from({length:3*n},(_,k)=>w.force[at(k)]+G.reduce((s,g,j)=>s+g[k]*lambda[j],0)),...touched.map(f=>-f()*scale)]
  }
  let size=Infinity,iterations=0
  // Least squares for the first multipliers.
  {
    const G=gradients();w.forces()
    const f=Array.from({length:3*n},(_,k)=>w.force[at(k)])
    const A=G.map(g=>G.map(r=>g.reduce((s,v,k)=>s+v*r[k],0))).map((r,i)=>r.map((v,j)=>v+(i===j?1e-12:0)))
    lambda.set(solve_dense(A,G.map(g=>-g.reduce((s,v,k)=>s+v*f[k],0))))
  }
  for(;iterations<20;iterations++){
    const G=gradients(),r=residual(G)
    size=r.reduce((s,v)=>Math.max(s,Math.abs(v)),0)
    if(size<1e-8)break
    const A=Array.from({length:3*n+m},()=>new Float64Array(3*n+m))
    for(let k=0;k<3*n;k++){
      const o=at(k),s=w.x[o]
      w.x[o]=s+h;const a=residual(gradients());w.x[o]=s-h;const b=residual(gradients());w.x[o]=s
      for(let i=0;i<3*n;i++)A[i][k]=-(a[i]-b[i])/(2*h)
    }
    for(let j=0;j<m;j++)for(let k=0;k<3*n;k++){A[k][3*n+j]=-G[j][k];A[3*n+j][k]=G[j][k]*scale}
    const d=solve_dense(A,r)
    for(let k=0;k<3*n;k++)w.x[at(k)]+=d[k]
    for(let j=0;j<m;j++)lambda[j]+=d[3*n+j]
  }
  return {x:w.x,residual:size,iterations,touched:m,violated:limits.slice(cages.length).some(f=>f()<-1e-7)||lambda.slice(cages.length).some(l=>l<-1e-7)}
}
