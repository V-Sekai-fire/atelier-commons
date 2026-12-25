// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Pose the open Momentum Human Rig until its silhouette covers the figure in every
// picture at once. Joint turns are steps on SO(3) (exponential map); no Euler angle is formed.
import {fitPose,skeleton} from './pose-fit.mjs'
import {body as bodyMarks,jointPoints} from './fuse-views.mjs'

const mul=(a,b)=>{const o=new Array(9);for(let r=0;r<3;r++)for(let c=0;c<3;c++)o[3*r+c]=a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c];return o}
const turn=(m,v)=>[m[0]*v[0]+m[1]*v[1]+m[2]*v[2],m[3]*v[0]+m[4]*v[1]+m[5]*v[2],m[6]*v[0]+m[7]*v[1]+m[8]*v[2]]
const transpose=a=>[a[0],a[3],a[6],a[1],a[4],a[7],a[2],a[5],a[8]]
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]],unit=a=>{const l=Math.hypot(...a)||1;return a.map(v=>v/l)}
const cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]]
const identity=[1,0,0,0,1,0,0,0,1]
export function exp(w){
  const t=Math.hypot(...w)
  if(t<1e-9)return [1,-w[2],w[1],w[2],1,-w[0],-w[1],w[0],1]
  const [x,y,z]=w.map(v=>v/t),c=Math.cos(t),s=Math.sin(t),d=1-c
  return [c+x*x*d,x*y*d-z*s,x*z*d+y*s,y*x*d+z*s,c+y*y*d,y*z*d-x*s,z*x*d-y*s,z*y*d+x*s,c+z*z*d]
}
export function log(R){
  const c=Math.max(-1,Math.min(1,(R[0]+R[4]+R[8]-1)/2)),t=Math.acos(c),w=[R[7]-R[5],R[2]-R[6],R[3]-R[1]]
  if(t<1e-6)return w.map(v=>v/2)
  if(Math.PI-t>1e-3)return w.map(v=>v*t/(2*Math.sin(t)))
  const d=[R[0],R[4],R[8]].map(v=>Math.sqrt(Math.max(0,(v+1)/2))),k=d.indexOf(Math.max(...d)),a=[0,1,2].map(i=>i===k?d[k]:(R[3*k+i]+R[3*i+k])/(4*d[k]))
  return a.map(v=>v*t)
}

// The rig's joints that move, by the names the Atelier fitter uses.
const named={pelvis:'root',spine_01:'c_spine0',spine_02:'c_spine1',spine_03:'c_spine2',spine_05:'c_spine3',neck_01:'c_neck',head:'c_head',
  ...Object.fromEntries(['l','r'].flatMap(s=>[['clavicle','clavicle'],['upperarm','uparm'],['lowerarm','lowarm'],['hand','wrist'],['middle_01','middle1'],['index_01','index1'],
    ['pinky_01','pinky1'],['thigh','upleg'],['calf','lowleg'],['foot','foot'],['ball','ball']].map(([a,b])=>[a+'_'+s,s+'_'+b])))}
const chain=['pelvis','spine_01','spine_02','spine_03','spine_05','neck_01','head',...['_l','_r'].flatMap(s=>['clavicle','upperarm','lowerarm','hand','thigh','calf','foot'].map(n=>n+s))]
const parentName={spine_01:'pelvis',spine_02:'spine_01',spine_03:'spine_02',spine_05:'spine_03',neck_01:'spine_05',head:'neck_01',...Object.fromEntries(['_l','_r'].flatMap(s=>
  [['clavicle','spine_05'],['upperarm','clavicle'+s],['lowerarm','upperarm'+s],['hand','lowerarm'+s],['thigh','pelvis'],['calf','thigh'+s],['foot','calf'+s]].map(([a,b])=>[a+s,b])))}

export function mhrModel(data,spacing=.036){
  const m=data.evaluate({},'a',{}),at=i=>[m.joints[3*i],m.joints[3*i+1],m.joints[3*i+2]]
  const index=Object.fromEntries(data.jointNames.map((n,i)=>[n,i]))
  const rest=Object.fromEntries(Object.entries(named).map(([a,b])=>[a,at(index[b])]))
  // Every other joint rides on the nearest moving one above it.
  const own=new Map(chain.map((n,k)=>[index[named[n]],k])),bone=data.jointNames.map((_,i)=>{let j=i;while(j>=0&&!own.has(j)){const p=data.parents[j];if(p===j||p<0)return 0;j=p}return own.get(j)??0})
  const cells=new Map(),points=[]
  for(let i=0;i<m.positions.length/3;i++){
    const p=[m.positions[3*i],m.positions[3*i+1],m.positions[3*i+2]],key=p.map(v=>Math.round(v/spacing)).join()
    if(cells.has(key))continue
    cells.set(key,1)
    const weights=new Map()
    for(let q=0;q<4;q++){const w=data.skinWeights[4*i+q];if(w>.02){const b=bone[data.skinIndices[4*i+q]];weights.set(b,(weights.get(b)??0)+w)}}
    const total=[...weights.values()].reduce((a,b)=>a+b,0)
    points.push({p,w:[...weights].map(([b,w])=>[b,w/total])})
  }
  const parent=chain.map(n=>parentName[n]?chain.indexOf(parentName[n]):-1)
  // A skeleton in the shape fitPose expects. Its hinge is the third column of a joint's frame.
  const names=[...chain,...['_l','_r'].flatMap(s=>['ball','middle_01','index_01','pinky_01'].map(n=>n+s))]
  const hinge={}
  for(const s of ['_l','_r']){
    hinge['lowerarm'+s]=unit(cross(unit(sub(rest['lowerarm'+s],rest['upperarm'+s])),[0,0,1]))
    hinge['calf'+s]=unit(cross(unit(sub(rest['calf'+s],rest['thigh'+s])),[0,0,-1]))
  }
  const quat=n=>{
    if(!hinge[n])return [0,0,0,1]
    const z=hinge[n].map(v=>-v),x=unit(cross(Math.abs(z[1])<.9?[0,1,0]:[1,0,0],z)),y=cross(z,x),R=[x[0],y[0],z[0],x[1],y[1],z[1],x[2],y[2],z[2]]
    const w=log(R),t=Math.hypot(...w)||1e-9;return [...w.map(v=>v/t*Math.sin(t/2)),Math.cos(t/2)]
  }
  const parents=names.map(n=>{const s=n.slice(-2);const p=parentName[n]??(n.startsWith('ball')?'foot'+s:/_01_[lr]$/.test(n)?'hand'+s:null);return p?names.indexOf(p):-1})
  const bones=skeleton({jointNames:names,parents,joints:names.flatMap(n=>rest[n]),rotations:names.flatMap(quat)})
  return {rest,points,parent,hinge,bones,count:chain.length,extra:names.slice(chain.length).map(n=>({name:n,on:chain.indexOf(names[parents[names.indexOf(n)]])}))}
}

// Lengths that may differ from the rig's: joints whose offset, and flesh whose length, follow.
const stretch=[['spine_02','spine_03','spine_05','neck_01'],['upperarm_l','upperarm_r'],['lowerarm_l','lowerarm_r'],['hand_l','hand_r'],['calf_l','calf_r'],['foot_l','foot_r'],['thigh_l','thigh_r']]
const groupOf=Object.fromEntries(stretch.flatMap((list,g)=>list.map(n=>[n,g])))

function pose(model,state){
  const {rest,parent}=model,W=[],P=[],S=[]
  chain.forEach((n,k)=>{
    const p=parent[k],g=groupOf[n]
    if(p<0){W[k]=state.turns[k];P[k]=state.root}
    else{
      const o=sub(rest[n],rest[chain[p]]),s=g===undefined?1:Math.exp(state.lengths[g]),d=turn(W[p],o)
      W[k]=mul(W[p],state.turns[k]);P[k]=[P[p][0]+s*d[0],P[p][1]+s*d[1],P[p][2]+s*d[2]]
    }
  })
  // Flesh stretches along the bone below it.
  chain.forEach((n,k)=>{
    const child={spine_01:'spine_02',spine_02:'spine_03',spine_03:'spine_05',spine_05:'neck_01'}[n]??(/^(upperarm|lowerarm|thigh|calf)/.test(n)?n.replace('lowerarm','hand').replace('upperarm','lowerarm').replace('calf','foot').replace('thigh','calf'):null)
    if(child){const d=unit(sub(rest[child],rest[n]));S[k]={d,s:Math.exp(state.lengths[groupOf[child]]??0)-1}}
  })
  return {W,P,S}
}
function skin(model,{W,P,S},girth,out){
  model.points.forEach(({p,w},i)=>{
    let x=0,y=0,z=0
    for(const [b,a] of w){
      const j=model.rest[chain[b]];let v0=p[0]-j[0],v1=p[1]-j[1],v2=p[2]-j[2]
      const s=S[b]
      if(s){const t=v0*s.d[0]+v1*s.d[1]+v2*s.d[2];v0=girth*(v0-t*s.d[0])+t*(1+s.s)*s.d[0];v1=girth*(v1-t*s.d[1])+t*(1+s.s)*s.d[1];v2=girth*(v2-t*s.d[2])+t*(1+s.s)*s.d[2]}
      const m=W[b],q=P[b]
      x+=a*(m[0]*v0+m[1]*v1+m[2]*v2+q[0]);y+=a*(m[3]*v0+m[4]*v1+m[5]*v2+q[1]);z+=a*(m[6]*v0+m[7]*v1+m[8]*v2+q[2])
    }
    out[3*i]=x;out[3*i+1]=y;out[3*i+2]=z
  })
  return out
}
const jointAt=(model,{W,P},name)=>{
  const k=chain.indexOf(name)
  if(k>=0)return P[k]
  const e=model.extra.find(v=>v.name===name),d=turn(W[e.on],sub(model.rest[name],model.rest[chain[e.on]]))
  return P[e.on].map((v,i)=>v+d[i])
}

export function outline({w,h,runs}){
  const cells=new Uint8Array(w*h)
  let k=0,v=0
  for(const n of runs){if(v)cells.fill(1,k,k+n);k+=n;v^=1}
  // Distance to the figure, in cells, for every cell outside it.
  const far=new Float32Array(w*h).fill(1e4)
  for(let i=0;i<w*h;i++)if(cells[i])far[i]=0
  for(let y=0;y<h;y++)for(let x=0;x<w;x++){const i=y*w+x;if(x)far[i]=Math.min(far[i],far[i-1]+1);if(y){far[i]=Math.min(far[i],far[i-w]+1);if(x)far[i]=Math.min(far[i],far[i-w-1]+1.414);if(x<w-1)far[i]=Math.min(far[i],far[i-w+1]+1.414)}}
  for(let y=h-1;y>=0;y--)for(let x=w-1;x>=0;x--){const i=y*w+x;if(x<w-1)far[i]=Math.min(far[i],far[i+1]+1);if(y<h-1){far[i]=Math.min(far[i],far[i+w]+1);if(x<w-1)far[i]=Math.min(far[i],far[i+w+1]+1.414);if(x)far[i]=Math.min(far[i],far[i+w-1]+1.414)}}
  const edge=[]
  // The cut at the picture's own border is not part of the figure's outline.
  for(let y=2;y<h-2;y++)for(let x=2;x<w-2;x++){const i=y*w+x;if(cells[i]&&!(cells[i-1]&&cells[i+1]&&cells[i-w]&&cells[i+w]))edge.push([x/h,-y/h])}
  const step=Math.max(1,edge.length/130),rim=[]
  for(let i=0;i<edge.length;i+=step)rim.push(edge[Math.floor(i)])
  return {rim,distance(x,y){
    const u=x*h,v=-y*h
    if(u<0||v<0||u>=w-1||v>=h-1)return 0
    const a=Math.floor(u),b=Math.floor(v),f=u-a,g=v-b,i=b*w+a
    return ((1-g)*((1-f)*far[i]+f*far[i+1])+g*((1-f)*far[i+w]+f*far[i+w+1]))/h
  }}
}

// fused: the agreed points and cameras. pictures: outline() per fused view.
export function fitSilhouette(star,model,fused,joints,pictures,{upper=false,iterations=28,initial={}}={}){
  const start=fitPose(star,model.bones,joints,{upper,...initial}),names=chain
  // Bring the agreed points to metres on this rig.
  const len=(p,a,b)=>Math.hypot(...sub(p(a),p(b))),pairs=upper?[['upperarm_l','lowerarm_l'],['upperarm_r','lowerarm_r'],['lowerarm_l','hand_l'],['lowerarm_r','hand_r'],['upperarm_l','upperarm_r']]:
    [['thigh_l','calf_l'],['thigh_r','calf_r'],['calf_l','foot_l'],['calf_r','foot_r'],['upperarm_l','lowerarm_l'],['upperarm_r','lowerarm_r'],['upperarm_l','upperarm_r']]
  const ratios=pairs.map(([a,b])=>len(n=>model.rest[n],a,b)/len(n=>joints[n],a,b)).sort((a,b)=>a-b),metres=ratios[ratios.length>>1]
  const J=n=>joints[n].map(v=>v*metres),center=upper?J('upperarm_l').map((v,k)=>(v+J('upperarm_r')[k])/2):J('thigh_l').map((v,k)=>(v+J('thigh_r')[k])/2)
  const state={turns:names.map((n,k)=>{const p=model.parent[k],w=start.world[n];return p<0?w:mul(transpose(start.world[names[p]]),w)}),root:[0,0,0],lengths:stretch.map(()=>0),girth:0,near:0,
    cameras:fused.cameras.map((c,k)=>{const v=fused.chosen[k],view=fused.sized[k];return {R:c.R,s:Math.log(view.size*c.s/metres),t:[view.centre[0]+view.size*c.t[0],view.centre[1]+view.size*c.t[1]],middle:[v.ratio/2,-.5]}})}
  {const g=pose(model,state),mine=upper?jointAt(model,g,'upperarm_l').map((v,k)=>(v+jointAt(model,g,'upperarm_r')[k])/2):jointAt(model,g,'thigh_l').map((v,k)=>(v+jointAt(model,g,'thigh_r')[k])/2);state.root=center.map((v,k)=>v-mine[k])}
  const base=structuredClone(state)

  // Free parameters. Each turn is a three-vector step from the current turn.
  const free=[]
  for(let i=0;i<3;i++)free.push({get:()=>0,set:(s,v)=>{s.root=s.root.slice();s.root[i]+=v}})
  names.forEach((n,k)=>{
    if(upper&&/thigh|calf|foot|pelvis/.test(n))return
    if(n==='spine_01')return
    for(let i=0;i<3;i++)free.push({joint:k,axis:i})
  })
  stretch.forEach((_,g)=>{if(!(upper&&g>3))free.push({set:(s,v)=>{s.lengths=s.lengths.slice();s.lengths[g]+=v}})})
  free.push({set:(s,v)=>{s.girth+=v}})
  const bodyCount=free.length
  state.cameras.forEach((_,k)=>{for(let i=0;i<6;i++)free.push({camera:k,axis:i})})
  const apply=(s,d)=>{
    const o={...s,turns:s.turns.slice(),cameras:s.cameras.slice()},w={}
    d.forEach((v,i)=>{
      if(!v)return
      const f=free[i]
      if(f.set)f.set(o,v)
      else if(f.joint!==undefined)(w[f.joint]??=[0,0,0])[f.axis]=v
      else{const c=o.cameras[f.camera]={...o.cameras[f.camera],t:o.cameras[f.camera].t.slice()};if(f.axis<3){const e=[0,0,0];e[f.axis]=v;c.R=mul(exp(e),c.R)}else if(f.axis===3)c.s+=v;else c.t[f.axis-4]+=v}
    })
    for(const [k,v] of Object.entries(w))o.turns[k]=mul(o.turns[k],exp(v))
    return o
  }
  const count=model.points.length,D=3.2
  const project=(c,x,y,z)=>{
    const m=c.R,e=Math.exp(c.s),depth=m[6]*x+m[7]*y+m[8]*z,k=1/Math.max(.35,1-depth/D)
    // The far-camera position first, then the pull of perspective about the picture's middle.
    const u=e*(m[0]*x+m[1]*y+m[2]*z)+c.t[0],v=e*(m[3]*x+m[4]*y+m[5]*z)+c.t[1]
    return [c.middle[0]+(u-c.middle[0])*k,c.middle[1]+(v-c.middle[1])*k]
  }
  const marks=(upper?bodyMarks.slice(0,6):bodyMarks).map(i=>[Object.keys(jointPoints).find(n=>jointPoints[n]===i),i])
  const huber=(e,k)=>{const a=Math.hypot(...e),w=a<=k?1:Math.sqrt(k/a);return e.map(v=>v*w)}
  const scale=fused.sized.map(v=>v.size*3)      // About the figure's height, in picture heights.
  let nearest=pictures.map(()=>null),sharp=.5
  function viewResidual(s,k,V,joint,out){
    const c=s.cameras[k],pic=pictures[k],v=fused.chosen[k],h=scale[k]
    for(const [n,i] of marks){
      const p=joint[n],[x,y]=project(c,...p),w=Math.sqrt(v.weight[i])/ .035/h*.55
      out.push(...huber([(x-v.uv[i][0])*w,(y-v.uv[i][1])*w],1.2))
    }
    // The depth map's order of the joints, at the scale and shift that suit it best here.
    if(v.near){
      const rows=marks.filter(([,i])=>v.weight[i]>.35&&v.near[i]!==null).map(([n,i])=>{const p=joint[n],m=c.R;return [v.near[i],m[6]*p[0]+m[7]*p[1]+m[8]*p[2]]})
      const mean=j=>rows.reduce((s,r)=>s+r[j],0)/Math.max(1,rows.length),[p,q]=[mean(0),mean(1)]
      let top=0,low=1e-6;for(const r of rows){top+=(r[0]-p)*(r[1]-q);low+=(r[0]-p)**2}
      const gain=Math.max(0,rows.length>4?top/low:0)
      for(const [n,i] of marks)out.push(v.weight[i]>.35&&v.near[i]!==null&&rows.length>4?huber([(joint[n][0]*c.R[6]+joint[n][1]*c.R[7]+joint[n][2]*c.R[8]-q-gain*(v.near[i]-p))*1.5],.6)[0]:0)
    }
    if(!pic)return out
    const a=sharp*9/Math.sqrt(count)/(.012*h)
    for(let i=0;i<count;i++){const [x,y]=project(c,V[3*i],V[3*i+1],V[3*i+2]),d=pic.distance(x,y);out.push(d?a*Math.min(d,.12*h):0)}
    const b=sharp*7/Math.sqrt(pic.rim.length)/(.012*h)
    pic.rim.forEach((r,i)=>{const j=nearest[k][i];const [x,y]=project(c,V[3*j],V[3*j+1],V[3*j+2]);out.push(...huber([(x-r[0])*b,(y-r[1])*b],b*.05*h))})
    return out
  }
  const free3={hand:.5,clavicle:1.6,foot:.9,neck:.55,head:.55,spine:.55,upperarm:.12,thigh:.12,lowerarm:.1,calf:.1,pelvis:0}
  function prior(s){
    const out=[]
    names.forEach((n,k)=>{
      const kind=n.split('_')[0],w=log(k?s.turns[k]:identity)
      const hinge=model.hinge[n]
      if(hinge){
        const bend=w[0]*hinge[0]+w[1]*hinge[1]+w[2]*hinge[2]
        // Folding is free one way, up to the flesh. Anything else is held hard.
        out.push(...w.map((v,i)=>1.6*(v-bend*hinge[i])),4*Math.max(0,-bend-.05),3*Math.max(0,bend-2.6),.05*bend)
      }else out.push(...w.map(v=>v*free3[kind]*1.1))
    })
    // Stay near the agreed pose where the pictures do not speak.
    names.forEach((n,k)=>out.push(...log(mul(transpose(base.turns[k]),s.turns[k])).map(v=>v*.35)))
    out.push(...s.lengths.map(v=>v*7),s.girth*8)
    s.cameras.forEach((c,k)=>out.push((c.s-base.cameras[k].s)*2))
    return out
  }
  const buffer=new Float32Array(3*count)
  function shape(s,out=buffer){const g=pose(model,s);skin(model,g,Math.exp(s.girth),out);return {V:out,joint:Object.fromEntries(marks.map(([n])=>[n,jointAt(model,g,n)]))}}
  const near=s=>{const {V}=shape(s);nearest=pictures.map((pic,k)=>{
    if(!pic)return null
    const xy=new Float32Array(2*count);for(let i=0;i<count;i++){const [x,y]=project(s.cameras[k],V[3*i],V[3*i+1],V[3*i+2]);xy[2*i]=x;xy[2*i+1]=y}
    return pic.rim.map(r=>{let b=0,d=1e9;for(let i=0;i<count;i++){const e=(xy[2*i]-r[0])**2+(xy[2*i+1]-r[1])**2;if(e<d){d=e;b=i}}return b})})}
  const all=s=>{const {V,joint}=shape(s);return {views:s.cameras.map((_,k)=>viewResidual(s,k,V,joint,[])),prior:prior(s)}}
  const energy=r=>r.views.reduce((t,v)=>t+v.reduce((a,b)=>a+b*b,0),0)+r.prior.reduce((a,b)=>a+b*b,0)
  let current=state,damp=.02
  const N=free.length
  for(let n=0;n<iterations;n++){
    sharp=Math.min(1,.35+.05*n)
    near(current)
    const r=all(current),e0=energy(r),H=Array.from({length:N},()=>new Float64Array(N)),g=new Float64Array(N),eps=1e-3
    const J=free.map((f,i)=>{
      const d=new Array(N).fill(0);d[i]=eps
      const s=apply(current,d)
      if(f.camera!==undefined){const {V,joint}=shape(current);const q=viewResidual(s,f.camera,V,joint,[]);const p=prior(s);return {view:f.camera,v:q.map((x,j)=>(x-r.views[f.camera][j])/eps),p:p.map((x,j)=>(x-r.prior[j])/eps)}}
      const q=all(s);return {v:q.views.map((v,k)=>v.map((x,j)=>(x-r.views[k][j])/eps)),p:q.prior.map((x,j)=>(x-r.prior[j])/eps)}
    })
    const part=(a,k)=>a.view===undefined?a.v[k]:a.view===k?a.v:null
    for(let i=0;i<N;i++){
      for(let k=0;k<pictures.length;k++){const a=part(J[i],k);if(a)for(let q=0;q<a.length;q++)g[i]+=a[q]*r.views[k][q]}
      for(let q=0;q<r.prior.length;q++)g[i]+=J[i].p[q]*r.prior[q]
      for(let j=i;j<N;j++){
        let h=0
        for(let k=0;k<pictures.length;k++){const a=part(J[i],k),b=part(J[j],k);if(a&&b)for(let q=0;q<a.length;q++)h+=a[q]*b[q]}
        const a=J[i].p,b=J[j].p;for(let q=0;q<a.length;q++)h+=a[q]*b[q]
        H[i][j]=H[j][i]=h
      }
    }
    let ok=false
    for(let t=0;t<6&&!ok;t++){
      const step=cholesky(H,g,damp)
      const top=Math.max(...step.map(Math.abs)),clip=Math.min(1,.45/top),s=apply(current,Array.from(step,v=>-v*clip)),e=energy(all(s))
      if(e<e0){ok=e0-e>1e-4*e0;current=s;damp=Math.max(1e-4,damp*.4);if(!ok)n=Math.max(n,iterations-3)}
      else damp*=6
      if(e<e0)break
    }
    if(!ok&&n>12)break
  }
  // How far the outlines miss each other, in percent of the figure's height.
  near(current)
  const {V}=shape(current),gaps=pictures.map((pic,k)=>{
    if(!pic)return null
    const c=current.cameras[k],over=[],short=[]
    for(let i=0;i<count;i++)over.push(100*pic.distance(...project(c,V[3*i],V[3*i+1],V[3*i+2]))/scale[k])
    pic.rim.forEach((r,i)=>{const j=nearest[k][i],[x,y]=project(c,V[3*j],V[3*j+1],V[3*j+2]);short.push(100*Math.hypot(x-r[0],y-r[1])/scale[k])})
    const q=(a,p)=>a.sort((x,y)=>x-y)[Math.floor(p*(a.length-1))]
    return {over:q(over,.97),short:q(short,.95),mean:short.reduce((a,b)=>a+b,0)/short.length}
  })
  const g=pose(model,current),points=Object.fromEntries(Object.keys(named).map(n=>[n,jointAt(model,g,n)]))
  return {points,world:Object.fromEntries(names.map((n,k)=>[n,g.W[k]])),lengths:current.lengths.map(v=>Math.exp(v)),girth:Math.exp(current.girth),cameras:current.cameras,gaps,state:current}
}
function cholesky(H,g,damp){
  const n=g.length,L=Array.from({length:n},()=>new Float64Array(n))
  for(let i=0;i<n;i++)for(let j=0;j<=i;j++){
    let s=H[i][j]+(i===j?damp*(H[i][i]+.5):0)
    for(let k=0;k<j;k++)s-=L[i][k]*L[j][k]
    L[i][j]=i===j?Math.sqrt(Math.max(s,1e-12)):s/L[j][j]
  }
  const y=new Float64Array(n)
  for(let i=0;i<n;i++){let s=g[i];for(let k=0;k<i;k++)s-=L[i][k]*y[k];y[i]=s/L[i][i]}
  for(let i=n-1;i>=0;i--){let s=y[i];for(let k=i+1;k<n;k++)s-=L[k][i]*y[k];y[i]=s/L[i][i]}
  return y
}
