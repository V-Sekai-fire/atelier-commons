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
export function reading({image,world},{swap=false,upper=false,ratio=.75}={}){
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
  return {uv,depth,weight,scale,ratio}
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
export function fuse(star,views,{rounds=25,trust=.12,distance=Infinity,start=0,flip=false}={}){
  const mean=(list,weight)=>{const s=weight.reduce((a,b)=>a+b,0);return list[0].map((_,k)=>list.reduce((t,v,i)=>t+v[k]*weight[i],0)/s)}
  const size=v=>Math.sqrt(body.reduce((s,i)=>s+v.weight[i]*Math.hypot(v.uv[i][0]-v.centre[0],v.uv[i][1]-v.centre[1])**2,0)/body.reduce((s,i)=>s+v.weight[i],0))
  views=views.map(v=>{
    const c={...v,centre:mean(v.uv,v.weight)}
    c.size=size(c)
    c.points=v.uv.map(([x,y],i)=>[(x-c.centre[0])/c.size,(y-c.centre[1])/c.size,v.depth[i]/c.size])
    const z=mean(c.points,v.weight)[2]
    c.points.forEach(p=>{p[2]-=z})
    // Where the picture's middle lies, for undoing its perspective.
    c.axis=[(c.ratio/2-c.centre[0])/c.size,(-.5-c.centre[1])/c.size]
    c.flat=c.points.map(p=>p.slice())
    return c
  })
  // Begin from the 3D guess of one picture. When that is not the first, turn it to the first.
  let P=views[start].points.map(p=>p.slice())
  if(start){
    const w=views[0].weight.map((v,i)=>Math.sqrt(v*views[start].weight[i]))
    const R=star.match(P.map((from,i)=>({from,to:views[0].points[i],weight:w[i]})))
    P=P.map(p=>[0,1,2].map(k=>dot(row(R,k),p)))
  }
  // The same picture seen with near and far exchanged.
  if(flip)P=P.map(([x,y,z])=>[x,y,-z])
  const cameras=views.map(()=>({R:[1,0,0,0,1,0,0,0,1],s:1,t:[0,0]}))
  const robust=views.map(v=>v.weight.slice())
  const project=(c,p)=>[c.s*dot(row(c.R,0),p)+c.t[0],c.s*dot(row(c.R,1),p)+c.t[1]]
  for(let n=0;n<rounds;n++){
    views.forEach((v,k)=>{
      const c=cameras[k]
      // A camera at a finite distance draws near parts larger. Shrink each point towards the
      // middle of the picture by its depth, so the rest can treat the camera as far away.
      if(n>1&&Number.isFinite(distance))v.points.forEach((p,i)=>{
        const near=Math.max(.4,Math.min(1.6,1-c.s*dot(row(c.R,2),P[i])/distance))
        for(const j of [0,1])p[j]=v.axis[j]+(v.flat[i][j]-v.axis[j])*near
      })
      if(k){
        // Depth along the camera comes from the current points once a camera exists.
        const seen=v.points.map((p,i)=>n?[(p[0]-c.t[0])/c.s,(p[1]-c.t[1])/c.s,.97*dot(row(c.R,2),P[i])+.03*p[2]]:p)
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
  return {points:P,cameras,errors,sized:views.map(v=>({size:v.size,centre:v.centre})),error:errors.reduce((s,v)=>s+v,0)/errors.length}
}

// How hard a pose is to hold. One picture cannot tell a lean forward from a lean back, and
// people take the easier one. For each joint: the sideways distance from the joint to the
// middle of the weight it carries, times that weight. Lengths are in body heights, weights in body weights.
export function effort(points,upper=false){
  const P=points,mid=(a,b)=>P[a].map((v,k)=>(v+P[b][k])/2),hips=mid(23,24),chest=mid(11,12),head=mid(7,8)
  const len=(a,b)=>Math.hypot(...a.map((v,k)=>v-b[k])),tall=(len(hips,chest)+(upper?len(hips,chest)*1.7:(len(P[23],P[25])+len(P[25],P[27])+len(P[24],P[26])+len(P[26],P[28]))/2))*1.36
  const at=(a,b,t)=>a.map((v,k)=>v+(b[k]-v)*t)
  // [weight, where]: usual body segment shares.
  const arm=s=>[[.028,at(P[11+s],P[13+s],.44)],[.022,at(P[13+s],P[15+s],.6)]],leg=s=>[[.1,at(P[23+s],P[25+s],.43)],[.061,at(P[25+s],P[27+s],.6)]]
  const trunk=[[.497,at(hips,chest,.45)],[.081,head]],arms=[...arm(0),...arm(1)]
  const moment=(joint,parts)=>{let w=0,x=0,z=0;for(const [m,c] of parts){w+=m;x+=m*c[0];z+=m*c[2]}return Math.hypot(x-w*joint[0],z-w*joint[2])/tall}
  let sum=moment(hips,[...trunk,...arms])**2
  for(const s of [0,1])sum+=moment(P[11+s],arm(s))**2+moment(P[13+s],arm(s).slice(1))**2
  if(!upper){
    const whole=[...trunk,...arms,...leg(0),...leg(1)],low=[25,26,27,28,23,24].sort((a,b)=>P[a][1]-P[b][1]),floor=P[low[0]][1]
    // What is near the floor carries; the weight should stand over it, and each bent knee works.
    const carry=low.filter(i=>P[i][1]-floor<.09*tall),base=[0,1,2].map(k=>carry.reduce((t,i)=>t+P[i][k],0)/carry.length),reach=Math.max(...carry.map(i=>Math.hypot(P[i][0]-base[0],P[i][2]-base[2])))/tall
    sum+=Math.max(0,moment(base,whole)-reach)**2
    for(const s of [0,1])if(P[27+s][1]-floor<.09*tall&&P[25+s][1]-floor>.12*tall)sum+=(.5*moment(P[25+s],[...trunk,...arms,...leg(0).slice(0,1),...leg(1).slice(0,1)]))**2
  }
  return Math.sqrt(sum)
}

// A depth map gives nearness up to a scale and a shift that change from picture to picture.
// So compare how joints rank, by correlation, over the joints that are in plain sight.
export function nearness({w,h,data}){
  const bytes=Buffer.from(data,'base64')
  return (x,y)=>{
    const u=Math.round(x*h-.5),v=Math.round(y*h-.5)
    let best=0
    // The joint lies inside the limb, so take the middle of a small patch.
    const patch=[]
    for(let j=-1;j<=1;j++)for(let i=-1;i<=1;i++){const a=u+i,b=v+j;if(a>=0&&b>=0&&a<w&&b<h)patch.push(bytes[b*w+a])}
    if(patch.length)best=patch.sort((a,b)=>a-b)[patch.length>>1]
    return patch.length?best/255:null
  }
}
export function depthAgreement(result,chosen){
  let sum=0,n=0
  chosen.forEach((v,k)=>{
    if(!v.near)return
    const rows=body.filter(i=>v.weight[i]>.35&&v.near[i]!==null).map(i=>[v.near[i],dot(row(result.cameras[k].R,2),result.points[i])])
    if(rows.length<5)return
    const m=[0,1].map(j=>rows.reduce((s,r)=>s+r[j],0)/rows.length);let a=0,b=0,c=0
    for(const r of rows){a+=(r[0]-m[0])*(r[1]-m[1]);b+=(r[0]-m[0])**2;c+=(r[1]-m[1])**2}
    // A figure nearly flat to the camera has no order to tell.
    if(c/rows.length<.012)return
    sum+=a/Math.sqrt(b*c+1e-9);n++
  })
  return n?sum/n:0
}

// Pick, for each picture, the reading that agrees with the others. The model often takes a
// faceless figure for its own mirror image, so each reading is also tried with sides swapped.
export function consensus(star,pictures,{upper=false,distance=Infinity,away=false,inverted=false,hold=.35,near=[],depth=.12}={}){
  // An upside-down reading of an upright figure is a misreading in any picture.
  const standing=r=>inverted||(r.image[23][1]+r.image[24][1]-r.image[11][1]-r.image[12][1])>-.02
  const lists=pictures.map((list,k)=>list.filter(standing).flatMap(r=>[false,true].map(swap=>({...reading(r,{swap,upper}),near:near[k]&&r.image.map((_,i)=>{const p=r.image[swap?other[i]:i];return near[k](p[0],p[1])}),swap,turn:r.turn,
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
        const trial=fuse(star,[...chosen,option],{rounds:9,distance}),cost=trial.error+.12*(1-option.seen)
        if(!pick||cost<pick.cost)pick={option,cost}
      }
      chosen.push(pick.option);from.push(k)
    })
    const side=from.indexOf(2)
    let least=Infinity
    for(let start=0;start<chosen.length;start++)for(const flip of start?[false]:[false,true]){
      const trial=fuse(star,chosen,{distance,rounds:70,trust:.03,start,flip}),held=effort(level(star,{...trial,chosen},side).points,upper),seen=depthAgreement(trial,chosen),cost=trial.error+hold*held-depth*seen
      if(cost<least){least=cost;result={...trial,effort:held,depth:seen}}
    }
    // A figure facing the front camera is the usual case, so a turned back must earn it.
    const [l,r,a,b]=[11,12,23,24].map(i=>result.points[i])
    const across=l.map((v,k)=>v-r[k]),trunk=l.map((v,k)=>v+r[k]-a[k]-b[k])
    const facing=(across[0]*trunk[1]-across[1]*trunk[0])/(Math.hypot(...across)*Math.hypot(...trunk)+1e-9)
    // Heads are above hips unless the pose is an inversion.
    const fallen=Math.max(0,-trunk[1]/(Math.hypot(...trunk)+1e-9))
    const cost=result.error+hold*result.effort-depth*result.depth+.12*(1-seed.seen)+(away||first?0:.12*Math.max(0,-facing))+(inverted?0:.3*fallen)
    if(!best||cost<best.cost)best={...result,cost,from,chosen}
  }
  return best
}

// No picture is rolled, so the figure's true up is square to every camera's right-hand
// axis. Pictures from different sides pin it; the front picture alone does not.
// The side pictures here are drawn from a level camera, so when one was read well its own up
// is the better witness: `side` is its place in the fused list.
// `heading` is false when no front picture was read; then the chest faces forward.
export function level(star,fused,side=-1,heading=true){
  const rights=fused.cameras.map(c=>row(c.R,0)),M=[0,0,0,0,0,0,0,0,0]
  rights.forEach((r,k)=>{const w=1/(.02+fused.errors[k])**2;for(let i=0;i<3;i++)for(let j=0;j<3;j++)M[3*i+j]+=w*r[i]*r[j]})
  const total=M[0]+M[4]+M[8]
  // Prefer the front picture's own up where the pictures say little.
  let up=[0,1,0]
  for(let n=0;n<60;n++){
    const y=[0,1,2].map(i=>up[i]*(1+.01)-(M[3*i]*up[0]+M[3*i+1]*up[1]+M[3*i+2]*up[2])/total+.01*(i===1?1:0))
    const l=Math.hypot(...y);up=y.map(v=>v/l)
  }
  if(side>=0&&fused.errors[side]<.16){
    const own=row(fused.cameras[side].R,1),mix=up.map((v,k)=>.25*v+.75*own[k]),l=Math.hypot(...mix)
    if(l>.6)up=mix.map(v=>v/l)
  }
  // Level alone leaves the heading free. The front picture looks along the z axis.
  let ahead=row(fused.cameras[0].R,2)
  if(!heading){
    const [l,r]=[fused.points[11],fused.points[12]],a=l.map((v,k)=>v-r[k])
    ahead=[a[1]*up[2]-a[2]*up[1],a[2]*up[0]-a[0]*up[2],a[0]*up[1]-a[1]*up[0]]
  }
  const rise=dot(ahead,up),flat=ahead.map((v,k)=>v-rise*up[k]),long=Math.hypot(...flat)
  const R=long>.2?star.match([{to:[0,1,0],from:up},{to:[0,0,1],from:flat.map(v=>v/long)}]):star.match([{to:[0,1,0],from:up}]),back=[R[0],R[3],R[6],R[1],R[4],R[7],R[2],R[5],R[8]]
  const by=(m,v)=>[0,1,2].map(r=>dot(row(m,r),v))
  const times=(a,b)=>[0,1,2].flatMap(r=>[0,1,2].map(c=>a[3*r]*b[c]+a[3*r+1]*b[3+c]+a[3*r+2]*b[6+c]))
  return {...fused,turned:R,points:fused.points.map(p=>by(R,p)),cameras:fused.cameras.map(c=>({...c,R:times(c.R,back)})),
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

// The posed body drawn again with the reference's own bone lengths, so that the error
// speaks of the pose and not of the two bodies' proportions.
export function reproportion(fused,at,turned=v=>v){
  const P=fused.points,J=n=>P[jointPoints[n]],len=(a,b)=>Math.hypot(...a.map((v,k)=>v-b[k])),mid=(a,b)=>a.map((v,k)=>(v+b[k])/2)
  const out={},put=(name,from,a,b,length)=>{const d=b.map((v,k)=>v-a[k]),l=Math.hypot(...d)||1;out[name]=from.map((v,k)=>v+d[k]/l*length)}
  const hips=mid(at('thigh_l'),at('thigh_r')),chest=mid(at('upperarm_l'),at('upperarm_r')),root=[0,0,0]
  put('chest',root,hips,chest,len(mid(J('thigh_l'),J('thigh_r')),mid(J('upperarm_l'),J('upperarm_r'))))
  for(const s of ['_l','_r']){
    put('thigh'+s,root,hips,at('thigh'+s),len(J('thigh_l'),J('thigh_r'))/2)
    put('upperarm'+s,out.chest,chest,at('upperarm'+s),len(J('upperarm_l'),J('upperarm_r'))/2)
    for(const [a,b] of [['upperarm','lowerarm'],['lowerarm','hand'],['thigh','calf'],['calf','foot']])
      put(b+s,out[a+s],at(a+s),at(b+s),(len(J(a+'_l'),J(b+'_l'))+len(J(a+'_r'),J(b+'_r')))/2)
  }
  const arm=n=>(len(J(n+'_l'),J(n==='thigh'?'calf_l':'foot_l'))+len(J(n+'_r'),J(n==='thigh'?'calf_r':'foot_r')))/2
  // Standing height from the trunk and legs, at this body's ratio of the two.
  const stature=(len(root,out.chest)+arm('thigh')+arm('calf'))*1.36
  return {at:n=>turned(out[n]),stature}
}

export const jointPoints={upperarm_l:11,upperarm_r:12,lowerarm_l:13,lowerarm_r:14,hand_l:15,hand_r:16,pinky_01_l:17,pinky_01_r:18,
  index_01_l:19,index_01_r:20,thigh_l:23,thigh_r:24,calf_l:25,calf_r:26,foot_l:27,foot_r:28,ball_l:31,ball_r:32,nose:0,ear_l:7,ear_r:8}
export function toJoints(points,{upper=false}={}){
  const out=Object.fromEntries(Object.entries(jointPoints).filter(([,i])=>!upper||i<25).map(([n,i])=>[n,points[i]]))
  for(const s of ['_l','_r'])out['middle_01'+s]=out['index_01'+s].map((v,k)=>(v+out['pinky_01'+s][k])/2)
  return out
}
