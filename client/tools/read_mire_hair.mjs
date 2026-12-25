// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Mire's hair, head and body as her own file has them, at rest in the space of the client's skeleton: metres, facing +Z.
import {createHash} from 'node:crypto'
import {readFileSync} from 'node:fs'

const LICENSE='https://www.apache.org/licenses/LICENSE-2.0',HAIR='Mire.Mt.Hair',SKIN=['Mire.Mt.Face','Mire.Mt.Body']
// The client's name of each bone, by the one the file's own record has.
const BONES={head:'Head',neck:'Neck',chest:'Chest',leftShoulder:'LeftShoulder',rightShoulder:'RightShoulder',
  leftUpperArm:'LeftUpperArm',rightUpperArm:'RightUpperArm',leftLowerArm:'LeftLowerArm',rightLowerArm:'RightLowerArm'}

// 4x4 by columns, as glTF has them.
const product=(a,b)=>Array.from({length:16},(_,i)=>[0,1,2,3].reduce((s,k)=>s+a[4*k+i%4]*b[4*(i>>2)+k],0))
const go=(m,[x,y,z],w)=>[0,1,2].map(i=>m[i]*x+m[4+i]*y+m[8+i]*z+m[12+i]*w)
function own({matrix,translation:t=[0,0,0],rotation:[x,y,z,w]=[0,0,0,1],scale:s=[1,1,1]}){
  return matrix??[(1-2*(y*y+z*z))*s[0],2*(x*y+z*w)*s[0],2*(x*z-y*w)*s[0],0, 2*(x*y-z*w)*s[1],(1-2*(x*x+z*z))*s[1],2*(y*z+x*w)*s[1],0,
    2*(x*z+y*w)*s[2],2*(y*z-x*w)*s[2],(1-2*(x*x+y*y))*s[2],0, ...t,1]
}

// Throws when the file is not the one of p_sha256, or no longer says that it is under the Apache License 2.0.
export function read_mire(path,sha256){
  const bytes=readFileSync(path),has=createHash('sha256').update(bytes).digest('hex')
  if(has!==sha256)throw Error(`${path} is not the avatar of client/cube_sandbox/avatar_cache.gd: ${has}`)
  const long=bytes.readUInt32LE(12),file=JSON.parse(bytes.toString('utf8',20,20+long)),binary=bytes.subarray(28+long)
  const {meta,humanoid}=file.extensions.VRM
  if(meta.otherLicenseUrl!==LICENSE||meta.allowedUserName!=='Everyone'||meta.commercialUssageName!=='Allow')throw Error('The avatar no longer says it is under the Apache License 2.0')
  function numbers(index){
    const {bufferView,byteOffset=0,componentType,count,type,normalized,sparse}=file.accessors[index],view=file.bufferViews[bufferView]
    if(normalized||sparse)throw Error('An accessor of a kind this does not read')
    const [size,read]={5121:[1,'readUInt8'],5123:[2,'readUInt16LE'],5125:[4,'readUInt32LE'],5126:[4,'readFloatLE']}[componentType]
    const each={SCALAR:1,VEC2:2,VEC3:3,VEC4:4,MAT4:16}[type],from=(view.byteOffset??0)+byteOffset,stride=view.byteStride??size*each
    return Array.from({length:count*each},(_,i)=>binary[read](from+Math.floor(i/each)*stride+i%each*size))
  }
  const parents=new Map(file.nodes.flatMap(({children=[]},n)=>children.map(c=>[c,n]))),places=new Map()
  const place=n=>{if(!places.has(n))places.set(n,parents.has(n)?product(place(parents.get(n)),own(file.nodes[n])):own(file.nodes[n]));return places.get(n)}
  // A VRM 0 looks along -Z; the client's skeleton looks along +Z.
  const about=([x,y,z])=>[-x,y,-z]
  function at_rest(node,primitive){
    const {attributes:a,indices}=primitive,skin=file.skins[node.skin],inverse=numbers(skin.inverseBindMatrices)
    const poses=skin.joints.map((joint,j)=>product(place(joint),inverse.slice(16*j,16*j+16)))
    const [points,normals,joints,weights]=[a.POSITION,a.NORMAL,a.JOINTS_0,a.WEIGHTS_0].map(numbers),out={places:[],normals:[],uv:numbers(a.TEXCOORD_0),indices:numbers(indices)}
    for(let v=0;v<points.length/3;v++){
      const p=[0,0,0],n=[0,0,0]
      let all=0
      for(let k=4*v;k<4*v+4;k++)if(weights[k]){
        all+=weights[k]
        go(poses[joints[k]],points.slice(3*v,3*v+3),1).forEach((x,d)=>{p[d]+=x*weights[k]})
        go(poses[joints[k]],normals.slice(3*v,3*v+3),0).forEach((x,d)=>{n[d]+=x*weights[k]})
      }
      out.places.push(...about(p.map(x=>x/all)));out.normals.push(...about(n.map(x=>x/Math.hypot(...n))))
    }
    return out
  }
  const rests=Object.fromEntries(humanoid.humanBones.filter(({bone})=>BONES[bone]).map(({bone,node})=>[BONES[bone],about(place(node).slice(12,15))]))
  const surfaces=file.nodes.filter(n=>n.mesh!==undefined&&n.skin!==undefined).flatMap(n=>file.meshes[n.mesh].primitives.map(p=>[file.materials[p.material].name,n,p]))
  const of=names=>surfaces.filter(([name])=>names.includes(name)).map(([,n,p])=>at_rest(n,p))
  return {license:meta.otherLicenseUrl,author:meta.author,rests,hair:of([HAIR])[0],skin:of(SKIN)}
}
