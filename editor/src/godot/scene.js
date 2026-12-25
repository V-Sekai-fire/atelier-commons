// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Turn an exported GLB into the calls that build the same character in Godot 4.8.
import {Matrix4,Quaternion,Vector3} from 'three'
import {readGlb} from './glb.js'
import {CallList} from './calls.js'
import {colors,float,name as stringName,path,vector2,vector3,quaternion,color,transform,strings,vectors2,vectors3} from './variant.js'
import {unifiedExpressions} from '../motion/unified-expressions.js'

export const textureKinds={color:0,normal:1,data:2,cutout:3}
const makima=5 // Animation.INTERPOLATION_MAKIMA: smooth between keys, with little overshoot
const eightWeights=2**27 // Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
const clean=(text,fallback)=>(text||'').replace(/[.:@/"%]/g,'_').trim()||fallback
// Godot wants each parent bone before its children.
export function parentsFirst(joints,parents){
  const left=new Set(joints),out=[]
  const visit=node=>{
    if(!left.delete(node))return
    visit(parents[node])
    out.push(node)
  }
  joints.forEach(visit)
  return out
}
// A blend shape costs memory for every vertex of its mesh. Split off the
// triangles that no shape moves by a tenth of a millimetre.
export function splitMoved(index,targets){
  const moved=[],still=[]
  for(let i=0;i<index.length;i+=3){
    const corners=[index[i],index[i+1],index[i+2]]
    const live=corners.some(v=>targets.some(({array})=>Math.hypot(array[3*v],array[3*v+1],array[3*v+2])>1e-4))
    ;(live?moved:still).push(...corners)
  }
  return {moved,still}
}
// Keep only the vertices an index uses.
export function compact(index){
  const map=new Map(),rows=[]
  const out=Uint32Array.from(index,v=>{
    if(!map.has(v)){map.set(v,rows.length);rows.push(v)}
    return map.get(v)
  })
  return {index:out,take:(array,width)=>{
    const picked=new array.constructor(rows.length*width)
    rows.forEach((v,i)=>{for(let j=0;j<width;j++)picked[i*width+j]=array[v*width+j]})
    return picked
  }}
}
function unique(){
  const used=new Set()
  return (text,fallback)=>{
    const base=clean(text,fallback)
    let next=base
    for(let i=2;used.has(next);i++)next=base+' '+i
    used.add(next)
    return next
  }
}
const srgb=v=>v<=.0031308?v*12.92:1.055*v**(1/2.4)-.055
const localMatrix=node=>node.matrix?new Matrix4().fromArray(node.matrix):new Matrix4().compose(
  new Vector3(...node.translation||[0,0,0]),new Quaternion(...node.rotation||[0,0,0,1]),new Vector3(...node.scale||[1,1,1]))

// Godot lights a normal map through tangents. Sum them per triangle and make
// each one perpendicular to its normal, with the handedness glTF uses.
export function tangents({position,normal,uv,index}){
  const n=position.length/3,s=new Float32Array(n*3),t=new Float32Array(n*3),out=new Float32Array(n*4)
  for(let f=0;f<index.length;f+=3){
    const [a,b,c]=[index[f],index[f+1],index[f+2]]
    const u1=uv[2*b]-uv[2*a],v1=uv[2*b+1]-uv[2*a+1],u2=uv[2*c]-uv[2*a],v2=uv[2*c+1]-uv[2*a+1],d=u1*v2-u2*v1
    if(!d)continue
    for(let k=0;k<3;k++){
      const x=position[3*b+k]-position[3*a+k],y=position[3*c+k]-position[3*a+k]
      const along=(v2*x-v1*y)/d,across=(u1*y-u2*x)/d
      for(const i of [a,b,c]){s[3*i+k]+=along;t[3*i+k]+=across}
    }
  }
  const N=new Vector3(),S=new Vector3(),T=new Vector3()
  for(let i=0;i<n;i++){
    N.fromArray(normal,3*i);S.fromArray(s,3*i);T.fromArray(t,3*i)
    S.addScaledVector(N,-N.dot(S))
    if(S.lengthSq()<1e-20)S.set(Math.abs(N.x)<.9?1:0,Math.abs(N.x)<.9?0:1,0).addScaledVector(N,Math.abs(N.x)<.9?-N.x:-N.y)
    S.normalize().toArray(out,4*i)
    // The V axis of a glTF texture points down.
    out[4*i+3]=N.cross(S).dot(T)>0?-1:1
  }
  return out
}
// Keep the strongest influences when a vertex has more than Godot can hold.
export function influences(sets){
  const count=sets[0].weights.length/4,width=sets.length>1?8:4
  const bones=new Int32Array(count*width),weights=new Float32Array(count*width)
  for(let i=0;i<count;i++){
    const rows=[]
    for(const set of sets)for(let j=0;j<4;j++)if(set.weights[4*i+j]>0)rows.push([set.joints[4*i+j],set.weights[4*i+j]])
    rows.sort((a,b)=>b[1]-a[1]).length=Math.min(rows.length,width)
    const sum=rows.reduce((total,row)=>total+row[1],0)||1
    rows.forEach(([bone,weight],j)=>{bones[i*width+j]=bone;weights[i*width+j]=weight/sum})
  }
  return {bones,weights,width}
}

const behaviour=tree=>`extends Node

## The character performs once when the scene starts. Call perform() to play the
## recording again and stop() to end it early.

var performing := true

func _ready() -> void:
	get_node(TREE).animation_finished.connect(_finished)

func perform() -> void:
	performing = true

func stop() -> void:
	performing = false

func _finished(clip: StringName) -> void:
	if clip == &"perform":
		performing = false
`.replace('TREE',()=>JSON.stringify(tree))

// pixels(blob, {opaque}) resolves to {data, width, height} as RGBA bytes.
// How a glTF texture slot lays its texture: scale, offset and turn (KHR_texture_transform).
const layout=slot=>{
  const {scale=[1,1],offset=[0,0],rotation=0}=slot.extensions?.KHR_texture_transform||{}
  return [...scale,...offset,rotation]
}
const literal=v=>{const text=String(+(+v).toFixed(6));return /\./.test(text)?text:text+'.0'}
// The place in the texture, as three.js works it out: it wrote the file, and its picture is the
// one the author saw. The turn comes first, then the scale, then the offset.
const placed=([across,down,right,below,turn])=>{
  const c=Math.cos(turn),s=Math.sin(turn)
  return 'vec2('+literal(across*c)+'*UV.x+'+literal(across*s)+'*UV.y+'+literal(right)+','+literal(-down*s)+'*UV.x+'+literal(down*c)+'*UV.y+'+literal(below)+')'
}
// A Godot shader that draws what StandardMaterial3D draws for the same glTF material, with each
// texture laid its own way. `laid` has a layout for each texture the material uses.
// Colours are linear here, as glTF has them: a shader's numbers are not read as sRGB.
export function layeredShader({laid,see=0,cutoff=.5,doubleSided=false,colored=false,albedo=[1,1,1,1],metallic=1,roughness=1,normalScale=1,glow=null,strength=1}){
  const vec=values=>'vec'+values.length+'('+values.map(literal).join(',')+')'
  const sampler=(name,hint)=>'uniform sampler2D '+name+'_map : '+hint+', filter_linear_mipmap, repeat_enable;'
  const lines=['shader_type spatial;','render_mode blend_mix, depth_draw_opaque, '+(doubleSided?'cull_disabled':'cull_back')+', diffuse_burley, specular_schlick_ggx;']
  if(laid.albedo)lines.push(sampler('albedo','source_color'))
  if(laid.packed)lines.push(sampler('packed','hint_default_white'))
  if(laid.normal)lines.push(sampler('normal','hint_roughness_normal'))
  if(laid.emission)lines.push(sampler('emission','source_color, hint_default_black'))
  // Godot keeps vertex colours in sRGB here, as the standard material is told to read them.
  if(colored)lines.push('void vertex() {','\tCOLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));','}')
  lines.push('void fragment() {','\tvec4 base = '+vec(albedo)+';')
  if(laid.albedo)lines.push('\tbase *= texture(albedo_map, '+placed(laid.albedo)+');')
  if(colored)lines.push('\tbase *= COLOR;')
  lines.push('\tALBEDO = base.rgb;')
  // glTF packs roughness in green and metalness in blue.
  lines.push('\tROUGHNESS = '+literal(roughness)+(laid.packed?' * texture(packed_map, '+placed(laid.packed)+').g':'')+';')
  lines.push('\tMETALLIC = '+literal(metallic)+(laid.packed&&metallic?' * texture(packed_map, '+placed(laid.packed)+').b':'')+';')
  if(laid.normal)lines.push('\tNORMAL_MAP = texture(normal_map, '+placed(laid.normal)+').rgb;','\tNORMAL_MAP_DEPTH = '+literal(normalScale)+';')
  // glTF multiplies the colour by the texture.
  if(glow)lines.push('\tEMISSION = '+vec(glow)+(laid.emission?' * texture(emission_map, '+placed(laid.emission)+').rgb':'')+' * '+literal(strength)+';')
  if(see)lines.push('\tALPHA = base.a;')
  if(see===2)lines.push('\tALPHA_SCISSOR_THRESHOLD = '+literal(cutoff)+';')
  lines.push('}','')
  return lines.join('\n')
}
export async function godotCalls(bytes,{pixels,audio=null,notice='',progress=()=>{}}){
  const {json,accessor,image}=readGlb(bytes),calls=new CallList(),nodeName=unique(),boneName=unique()
  const parents=[],world=[]
  json.nodes.forEach((node,i)=>(node.children||[]).forEach(child=>{parents[child]=i}))
  const global=i=>world[i]??=(parents[i]===undefined?new Matrix4():global(parents[i]).clone()).multiply(localMatrix(json.nodes[i]))

  const root=calls.node('Node3D',nodeName(json.nodes[json.scenes[json.scene||0].nodes[0]]?.name,'Character'))
  if(json.asset.copyright||notice)calls.set(root,'metadata/terms',[json.asset.copyright,notice].filter(Boolean).join('\n\n'))
  // Names are made unique, so a track or a script finds a node by the path that
  // add() returns, from the root, and never by the name that was asked for.
  const places=new Map([[root,'']])
  const add=(parent,type,title,properties)=>{
    const chosen=nodeName(title,type),node=calls.node(type,chosen,properties),place=places.get(parent)+chosen
    places.set(node,place+'/')
    return {node:calls.add(parent,node,root),name:chosen,path:place}
  }
  // One skeleton carries every skinned part.
  const palette=json.skins?.[0]?.joints||[],joints=parentsFirst(palette,parents),bones=new Map(joints.map((node,i)=>[node,i]))
  if(json.skins?.some(skin=>skin.joints.join()!==palette.join()))throw Error('This export has more than one skeleton.')
  const names=joints.map((node,i)=>boneName(json.nodes[node].name,'Bone '+i)),rests=[]
  let skeleton,skin
  if(joints.length){
    const base=joints.filter(node=>!bones.has(parents[node])).map(node=>parents[node]===undefined?new Matrix4():global(parents[node]))[0]
    skeleton=add(root,'Skeleton3D','Skeleton',{transform:transform(base.elements)})
    joints.forEach((node,i)=>{
      const p=new Vector3(),q=new Quaternion(),s=new Vector3(),key='bones/'+i+'/',local=localMatrix(json.nodes[node])
      local.decompose(p,q,s)
      rests.push({position:p.toArray(),rotation:q.toArray(),scale:s.toArray()})
      for(const [name,v] of [['name',names[i]],['parent',bones.get(parents[node])??-1],['rest',transform(local.elements)],['enabled',true],
        ['position',vector3(...p.toArray())],['rotation',quaternion(...q.toArray())],['scale',vector3(...s.toArray())]])calls.set(skeleton.node,key+name,v)
    })
    const {array}=accessor(json.skins[0].inverseBindMatrices)
    // Vertices point at the skin's own order, which finds each bone by name.
    skin=calls.resource('Skin',{bind_count:palette.length})
    palette.forEach((node,i)=>{
      calls.set(skin,'bind/'+i+'/name',stringName(names[bones.get(node)]))
      calls.set(skin,'bind/'+i+'/pose',transform(array.subarray(16*i,16*i+16)))
    })
  }

  const textures=new Map()
  async function texture(index,kind){
    const key=json.textures[index].source+' '+kind
    if(!textures.has(key)){
      await progress('Preparing textures…')
      const {data,width,height}=await pixels(image(index),{opaque:kind!=='cutout'})
      // A two-channel normal keeps X in red, green and blue, and Y in alpha.
      if(kind==='normal')for(let i=0;i<data.length;i+=4){data[i+3]=data[i+1];data[i+1]=data[i+2]=data[i]}
      textures.set(key,calls.resource('PortableCompressedTexture2D',{
        _data:calls.maker('basis_texture',new Uint8Array(data.buffer,data.byteOffset,data.byteLength),width,height,textureKinds[kind]),
        size_override:vector2(width,height)}))
    }
    return textures.get(key)
  }
  const materials=new Map()
  async function material(index,colored){
    if(index===undefined)return null
    const key=index+' '+colored
    if(materials.has(key))return materials.get(key)
    const m=json.materials[index],pbr=m.pbrMetallicRoughness||{},base=pbr.baseColorFactor||[1,1,1,1]
    const see=m.alphaMode==='MASK'?2:m.alphaMode==='BLEND'?1:0
    // glTF factors are linear. Godot reads colours as sRGB.
    const properties={resource_name:m.name||'',albedo_color:color(...base.slice(0,3).map(srgb),base[3]),
      metallic:float(pbr.metallicFactor??1),roughness:float(pbr.roughnessFactor??1)}
    if(m.doubleSided)properties.cull_mode=2
    if(see)properties.transparency=see
    if(see===2)properties.alpha_scissor_threshold=float(m.alphaCutoff??.5)
    // Godot keeps vertex colours in 8 bits. sRGB keeps dark hair smooth.
    if(colored)Object.assign(properties,{vertex_color_use_as_albedo:true,vertex_color_is_srgb:true})
    const glow=m.emissiveFactor||[0,0,0]
    const slots={albedo:pbr.baseColorTexture,packed:pbr.metallicRoughnessTexture,normal:m.normalTexture,emission:glow.some(Boolean)&&m.emissiveTexture}
    const laid=Object.fromEntries(Object.entries(slots).filter(([,slot])=>slot).map(([name,slot])=>[name,layout(slot)]))
    const rows=Object.values(laid)
    const maps={}
    if(slots.albedo)maps.albedo=await texture(slots.albedo.index,see?'cutout':'color')
    if(slots.packed)maps.packed=await texture(slots.packed.index,'data')
    if(slots.normal)maps.normal=await texture(slots.normal.index,'normal')
    if(slots.emission)maps.emission=await texture(slots.emission.index,'color')
    const strength=m.extensions?.KHR_materials_emissive_strength?.emissiveStrength??1
    // A StandardMaterial3D has one scale and one offset for all of its textures, and cannot turn
    // them. A material that lays its textures differently, or turns one, gets a shader of its own.
    if(rows.some(row=>row[4]||row.join()!==rows[0].join())){
      const code=layeredShader({laid,see,cutoff:m.alphaCutoff??.5,doubleSided:!!m.doubleSided,colored,
        albedo:base,metallic:pbr.metallicFactor??1,roughness:pbr.roughnessFactor??1,
        normalScale:m.normalTexture?.scale??1,glow:glow.some(Boolean)?glow:null,strength})
      const shaded=calls.resource('ShaderMaterial',{resource_name:m.name||'',shader:calls.resource('Shader',{code})})
      for(const [name,map] of Object.entries(maps))calls.set(shaded,'shader_parameter/'+name+'_map',map)
      materials.set(key,shaded)
      return shaded
    }
    const [across=1,down=1,right=0,below=0]=rows[0]||[]
    if(across!==1||down!==1)properties.uv1_scale=vector3(across,down,1)
    if(right||below)properties.uv1_offset=vector3(right,below,0)
    if(maps.albedo)properties.albedo_texture=maps.albedo
    if(maps.packed){
      Object.assign(properties,{roughness_texture:maps.packed,roughness_texture_channel:1})
      if(properties.metallic.value)Object.assign(properties,{metallic_texture:maps.packed,metallic_texture_channel:2})
    }
    if(maps.normal)Object.assign(properties,{normal_enabled:true,normal_scale:float(m.normalTexture.scale??1),normal_texture:maps.normal})
    if(glow.some(Boolean)){
      Object.assign(properties,{emission_enabled:true,emission:color(...glow.map(srgb),1),emission_energy_multiplier:float(strength)})
      // glTF multiplies the colour by the texture. Godot adds them unless told.
      if(maps.emission)Object.assign(properties,{emission_operator:1,emission_texture:maps.emission})
    }
    materials.set(key,calls.resource('StandardMaterial3D',properties))
    return materials.get(key)
  }

  const faces=new Map() // glTF node -> the mesh instance that owns its shapes
  async function surface(p,from,targets,skinned,title){
    const {index:used,take}=compact(from)
    const read=(key,width)=>p.attributes[key]===undefined?null:take(accessor(p.attributes[key]).array,width)
    const position=read('POSITION',3),normal=read('NORMAL',3),uv=read('TEXCOORD_0',2)
    if(!normal)throw Error('“'+title+'” has no normals.')
    const arrays=Array(13).fill(null)
    arrays[0]=vectors3(position);arrays[1]=vectors3(normal)
    if(uv){
      arrays[4]=vectors2(uv)
      if(p.material!==undefined&&json.materials[p.material].normalTexture)
        arrays[2]=read('TANGENT',4)??tangents({position,normal,uv,index:used})
    }
    const paint=p.attributes.COLOR_0
    if(paint!==undefined){
      const {array,width}=accessor(paint),picked=take(array,width),out=new Float32Array(4*picked.length/width)
      for(let i=0;i<out.length/4;i++){
        for(let j=0;j<3;j++)out[4*i+j]=srgb(picked[i*width+j])
        out[4*i+3]=width===4?picked[i*width+3]:1
      }
      arrays[3]=colors(out)
    }
    let flags=0
    if(skinned){
      const sets=[]
      for(let k=0;p.attributes['JOINTS_'+k]!==undefined;k++)sets.push({joints:read('JOINTS_'+k,4),weights:read('WEIGHTS_'+k,4)})
      const {bones:ids,weights,width}=influences(sets)
      arrays[10]=ids;arrays[11]=weights
      if(width===8)flags=eightWeights
    }
    // Front faces wind the other way in Godot.
    const index=new Int32Array(used.length)
    for(let i=0;i<used.length;i+=3){index[i]=used[i];index[i+1]=used[i+2];index[i+2]=used[i+1]}
    arrays[12]=index
    const moved=targets.map(target=>{
      const place=take(target.position,3),turned=target.normal?take(target.normal,3):new Float32Array(normal.length)
      for(let i=0;i<place.length;i++){place[i]+=position[i];turned[i]+=normal[i]}
      for(let i=0;i<turned.length;i+=3){
        const l=Math.hypot(turned[i],turned[i+1],turned[i+2])||1
        turned[i]/=l;turned[i+1]/=l;turned[i+2]/=l
      }
      return [vectors3(place),vectors3(turned),arrays[2]]
    })
    return calls.maker('mesh_surface',arrays,moved,await material(p.material,paint!==undefined),flags)
  }
  function instance(node,title,surfaces,shapes){
    const skinned=json.nodes[node].skin!==undefined
    const properties={mesh:calls.resource('ArrayMesh',{resource_name:title,
      ...shapes.length?{_blend_shape_names:strings(shapes),blend_shape_mode:0}:{},_surfaces:calls.array(surfaces)})}
    if(skinned)return add(skeleton.node,'MeshInstance3D',title,{...properties,skin,skeleton:path('..')})
    let joint=parents[node]
    while(joint!==undefined&&!bones.has(joint))joint=parents[joint]
    if(joint===undefined)return add(root,'MeshInstance3D',title,{...properties,transform:transform(global(node).elements)})
    const at=add(skeleton.node,'BoneAttachment3D',title+' holder',{bone_name:names[bones.get(joint)],bone_idx:bones.get(joint)})
    const local=global(joint).clone().invert().multiply(global(node))
    return add(at.node,'MeshInstance3D',title,{...properties,transform:transform(local.elements)})
  }
  async function mesh(node){
    const {mesh:id,skin:skinned,name:label}=json.nodes[node],source=json.meshes[id],title=label||source.name||'Part'
    const shapes=source.primitives[0].targets?.map((_,i)=>source.extras?.targetNames?.[i]||'Shape '+(i+1))||[]
    const moving=[],still=[]
    for(const p of source.primitives){
      if((p.mode??4)!==4)throw Error('“'+title+'” is not made of triangles.')
      const from=p.indices===undefined?Uint32Array.from({length:json.accessors[p.attributes.POSITION].count},(_,i)=>i):accessor(p.indices).array
      if(!from.length)continue
      const targets=(p.targets||[]).map(target=>({position:accessor(target.POSITION).array,
        normal:target.NORMAL===undefined?null:accessor(target.NORMAL).array}))
      const parts=shapes.length?splitMoved(from,targets.map(target=>({array:target.position}))):{moved:[],still:from}
      if(parts.moved.length)moving.push(await surface(p,parts.moved,targets,skinned!==undefined,title))
      if(parts.still.length)still.push(await surface(p,parts.still,[],skinned!==undefined,title))
    }
    if(still.length)instance(node,title,still,[])
    if(moving.length)faces.set(node,{shapes,path:instance(node,still.length?title+' face':title,moving,shapes).path})
  }
  for(const [i,node] of json.nodes.entries())if(node.mesh!==undefined)await mesh(i)

  const live=[...faces.values()].find(face=>face.shapes.some(shape=>unifiedExpressions.includes(shape)))
  // Idle until a headset sends face data.
  if(live)add(root,'XRFaceModifier3D','LiveFace',{target:path('../'+live.path)})

  const motion=json.animations?.[0]
  if(motion||audio){
    await progress('Writing the performance…')
    const perform=[],rest=[]
    const track=(type,target,keys)=>({type,target,keys})
    let length=audio?.duration||0
    for(const {sampler:id,target} of motion?.channels||[]){
      const sampler=motion.samplers[id],times=accessor(sampler.input).array,values=accessor(sampler.output).array
      if(sampler.interpolation==='CUBICSPLINE')throw Error('Smooth animation curves are not supported.')
      length=Math.max(length,times.at(-1))
      const pack=(width,pick)=>{
        const keys=new Float32Array(times.length*(width+2))
        times.forEach((t,i)=>{keys[i*(width+2)]=t;keys[i*(width+2)+1]=1;for(let j=0;j<width;j++)keys[i*(width+2)+2+j]=pick(i,j)})
        return keys
      }
      if(target.path==='weights'){
        const face=faces.get(target.node),n=face.shapes.length
        face.shapes.forEach((shape,j)=>{
          if(!times.some((_,i)=>Math.abs(values[i*n+j])>1e-5))return
          perform.push(track('blend_shape',face.path+':'+shape,pack(1,i=>values[i*n+j])))
          rest.push(track('blend_shape',face.path+':'+shape,Float32Array.of(0,1,0)))
        })
        continue
      }
      const bone=bones.get(target.node)
      if(bone===undefined)throw Error('This export moves a part that is not a bone.')
      const [type,width,key]={translation:['position_3d',3,'position'],rotation:['rotation_3d',4,'rotation'],scale:['scale_3d',3,'scale']}[target.path]
      perform.push(track(type,skeleton.path+':'+names[bone],pack(width,(i,j)=>values[i*width+j])))
      rest.push(track(type,skeleton.path+':'+names[bone],Float32Array.of(0,1,...rests[bone][key])))
    }
    const animation=(tracks,seconds,loop)=>{
      const clip=calls.resource('Animation',{length:float(seconds),loop_mode:loop?1:0})
      tracks.forEach(({type,target,keys,extra},i)=>{
        for(const [key,v] of [['type',type],['imported',false],['enabled',true],['path',path(target)],['interp',makima],['loop_wrap',true],['keys',keys],
          ...Object.entries(extra||{})])calls.set(clip,'tracks/'+i+'/'+key,v)
      })
      return clip
    }
    if(audio){
      const stream=calls.resource(audio.type,audio.properties)
      const clip=calls.dictionary([['end_offset',float(0)],['start_offset',float(0)],['stream',stream]])
      perform.push(track('audio',add(root,'AudioStreamPlayer','Voice',{stream}).path,calls.dictionary([['clips',calls.array([clip])],['times',Float32Array.of(0)]])))
      perform.at(-1).extra={use_blend:true}
    }
    const library=calls.resource('AnimationLibrary',{_data:calls.dictionary([
      [stringName('perform'),animation(perform,Math.max(length,.01),false)],[stringName('rest'),animation(rest,1,true)]])})
    const player=add(root,'AnimationPlayer','Player',{'libraries/':library})
    const state=clip=>calls.resource('AnimationNodeAnimation',{animation:stringName(clip)})
    const go=(expression,fade)=>calls.resource('AnimationNodeStateMachineTransition',{xfade_time:float(fade),advance_mode:2,
      ...expression?{advance_expression:expression}:{}})
    const machine=calls.resource('AnimationNodeStateMachine',{
      'states/Start/position':vector2(0,100),
      'states/rest/node':state('rest'),'states/rest/position':vector2(200,100),
      'states/perform/node':state('perform'),'states/perform/position':vector2(400,100),
      transitions:calls.array(['Start','rest',go('',0),'rest','perform',go('performing',0),'perform','rest',go('not performing',.2)])})
    const tree=add(root,'AnimationTree','Tree',{root_node:path('..'),tree_root:machine,advance_expression_base_node:path('..'),anim_player:path('../'+player.path)})
    calls.set(root,'script',calls.resource('GDScript',{'script/source':behaviour(tree.path)}))
  }
  return calls.finish(root)
}
