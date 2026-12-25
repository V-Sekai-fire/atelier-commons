// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Mire's moving hair, from her own file: what avbd_hair/hanging_hair.gd puts on her.
//   node client/tools/make_mire_hair.mjs VRM_mire.vrm VRM_mire.strands      (the second beside the first)
// Her hair is a closed shell whose texture is laid out along the hair. Lines are laid on it from the root edge to the
// tips; some of them become the solver's guides; each vertex of the shell goes with the knots about it. What comes out
// is made from VRM_mire.vrm by Mohka Noir - Café Mohka, under the Apache License 2.0, and stays under it; the file
// says so itself. The same input gives the same bytes.
import {readFileSync,writeFileSync} from 'node:fs'
import {read_mire} from './read_mire_hair.mjs'
const source='../../editor/src/'
const {random}=await import(source+'portrait/surface.js'),{region}=await import(source+'hair-studio/curves.js')
const {groupTracks}=await import(source+'hair-studio/locks/cluster.js'),{write_arrays}=await import(source+'physics/strands/file.js')
const {hang,knots,numbers,packed,version}=await import(source+'physics/strands/hang.js'),{fit_shapes}=await import(source+'physics/strands/shapes.js')

const lines=6000,guide_count=160,links_each=16
const {hypot,min,max}=Math
const [url,sha256]=['MIRE_URL','MIRE_SHA256'].map(name=>readFileSync(new URL('../cube_sandbox/avatar_cache.gd',import.meta.url),'utf8').match(`const ${name} := "(.*)"`)[1])
const dump=read_mire(process.argv[2],sha256),{hair,rests}=dump
const places=Float32Array.from(hair.places),normals=Float32Array.from(hair.normals),uv=hair.uv,indices=hair.indices,triangles=indices.length/3
const corner=(t,k)=>{const v=indices[3*t+k];return [uv[2*v],uv[2*v+1]]}
const across=(a,b,c)=>(b[0]-a[0])*(c[1]-a[1])-(c[0]-a[0])*(b[1]-a[1])

// The ties are on the hair's material, in a corner of the texture.
const is_tie=t=>[0,1,2].every(k=>{const [u,v]=corner(t,k);return u>.47&&u<.6&&v<.09})
const is_flat=t=>Math.abs(across(...[0,1,2].map(k=>corner(t,k))))<1e-9
// Which way the hair runs in the texture: down, and for the fringe and the inner
// layer away from where the painted hair fans out.
function run(u,v){
  const from=v<.47&&u<.625?[.32,0]:u>.43&&u<.6&&v>.5&&v<.77?[.467,.5]:undefined
  if(!from)return [0,1]
  const long=hypot(u-from[0],v-from[1])||1
  return [(u-from[0])/long,(v-from[1])/long]
}
const beside=new Int32Array(3*triangles).fill(-1),edges=new Map()
for(let e=0;e<3*triangles;e++){
  const t=Math.floor(e/3),a=indices[e],b=indices[3*t+(e+1)%3],key=min(a,b)*1e6+max(a,b)
  if(edges.has(key)){beside[e]=Math.floor(edges.get(key)/3);beside[edges.get(key)]=t}else edges.set(key,e)
}
function place(t,q){
  const [a,b,c]=[0,1,2].map(k=>corner(t,k)),all=across(a,b,c),y=across(a,q,c)/all,z=across(a,b,q)/all
  return [0,1,2].map(d=>(1-y-z)*places[3*indices[3*t]+d]+y*places[3*indices[3*t+1]+d]+z*places[3*indices[3*t+2]+d])
}
// From a place in a triangle along the hair to the edge of the shell.
function walk(t,q,way){
  const out=[]
  for(let step=0,came=-1;step<400;step++){
    const d=run(...q).map(x=>x*way)
    let far=Infinity,side=-1
    for(let e=0;e<3;e++){
      if(came>=0&&beside[3*t+e]===came)continue
      const a=corner(t,e),b=corner(t,(e+1)%3),r=[b[0]-a[0],b[1]-a[1]],all=d[0]*r[1]-d[1]*r[0]
      if(Math.abs(all)<1e-12)continue
      const s=((a[0]-q[0])*r[1]-(a[1]-q[1])*r[0])/all,w=((a[0]-q[0])*d[1]-(a[1]-q[1])*d[0])/all
      if(s>-1e-7&&w>=-1e-4&&w<=1+1e-4&&s<far){far=s;side=e}
    }
    if(side<0)break
    q=[q[0]+d[0]*max(0,far),q[1]+d[1]*max(0,far)]
    if(!is_flat(t))out.push(place(t,q))
    if(beside[3*t+side]<0)break
    came=t;t=beside[3*t+side]
  }
  return out
}

const areas=[]
for(let t=0,sum=0;t<triangles;t++){
  if(!is_flat(t)&&!is_tie(t)){
    const [a,b,c]=[0,1,2].map(k=>places.subarray(3*indices[3*t+k],3*indices[3*t+k]+3)),x=[0,1,2].map(d=>b[d]-a[d]),y=[0,1,2].map(d=>c[d]-a[d])
    sum+=hypot(x[1]*y[2]-x[2]*y[1],x[2]*y[0]-x[0]*y[2],x[0]*y[1]-x[1]*y[0])/2
  }
  areas.push(sum)
}
const rng=random(317),stride=3*knots,laid=new Float32Array(lines*stride)
for(let made=0;made<lines;){
  const want=rng()*areas.at(-1),t=areas.findIndex(area=>area>=want)
  let a=rng(),b=rng()
  if(a+b>1){a=1-a;b=1-b}
  const c=[0,1,2].map(k=>corner(t,k)),q=[0,1].map(d=>c[0][d]+a*(c[1][d]-c[0][d])+b*(c[2][d]-c[0][d]))
  const line=[...walk(t,q,-1).reverse(),place(t,q),...walk(t,q,1)],lengths=[0]
  for(let i=1;i<line.length;i++)lengths.push(lengths[i-1]+hypot(...line[i].map((x,d)=>x-line[i-1][d])))
  if(!(lengths.at(-1)>=.02))continue
  for(let n=0,i=0;n<knots;n++){
    const at=lengths.at(-1)*n/(knots-1)
    while(i<lengths.length-2&&lengths[i+1]<at)i++
    const w=(at-lengths[i])/(lengths[i+1]-lengths[i]||1)
    for(let d=0;d<3;d++)laid[made*stride+3*n+d]=line[i][d]*(1-w)+line[i+1][d]*w
  }
  made++
}

// The editor's grouping knows a head about 1.61 m up; this one is brought there for it.
const face=dump.skin[0].places,span=d=>{let a=9,b=-9;for(let i=d;i<face.length;i+=3){a=min(a,face[i]);b=max(b,face[i])}return [a,b]}
const [wide,high,deep]=[0,1,2].map(span),skull=[0,high[1]-(wide[1]-wide[0])/2,(deep[0]+deep[1])/2],middle=[0,1.61,.01]
const there=laid.map((v,i)=>v+middle[i%3]-skull[i%3]),ids=Uint16Array.from({length:lines},(_,i)=>i)
const {nodes}=groupTracks({out:there,ids,zones:Uint8Array.from(ids,i=>region(there[i*stride+15],there[i*stride+17])),holds:new Float32Array(lines),keys:ids},guide_count)
const guides=new Float32Array(nodes.flatMap(({rep})=>[...laid.subarray(rep*stride,(rep+1)*stride)])),count=nodes.length
// What lies on the head is held by it.
const holds=Float32Array.from({length:count},(_,g)=>{
  let on=0,all=0
  for(let at=g*stride+3;at<(g+1)*stride;at+=3){
    const long=hypot(...[0,1,2].map(d=>guides[at+d]-guides[at-3+d]))
    all+=long
    if(guides[at+1]>skull[1]-.02)on+=long
  }
  return max(.2,min(.8,on/all))
})

const bones=['Head','Neck','Chest','LeftShoulder','RightShoulder','LeftUpperArm','RightUpperArm'],[,neck,chest]=bones.map(b=>rests[b])
// The head's own numbers are those of the skeleton at rest.
const at_rest=bones.map((b,i)=>{const [x,y,z]=i?rests[b]:[0,0,0];return [1,0,0,x,0,1,0,y,0,0,1,z]})
const spans=[[0,[0,skull[1]+.02,skull[2]-.02],[0,skull[1]+.02,skull[2]+.02]],[0,[0,skull[1]-.03,skull[2]+.02],[0,high[0]+.03,skull[2]+.045]],
  [1,neck,rests.Head],[2,[-.05,neck[1]-.07,chest[2]-.03],[.05,neck[1]-.07,chest[2]-.03]],
  [3,rests.LeftShoulder,rests.LeftUpperArm],[4,rests.RightShoulder,rests.RightUpperArm],[5,rests.LeftUpperArm,rests.LeftLowerArm],[6,rests.RightUpperArm,rests.RightLowerArm]]
const near=dump.skin.flatMap(s=>s.places.filter((_,i)=>s.places[i-i%3+1]>neck[1]-.12)),shapes=fit_shapes(near,spans)
function solver(every,rate){
  const made=hang({guides,holds,bones:at_rest.flat(),shapes,numbers:numbers({stiffness:88,damping:30}),every,rate})
  for(let f=0;f<60;f++)made.run(at_rest.flat(),1/60)
  // It begins from rest wherever it is put on.
  for(const s of made.solvers)s.integers[s.integers[14]+13]=1
  return made
}

// A tie goes as one thing, with the knots about its middle, and gathers the
// lock: the hair in it goes with it, and lets go of it over the next centimetres.
const vertices=places.length/3,side=new Int8Array(vertices).fill(-1),ties=[[],[]],half=links_each/2
for(let t=0;t<triangles;t++)if(is_tie(t))for(let k=0;k<3;k++){const v=indices[3*t+k];side[v]=places[3*v]>0?1:0}
side.forEach((s,v)=>s>=0&&ties[s].push(v))
const middles=ties.map(list=>[0,1,2].map(d=>list.reduce((a,v)=>a+places[3*v+d],0)/list.length))
// Where along the hair a lock is held firmly by its tie, and where no more.
const firm=.018,free=.06
// Her hair lies in layers, and one that went with other knots than the one over
// it would come through it. So nearness is counted round the head and down it,
// and how deep a place lies does not count: everything is laid on one surface,
// a ball about the skull and below its middle a pipe.
const wide_as=.1
function laid_out(x,y,z){
  const d=[x-skull[0],max(0,y-skull[1]),z-skull[2]],long=hypot(...d)||1
  return [wide_as*d[0]/long,min(0,y-skull[1])+wide_as*d[1]/long,wide_as*d[2]/long]
}
const knots_out=Array.from({length:guides.length/3},(_,n)=>laid_out(...guides.subarray(3*n,3*n+3)))
function about(place){
  const p=laid_out(...place)
  const found=Array.from({length:count},(_,g)=>{
    let best=Infinity,knot=0
    for(let n=g*knots;n<(g+1)*knots;n++){const k=knots_out[n],far=hypot(k[0]-p[0],k[1]-p[1],k[2]-p[2]);if(far<best){best=far;knot=n}}
    return [best,knot]
  }).sort((a,b)=>a[0]-b[0]),reach=found[half][0]+1e-4
  const weights=found.slice(0,half).map(([far])=>(1-far/reach)**2+1e-6),all=weights.reduce((a,w)=>a+w)
  return weights.map((w,k)=>[found[k][1],w/all])
}
const tied=middles.map(about),links=new DataView(new ArrayBuffer(8*links_each*vertices))
for(let v=0;v<vertices;v++){
  const p=places.subarray(3*v,3*v+3),s=p[0]>0?1:0,[x,y,z]=middles[s],w=min(1,max(0,(free-Math.abs(p[1]-y))/(free-firm)))
  const held=side[v]>=0?1:hypot(p[0]-x,p[2]-z)<.035?w*w*(3-2*w):0
  const both=[...about(p).map(([knot,share])=>[knot,share*(1-held)]),...tied[s].map(([knot,share])=>[knot,share*held])]
  both.forEach(([knot,share],k)=>{const at=8*(v*links_each+k);links.setInt32(at,knot,true);links.setFloat32(at+4,share,true)})
}
writeFileSync(process.argv[3],write_arrays({
  source:url,author:dump.author,license:dump.license,changes:'Guides laid along the hair; the hair mesh at rest, with the knots each vertex goes with.',
  replaces:{materials:['Mire.Mt.Hair'],chains:['Hair.Root','Hair.Back','Hair.Front','Hair.Side.L','Hair.Side.R','Hair.Middle.L','Hair.Middle.R']},
  motion:{version,bones,rests:at_rest,bone:0,metre:1,timing:[240,.1,.5],far_timing:[144,.1,.5],gravity:5,air:12,air_most:15}
},{guides,holds,shell_rest:places,shell_normals:normals,shell_uv:Float32Array.from(uv),shell_indices:Int32Array.from(indices),shell_links:new Uint8Array(links.buffer),...packed(solver(2,240)),...packed(solver(6,144),'far')}))
console.log(`PASS ${count} guides, ${vertices} vertices`)
