// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// One pose seen in several pictures whose cameras are not known. Find the figure's
// points in 3D and each camera's rotation together, by object-space iteration:
// with the points fixed, each camera is a rotation matched on SO(3); with the
// cameras fixed, each point is a linear least squares problem.
// Axes: x right in the front picture, y up, z towards the front camera.

// MediaPipe's 33 points, and the same point on the other side of the body.
export const other=[0,4,5,6,1,2,3,8,7,10,9,12,11,14,13,16,15,18,17,20,19,22,21,24,23,26,25,28,27,30,29,32,31]
export const body=[11,12,13,14,15,16,23,24,25,26,27,28],core=[11,12,23,24]
const count=33
const dot=(a,b)=>a[0]*b[0]+a[1]*b[1]+a[2]*b[2]
const row=(R,k)=>[R[3*k],R[3*k+1],R[3*k+2]]

// A reading becomes camera-space points: picture x and y in picture heights, y up, and depth
// estimated by the model in the same scale. `far` marks points the model did not see.
export function reading({image,world},{swap=false,upper=false}={}){
  const pick=i=>swap?other[i]:i
  const uv=[],depth=[],weight=[]
  // The model's 3D guess is in metres. Bring its depth to the picture's scale.
  let across=0,metres=0
  for(const a of body)for(const b of body)if(a<b){
    across+=Math.hypot(image[a][0]-image[b][0],image[a][1]-image[b][1])
    metres+=Math.hypot(world[a][0]-world[b][0],world[a][1]-world[b][1])
  }
  const scale=across/metres
  for(let i=0;i<count;i++){
    const [x,y,seen]=image[pick(i)]
    const outside=x<0||y<0||y>1||upper&&i>24
    uv.push([x,-y]);depth.push(-world[pick(i)][2]*scale*(swap?-1:1))
    weight.push(outside?.02:Math.max(.05,seen)**2)
  }
  return {uv,depth,weight,scale}
}

function solve3(A,b){
  const m=A.map((r,i)=>[...r,b[i]])
  for(let c=0;c<3;c++){
    let p=c
    for(let r=c+1;r<3;r++)if(Math.abs(m[r][c])>Math.abs(m[p][c]))p=r
    ;[m[c],m[p]]=[m[p],m[c]]
    for(let r=0;r<3;r++)if(r!==c){const f=m[r][c]/m[c][c];for(let k=c;k<4;k++)m[r][k]-=f*m[c][k]}
  }
  return m.map((r,i)=>r[3]/r[i])
}

// views: readings; the first one fixes the axes. Returns points, cameras and the error
// in units of the figure's trunk-and-limb size.
export function fuse(star,views,{rounds=25,trust=.12}={}){
  const mean=(list,weight)=>{const s=weight.reduce((a,b)=>a+b,0);return list[0].map((_,k)=>list.reduce((t,v,i)=>t+v[k]*weight[i],0)/s)}
  const size=v=>Math.sqrt(body.reduce((s,i)=>s+v.weight[i]*Math.hypot(v.uv[i][0]-v.centre[0],v.uv[i][1]-v.centre[1])**2,0)/body.reduce((s,i)=>s+v.weight[i],0))
  views=views.map(v=>{
    const c={...v,centre:mean(v.uv,v.weight)}
    c.size=size(c)
    c.points=v.uv.map(([x,y],i)=>[(x-c.centre[0])/c.size,(y-c.centre[1])/c.size,v.depth[i]/c.size])
    const z=mean(c.points,v.weight)[2]
    c.points.forEach(p=>{p[2]-=z})
    return c
  })
  let P=views[0].points.map(p=>p.slice())
  const cameras=views.map(()=>({R:[1,0,0,0,1,0,0,0,1],s:1,t:[0,0]}))
  const robust=views.map(v=>v.weight.slice())
  const project=(c,p)=>[c.s*dot(row(c.R,0),p)+c.t[0],c.s*dot(row(c.R,1),p)+c.t[1]]
  for(let n=0;n<rounds;n++){
    views.forEach((v,k)=>{
      const c=cameras[k]
      if(k){
        // Depth along the camera comes from the current points once a camera exists.
        const seen=v.points.map((p,i)=>n?[(p[0]-c.t[0])/c.s,(p[1]-c.t[1])/c.s,.85*dot(row(c.R,2),P[i])+.15*p[2]]:p)
        const a=mean(seen,robust[k]),b=mean(P,robust[k]),pairs=[]
        for(let i=0;i<count;i++){
          const to=seen[i].map((x,j)=>x-a[j]),from=P[i].map((x,j)=>x-b[j])
          pairs.push({to,from,weight:Math.sqrt(robust[k][i])})
        }
        c.R=star.match(pairs)
      }
      // Best scale and shift for this rotation.
      const flat=P.map(p=>[dot(row(c.R,0),p),dot(row(c.R,1),p)]),pic=v.points.map(p=>[p[0],p[1]])
      const a=mean(pic,robust[k]),b=mean(flat,robust[k])
      let top=0,low=1e-9
      for(let i=0;i<count;i++)for(const j of [0,1]){top+=robust[k][i]*(pic[i][j]-a[j])*(flat[i][j]-b[j]);low+=robust[k][i]*(flat[i][j]-b[j])**2}
      c.s=k?Math.min(1.6,Math.max(.6,top/low)):1
      c.t=k?[a[0]-c.s*b[0],a[1]-c.s*b[1]]:[0,0]
    })
    P=P.map((p,i)=>{
      const A=[[1e-6,0,0],[0,1e-6,0],[0,0,1e-6]],b=[0,0,0]
      const put=(axis,value,w)=>{for(let r=0;r<3;r++){b[r]+=w*axis[r]*value;for(let q=0;q<3;q++)A[r][q]+=w*axis[r]*axis[q]}}
      views.forEach((v,k)=>{
        const c=cameras[k],w=robust[k][i]*c.s*c.s
        for(const j of [0,1])put(row(c.R,j),(v.points[i][j]-c.t[j])/c.s,w)
        // The model's own depth only settles what the other pictures leave open.
        put(row(c.R,2),v.points[i][2]/c.s,trust*w)
      })
      return solve3(A,b)
    })
    // A reading far from the common figure counts less.
    if(n>4)views.forEach((v,k)=>{
      for(let i=0;i<count;i++){
        const [x,y]=project(cameras[k],P[i]),e=Math.hypot(x-v.points[i][0],y-v.points[i][1])
        robust[k][i]=v.weight[i]/(1+(e/.18)**2)
      }
    })
  }
  const errors=views.map((v,k)=>{
    let sum=0,all=0
    for(const i of body){const [x,y]=project(cameras[k],P[i]);sum+=v.weight[i]*Math.min(.6,Math.hypot(x-v.points[i][0],y-v.points[i][1]));all+=v.weight[i]}
    return sum/all
  })
  return {points:P,cameras,errors,error:errors.reduce((s,v)=>s+v,0)/errors.length}
}

// Pick, for each picture, the reading that agrees with the others. The model often takes a
// faceless figure for its own mirror image, so each reading is also tried with sides swapped.
export function consensus(star,pictures,{upper=false}={}){
  const lists=pictures.map(list=>list.flatMap(r=>[false,true].map(swap=>({...reading(r,{swap,upper}),swap,turn:r.turn,
    seen:(upper?body.slice(0,6):body).reduce((s,i)=>s+r.image[i][2],0)/(upper?6:12)}))).sort((a,b)=>b.seen-a.seen).slice(0,8))
  let best=null
  const first=lists.findIndex(l=>l.length)
  if(first<0)return null
  for(const seed of lists[first].slice(0,6)){
    const chosen=[seed],from=[first]
    let result=null
    lists.forEach((list,k)=>{
      if(k===first||!list.length)return
      let pick=null
      for(const option of list){
        const trial=fuse(star,[...chosen,option],{rounds:9}),cost=trial.error+.12*(1-option.seen)
        if(!pick||cost<pick.cost)pick={option,cost}
      }
      chosen.push(pick.option);from.push(k)
    })
    result=fuse(star,chosen)
    // A figure facing the front camera is the usual case, so a turned back must earn it.
    const cost=result.error+.12*(1-seed.seen)+(seed.swap?.03:0)
    if(!best||cost<best.cost)best={...result,cost,from,chosen}
  }
  return best
}

// No picture is rolled, so the figure's true up is square to every camera's right-hand
// axis. Pictures from different sides pin it; the front picture alone does not.
export function level(star,fused){
  const rights=fused.cameras.map(c=>row(c.R,0)),M=[0,0,0,0,0,0,0,0,0]
  rights.forEach((r,k)=>{const w=1/(.02+fused.errors[k])**2;for(let i=0;i<3;i++)for(let j=0;j<3;j++)M[3*i+j]+=w*r[i]*r[j]})
  const total=M[0]+M[4]+M[8]
  // Prefer the front picture's own up where the pictures say little.
  let up=[0,1,0]
  for(let n=0;n<60;n++){
    const y=[0,1,2].map(i=>up[i]*(1+.01)-(M[3*i]*up[0]+M[3*i+1]*up[1]+M[3*i+2]*up[2])/total+.01*(i===1?1:0))
    const l=Math.hypot(...y);up=y.map(v=>v/l)
  }
  const R=star.match([{to:[0,1,0],from:up}]),back=[R[0],R[3],R[6],R[1],R[4],R[7],R[2],R[5],R[8]]
  const by=(m,v)=>[0,1,2].map(r=>dot(row(m,r),v))
  const times=(a,b)=>[0,1,2].flatMap(r=>[0,1,2].map(c=>a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c]))
  return {...fused,points:fused.points.map(p=>by(R,p)),cameras:fused.cameras.map(c=>({...c,R:times(c.R,back)})),
    pitch:Math.acos(Math.min(1,up[1]))*180/Math.PI}
}

// How far each joint of the fitted body lands from where a picture has it, in percent of
// the body's height. The worst joint of the worst picture decides.
export function pictureError(fused,at,stature,{upper=false}={}){
  const names=['upperarm','lowerarm','hand',...(upper?[]:['thigh','calf','foot'])].flatMap(n=>[n+'_l',n+'_r'])
  const all=[]
  fused.chosen.forEach((v,k)=>{
    const c=fused.cameras[k],rows=names.map(n=>{const i=jointPoints[n],p=at(n);return {n,w:v.weight[i],to:v.uv[i],from:[dot(row(c.R,0),p),dot(row(c.R,1),p)]}}).filter(r=>r.w>.25)
    if(rows.length<4)return
    const W=rows.reduce((s,r)=>s+r.w,0),a=[0,1].map(j=>rows.reduce((s,r)=>s+r.w*r.to[j],0)/W),b=[0,1].map(j=>rows.reduce((s,r)=>s+r.w*r.from[j],0)/W)
    let top=0,low=1e-9
    for(const r of rows)for(const j of [0,1]){top+=r.w*(r.to[j]-a[j])*(r.from[j]-b[j]);low+=r.w*(r.from[j]-b[j])**2}
    const s=top/low
    for(const r of rows)all.push({view:k,joint:r.n,percent:100*Math.hypot(...[0,1].map(j=>(r.to[j]-a[j])/s-(r.from[j]-b[j])))/stature})
  })
  all.sort((x,y)=>y.percent-x.percent)
  return {worst:all[0],mean:all.reduce((s,r)=>s+r.percent,0)/all.length,over:all.filter(r=>r.percent>2).length,count:all.length}
}

export const jointPoints={upperarm_l:11,upperarm_r:12,lowerarm_l:13,lowerarm_r:14,hand_l:15,hand_r:16,pinky_01_l:17,pinky_01_r:18,
  index_01_l:19,index_01_r:20,thigh_l:23,thigh_r:24,calf_l:25,calf_r:26,foot_l:27,foot_r:28,ball_l:31,ball_r:32,nose:0,ear_l:7,ear_r:8}
export function toJoints(points,{upper=false}={}){
  const out=Object.fromEntries(Object.entries(jointPoints).filter(([,i])=>!upper||i<25).map(([n,i])=>[n,points[i]]))
  for(const s of ['_l','_r'])out['middle_01'+s]=out['index_01'+s].map((v,k)=>(v+out['pinky_01'+s][k])/2)
  return out
}
