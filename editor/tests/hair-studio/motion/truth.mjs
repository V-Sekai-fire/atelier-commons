// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A reference for one strand, written apart from the solver it judges: every
// vertex and every length multiplier in one Newton system, banded LU with
// pivoting, second order in time, and steps far smaller than the editor's.
// The strand keeps its lengths exactly. It bends about its styled shape,
// is pulled to that shape by springs, and moves through still air.
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const minus=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]]
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const length=a=>Math.sqrt(dot(a,a))
const unit=a=>{const l=length(a);return a.map(v=>v/l)}

function solve_banded(rows,right,band){
  const n=right.length
  for(let c=0;c<n;c++){
    let best=c
    for(let r=c+1;r<=Math.min(n-1,c+band);r++)if(Math.abs(rows[r][c])>Math.abs(rows[best][c]))best=r
    if(best!==c){[rows[c],rows[best]]=[rows[best],rows[c]];[right[c],right[best]]=[right[best],right[c]]}
    const end=Math.min(n-1,c+2*band)
    for(let r=c+1;r<=Math.min(n-1,c+band);r++){
      const f=rows[r][c]/rows[c][c]
      if(!f)continue
      for(let k=c;k<=end;k++)rows[r][k]-=f*rows[c][k]
      right[r]-=f*right[c]
    }
  }
  for(let r=n-1;r>=0;r--){
    for(let k=r+1;k<=Math.min(n-1,r+2*band);k++)right[r]-=rows[r][k]*right[k]
    right[r]/=rows[r][r]
  }
  return right
}

// shape      flat xyz, in metres. The first `held` vertices stay there.
// pull       spring to the shape, per unit mass (1/s2), one per vertex.
// bending    bending stiffness per unit mass (m3/s2) at each middle vertex.
// load       (time, vertex, place) => acceleration.
// ball       {center, radius, stiffness}: a round head that pushes a vertex out
//            by its depth times the stiffness (1/s2).
export function reference({shape,held=2,pull,bending,drag,load,ball,dt}){
  const count=shape.length/3,at=(p,i)=>[p[3*i],p[3*i+1],p[3*i+2]],free=count-held,n=4*free
  const rest=Array.from({length:count},(_,i)=>i?length(minus(at(shape,i),at(shape,i-1))):0)
  const bends=[]
  for(let j=1;j<count-1;j++)bends.push({j,stiffness:bending*2/(rest[j]+rest[j+1]),
    arms:[1/rest[j],-1/rest[j]-1/rest[j+1],1/rest[j+1]],tangent:unit(minus(at(shape,j+1),at(shape,j-1)))})
  const change=(p,{j,arms})=>[0,1,2].map(k=>arms[0]*p[3*j-3+k]+arms[1]*p[3*j+k]+arms[2]*p[3*j+3+k])
  for(const b of bends)b.styled=change(shape,b)
  let p=Float64Array.from(shape),older=p.slice(),v=new Float64Array(p.length),older_v=v.slice(),steps=0
  const lambda=new Float64Array(count)
  let residual=0
  // The styled bend at the present chord, and the force on the chord's ends
  // because that bend turns with it: the energy is one of position alone.
  function turn(b,p){
    const chord=minus(at(p,b.j+1),at(p,b.j-1)),l=length(chord),u=chord.map(x=>x/l),t=b.tangent,x=b.styled
    const axis=cross(t,u),c=dot(t,u),s=dot(axis,x)/(1+c),side=cross(axis,x)
    const goal=[0,1,2].map(k=>c*x[k]+side[k]+axis[k]*s)
    const force=change(p,b).map((e,k)=>b.stiffness*(e-goal[k]))
    const f1=cross(cross(x,force),t),f2=cross(force,t),f3=cross(x,t),share=dot(force,axis)/(1+c)
    const q=[0,1,2].map(k=>t[k]*dot(force,x)+f1[k]+s*f2[k]+share*(f3[k]-s*t[k])),along=dot(u,q)
    return {force,swing:q.map((v,k)=>(v-u[k]*along)/l)}
  }
  function step(time){
    const past=steps?1/3:0,h=dt*(1-past),next=p.slice(),base=p.map((x,i)=>x+past*(x-older[i]))
    const speed=v.map((x,i)=>x+past*(x-older_v[i]))
    for(let pass=0;pass<300;pass++){
      const a=Array.from({length:count},(_,i)=>load(time+dt,i,at(next,i)))
      const rows=Array.from({length:n},()=>new Float64Array(n)),right=new Float64Array(n)
      const add=(i,k,j,l,value)=>{if(i>=held&&j>=held)rows[4*(i-held)+k][4*(j-held)+l]+=value}
      const push=(i,k,value)=>{if(i>=held)right[4*(i-held)+k]-=value}
      for(let i=held;i<count;i++)for(let k=0;k<3;k++){
        const o=3*i+k,now=(next[o]-base[o])/h
        push(i,k,(now-speed[o])/h+drag*now-a[i][k]+pull[i]*(next[o]-shape[o]))
        add(i,k,i,k,1/(h*h)+drag/h+pull[i])
      }
      if(ball)for(let i=held;i<count;i++){
        const d=minus(at(next,i),ball.center),l=length(d),depth=l-ball.radius
        if(depth<0)for(let k=0;k<3;k++){
          push(i,k,ball.stiffness*depth*d[k]/l)
          for(let m=0;m<3;m++)add(i,k,i,m,ball.stiffness*d[k]*d[m]/(l*l))
        }
      }
      for(const b of bends){
        const {force,swing}=turn(b,next)
        for(let s=0;s<3;s++)for(let k=0;k<3;k++){
          push(b.j-1+s,k,b.arms[s]*force[k]+(1-s)*swing[k])
          for(let q=0;q<3;q++)add(b.j-1+s,k,b.j-1+q,k,b.stiffness*b.arms[s]*b.arms[q])
        }
      }
      for(let i=held;i<count;i++){
        const d=minus(at(next,i),at(next,i-1)),l=length(d),q=d.map(x=>x/l)
        right[4*(i-held)+3]-=l-rest[i]
        for(let k=0;k<3;k++){
          push(i,k,lambda[i]*q[k]);push(i-1,k,-lambda[i]*q[k])
          add(i,k,i,3,q[k]);add(i,3,i,k,q[k])
          if(i>held){add(i-1,k,i,3,-q[k]);rows[4*(i-held)+3][4*(i-1-held)+k]-=q[k]}
          for(let m=0;m<3;m++){
            const g=lambda[i]/l*((k===m?1:0)-q[k]*q[m])
            add(i,k,i,m,g);add(i-1,k,i-1,m,g);add(i,k,i-1,m,-g);add(i-1,k,i,m,-g)
          }
        }
      }
      const delta=solve_banded(rows,right,11)
      residual=0
      for(let i=held;i<count;i++){
        for(let k=0;k<3;k++){const x=delta[4*(i-held)+k];next[3*i+k]+=x;residual=Math.max(residual,Math.abs(x))}
        lambda[i]+=delta[4*(i-held)+3]
      }
      if(residual<1e-12)break
    }
    if(residual>=1e-10)throw Error('The reference did not converge: '+residual)
    older=p;older_v=v
    v=next.map((x,i)=>(x-base[i])/h)
    p=next;steps++
    return p
  }
  return {step,get position(){return p},get velocity(){return v},get residual(){return residual}}
}
