// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import test from 'node:test'
import assert from 'node:assert/strict'
import {writeGlb} from '../../src/rig/sparse.js'
import {compact,godotCalls,influences,layeredShader,parentsFirst,splitMoved,tangents} from '../../src/godot/scene.js'
import {readGlb} from '../../src/godot/glb.js'
import {isMp3,readPcm16,pcm16,godotAudio} from '../../src/godot/audio.js'

// Read a call list back. Values stay as bytes.
async function read(blob){
  const list=new Uint8Array(await blob.arrayBuffer())
  const view=new DataView(list.buffer,list.byteOffset,list.byteLength),calls=[]
  let at=16
  const u32=()=>{const v=view.getUint32(at,true);at+=4;return v}
  const text=()=>{const n=u32(),s=new TextDecoder().decode(list.subarray(at,at+n));at+=Math.ceil(n/4)*4;return s}
  while(at<list.length){
    const op=u32()
    if(op===17){const reg=u32(),n=u32();calls.push({op:'value',reg,bytes:list.slice(at,at+n)});at+=Math.ceil(n/4)*4}
    else if(op===32){const reg=u32(),kind=u32();calls.push({op:kind?'resource':'node',reg,type:text()})}
    else if(op===46){const object=u32(),key=text();calls.push({op:'set',object,key,reg:u32()})}
    else if(op===1){const reg=u32(),object=u32(),method=text(),args=[];for(let n=u32();n--;)args.push(u32());calls.push({op:'call',reg,object,method,args})}
    else throw Error('Unknown instruction '+op)
  }
  assert.equal(view.getUint32(8,true),calls.length,'the header counts every call')
  return calls
}
// Two bones, the child listed first; one triangle that a shape moves and one
// that it does not; nine influences; a see-through material with colours.
function character({alphaMode='MASK',material={},root='Skeleton'}={}){
  const parts=[],views=[],accessors=[]
  let size=0
  const put=(array,type,componentType,count)=>{
    const bytes=new Uint8Array(array.buffer)
    views.push({buffer:0,byteOffset:size,byteLength:bytes.length});parts.push([bytes,size]);size+=Math.ceil(bytes.length/4)*4
    return accessors.push({bufferView:views.length-1,componentType,count,type})-1
  }
  const f=(type,count,...v)=>put(Float32Array.from(v.flat()),type,5126,count)
  const rep=(n,v)=>Array(n).fill(v).flat()
  const identity=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1]
  const attributes={POSITION:f('VEC3',6,[0,0,0,1,0,0,0,1,0,0,0,1,1,0,1,0,1,1]),NORMAL:f('VEC3',6,rep(6,[0,0,1])),TEXCOORD_0:f('VEC2',6,[0,0,1,0,0,1,0,0,1,0,0,1]),
    COLOR_0:f('VEC3',6,rep(6,[.0144,.2,1])),JOINTS_0:put(new Uint16Array(24),'VEC4',5123,6),WEIGHTS_0:f('VEC4',6,rep(6,[1,0,0,0]))}
  const json={asset:{version:'2.0',copyright:'Terms travel with the file.'},scene:0,scenes:[{nodes:[0,3]}],
    nodes:[{name:root,children:[2]},{name:'child:bone',translation:[0,1,0]},{name:'parent',children:[1]},{name:'Body',mesh:0,skin:0}],
    skins:[{joints:[1,2],inverseBindMatrices:f('MAT4',2,rep(2,identity))}],
    meshes:[{extras:{targetNames:['JawOpen']},primitives:[{attributes,indices:put(Uint16Array.of(0,1,2,3,4,5),'SCALAR',5123,6),material:0,
      targets:[{POSITION:f('VEC3',6,[0,0,0,0,0,0,0,.1,0,...rep(3,[0,0,0])])}]}]}],
    materials:[{alphaMode,alphaCutoff:.36,pbrMetallicRoughness:{baseColorTexture:{index:0}},...material}],textures:[{source:0}],images:[{bufferView:0,mimeType:'image/png'}],
    animations:[{samplers:[{input:f('SCALAR',2,[0,1]),output:f('SCALAR',2,[0,1])},{input:0,output:f('VEC4',2,rep(2,[0,0,0,1]))}],
      channels:[{sampler:0,target:{node:3,path:'weights'}},{sampler:1,target:{node:1,path:'rotation'}}]}],accessors,bufferViews:views}
  json.animations[0].samplers[1].input=json.animations[0].samplers[0].input
  json.buffers=[{byteLength:size}]
  const bin=new Uint8Array(size)
  for(const [bytes,start] of parts)bin.set(bytes,start)
  return writeGlb(json,bin)
}
const pixels=async()=>({data:new Uint8ClampedArray(64).fill(200),width:4,height:4})
const text=call=>new TextDecoder().decode(call.bytes)
const floats=call=>[...new Float32Array(call.bytes.buffer,4)]
// What each property of the one material was set to.
function materialSets(calls){
  const values=new Map(calls.filter(c=>c.op==='value').map(c=>[c.reg,c])),made=calls.filter(c=>c.type==='StandardMaterial3D')
  assert.equal(made.length,1)
  return {values,sets:new Map(calls.filter(c=>c.op==='set'&&c.object===made[0].reg).map(c=>[c.key,c.reg]))}
}

test('a character with a voice becomes one scene of Godot calls',async()=>{
  const audio={type:'AudioStreamMP3',properties:{data:Uint8Array.of(1,2,3)},duration:1}
  const calls=await read(await godotCalls(character(),{pixels,audio,notice:'Hair terms.'}))
  const types=calls.filter(c=>c.op==='node').map(c=>c.type)
  assert.deepEqual(types.toSorted(),['AnimationPlayer','AnimationTree','AudioStreamPlayer','MeshInstance3D','MeshInstance3D','Node3D','Skeleton3D','XRFaceModifier3D'])
  const values=new Map(calls.filter(c=>c.op==='value').map(c=>[c.reg,c]))
  const sets=key=>calls.filter(c=>c.op==='set'&&c.key===key).map(c=>text(values.get(c.reg)))
  assert.match(sets('bones/0/name')[0],/parent/,'the parent bone comes first')
  assert.match(sets('bones/1/name')[0],/child_bone/,'a colon is not allowed in a bone name')
  assert.match(sets('bind/0/name')[0],/child_bone/,'the skin keeps the order its vertices use')
  assert.match(sets('metadata/terms')[0],/Terms travel with the file\.\n\nHair terms\./)
  const player=calls.find(c=>c.type==='AudioStreamPlayer'),recording=calls.find(c=>c.type==='AudioStreamMP3')
  assert.equal(calls.find(c=>c.object===player.reg&&c.key==='stream')?.reg,recording.reg,'the sound player shows the recording')
  assert.match(sets('advance_expression').join(),/performing.*not performing/)
  assert.match(sets('script/source')[0],/^.{8}extends Node\n/s)
  assert.ok(sets('tracks/0/path').some(v=>v.includes('JawOpen')))
  const clips=calls.filter(c=>c.type==='Animation')
  assert.equal(clips.length,2,'one clip performs and one rests')
  for(const clip of clips){
    const own=calls.filter(c=>c.op==='set'&&c.object===clip.reg),tracks=own.filter(c=>/^tracks\/\d+\/type$/.test(c.key))
    assert.ok(tracks.length>1)
    for(const {key} of tracks){
      const [mode,...more]=own.filter(c=>c.key===key.replace('type','interp'))
      assert.deepEqual([...values.get(mode.reg).bytes],[2,0,0,0,5,0,0,0],'every track is INTERPOLATION_MAKIMA')
      assert.equal(more.length,0)
    }
  }
  const surfaces=calls.filter(c=>c.method==='mesh_surface')
  assert.equal(surfaces.length,2,'the still triangle is split from the moving one')
  assert.equal(calls.filter(c=>c.op==='set'&&c.key==='_blend_shape_names').length,1)
  assert.equal(calls.filter(c=>c.op==='set'&&c.key==='alpha_scissor_threshold').length,1)
  const texture=calls.find(c=>c.method==='basis_texture')
  assert.equal(values.get(texture.args[3]).bytes[4],3,'a cut-out texture keeps its alpha')
  const last=calls.at(-1)
  assert.deepEqual([last.object,last.method],[0,'pack'])
})
test('an opaque material uses an opaque texture and no cut-out',async()=>{
  const calls=await read(await godotCalls(character({alphaMode:'OPAQUE'}),{pixels}))
  const values=new Map(calls.filter(c=>c.op==='value').map(c=>[c.reg,c]))
  assert.equal(values.get(calls.find(c=>c.method==='basis_texture').args[3]).bytes[4],0)
  assert.ok(!calls.some(c=>c.key==='alpha_scissor_threshold'||c.type==='AudioStreamPlayer'))
})
test('blended hair keeps its coverage and is not cut out',async()=>{
  const calls=await read(await godotCalls(character({alphaMode:'BLEND'}),{pixels}))
  const values=new Map(calls.filter(c=>c.op==='value').map(c=>[c.reg,c]))
  assert.equal(values.get(calls.find(c=>c.method==='basis_texture').args[3]).bytes[4],3)
  assert.deepEqual(calls.filter(c=>c.key==='transparency').map(c=>values.get(c.reg).bytes[4]),[1])
  assert.ok(!calls.some(c=>c.key==='alpha_scissor_threshold'))
})
test('a material that glows keeps its emission colour, texture and strength',async()=>{
  const glow={emissiveFactor:[1,0,0],emissiveTexture:{index:0},extensions:{KHR_materials_emissive_strength:{emissiveStrength:2}}}
  const calls=await read(await godotCalls(character({alphaMode:'OPAQUE',material:glow}),{pixels}))
  const {values,sets}=materialSets(calls)
  assert.deepEqual([...values.get(sets.get('emission_enabled'))?.bytes??[]],[1,0,0,0,1,0,0,0])
  assert.deepEqual(floats(values.get(sets.get('emission'))),[1,0,0,1])
  assert.deepEqual(floats(values.get(sets.get('emission_energy_multiplier'))),[2])
  assert.equal(calls.find(c=>c.reg===sets.get('emission_texture'))?.type,'PortableCompressedTexture2D')
  assert.deepEqual([...values.get(sets.get('emission_operator')).bytes],[2,0,0,0,1,0,0,0],'glTF multiplies the colour by the texture')
  const dark=materialSets(await read(await godotCalls(character({alphaMode:'OPAQUE'}),{pixels}))).sets
  assert.ok(![...dark.keys()].some(key=>key.startsWith('emission')),'a material that does not glow stays dark')
})
test('a fabric that repeats keeps its tiling, in the standard material when it can hold it and in a shader when not',async()=>{
  const tiled=(scale,more={})=>({index:0,extensions:{KHR_texture_transform:{scale,...more}}})
  const weave=(color,normal)=>godotCalls(character({alphaMode:'OPAQUE',material:{name:'Weave',pbrMetallicRoughness:{baseColorTexture:color},normalTexture:normal}}),{pixels})
  const {values,sets}=materialSets(await read(await weave(tiled([75,91.5],{offset:[.25,.5]}),tiled([75,91.5],{offset:[.25,.5]}))))
  assert.deepEqual(floats(values.get(sets.get('uv1_scale'))),[75,91.5,1])
  assert.deepEqual(floats(values.get(sets.get('uv1_offset'))),[.25,.5,0])
  const plain=materialSets(await read(await weave({index:0},{index:0}))).sets
  assert.ok(!plain.has('uv1_scale')&&!plain.has('uv1_offset'),'a texture laid once needs no tiling')
  // A Godot material has one scale and one offset for all of its textures, and cannot turn them.
  const shaded=async(color,normal)=>{
    const calls=await read(await weave(color,normal))
    assert.ok(!calls.some(c=>c.op==='resource'&&c.type==='StandardMaterial3D'),'no standard material stretches the fabric')
    const material=calls.find(c=>c.op==='resource'&&c.type==='ShaderMaterial'),shader=calls.find(c=>c.op==='resource'&&c.type==='Shader')
    assert.equal(calls.find(c=>c.op==='set'&&c.object===material.reg&&c.key==='shader').reg,shader.reg)
    const code=calls.find(c=>c.op==='value'&&c.reg===calls.find(c=>c.op==='set'&&c.object===shader.reg&&c.key==='code').reg)
    // The exporter refuses a call it does not know, set_shader_parameter among them, and takes the property.
    assert.ok(!calls.some(c=>c.object===material.reg&&c.op==='call'),'a shader material is set by properties')
    const named=calls.filter(c=>c.op==='set'&&c.object===material.reg&&c.key.startsWith('shader_parameter/')).map(c=>c.key.slice(17))
    return {code:new TextDecoder().decode(code.bytes.subarray(8)).replace(/\0+$/,''),named}
  }
  const two=await shaded(tiled([4,4]),tiled([75,91.5],{offset:[.25,.5]}))
  assert.ok(two.code.includes('texture(albedo_map, vec2(4.0*UV.x+0.0*UV.y+0.0,0.0*UV.x+4.0*UV.y+0.0))'),two.code)
  assert.ok(two.code.includes('texture(normal_map, vec2(75.0*UV.x+0.0*UV.y+0.25,0.0*UV.x+91.5*UV.y+0.5))'),two.code)
  assert.deepEqual(two.named.sort(),['albedo_map','normal_map'])
  const one=await shaded(tiled([75,75]),{index:0})
  assert.ok(one.code.includes('texture(normal_map, vec2(1.0*UV.x+0.0*UV.y+0.0,0.0*UV.x+1.0*UV.y+0.0))'),one.code)
  // A quarter turn, as three.js lays it: across takes what was down.
  const turned=await shaded(tiled([2,3],{rotation:Math.PI/2}),tiled([2,3],{rotation:Math.PI/2}))
  assert.ok(turned.code.includes('texture(albedo_map, vec2(0.0*UV.x+2.0*UV.y+0.0,-3.0*UV.x+0.0*UV.y+0.0))'),turned.code)
})
test('the shader of a material says all that the standard material would',()=>{
  const code=layeredShader({laid:{albedo:[1,1,0,0,0],packed:[2,2,0,0,0],normal:[3,3,0,0,0],emission:[1,1,0,0,0]},see:2,cutoff:.3,doubleSided:true,colored:true,
    albedo:[.5,.5,.5,1],metallic:1,roughness:.8,normalScale:2,glow:[1,0,0],strength:4})
  for(const part of ['cull_disabled','COLOR.rgb = mix(pow(','base *= COLOR;','ROUGHNESS = 0.8 * texture(packed_map,','.g;','METALLIC = 1.0 * texture(packed_map,','.b;',
    'NORMAL_MAP_DEPTH = 2.0;','EMISSION = vec3(1.0,0.0,0.0) * texture(emission_map,',' * 4.0;','ALPHA = base.a;','ALPHA_SCISSOR_THRESHOLD = 0.3;'])assert.ok(code.includes(part),part+'\n'+code)
  const bare=layeredShader({laid:{albedo:[1,1,0,0,.1]}})
  for(const part of ['cull_back','ROUGHNESS = 1.0;','METALLIC = 1.0;'])assert.ok(bare.includes(part),part)
  for(const part of ['ALPHA','EMISSION','NORMAL_MAP','void vertex'])assert.ok(!bare.includes(part),part)
})
// The root takes the recording's name, and "Voice" is the name of a file that has none.
test('a recording named like one of the scene\'s own nodes keeps its tracks, its face and its script',async()=>{
  const audio={type:'AudioStreamMP3',properties:{data:Uint8Array.of(1,2,3)},duration:1}
  for(const root of ['Voice','Skeleton','Tree','Player','LiveFace','Body']){
    const calls=await read(await godotCalls(character({root}),{pixels,audio}))
    const values=new Map(calls.filter(c=>c.op==='value').map(c=>[c.reg,c]))
    const words=(bytes,at,count)=>{
      const view=new DataView(bytes.buffer),out=[]
      for(;count--;at+=4+Math.ceil(view.getUint32(at,true)/4)*4)out.push(new TextDecoder().decode(bytes.subarray(at+4,at+4+view.getUint32(at,true))))
      return out
    }
    const string=reg=>words(values.get(reg).bytes,4,1)[0]
    // A NodePath is its count of names, its count of subnames, a flag, then each name.
    const steps=reg=>{const {bytes}=values.get(reg),view=new DataView(bytes.buffer);return words(bytes,16,view.getUint32(4,true)&0x7fffffff)}
    const nodes=new Map(calls.filter(c=>c.op==='node').map(c=>[c.reg,{type:c.type,children:new Map()}]))
    for(const c of calls)if(c.op==='set'&&c.key==='name'&&nodes.has(c.object))nodes.get(c.object).name=string(c.reg)
    for(const c of calls)if(c.method==='add_child'){const child=nodes.get(c.args[0]);nodes.get(c.object).children.set(child.name,child)}
    const top=[...nodes.values()].find(node=>node.type==='Node3D')
    assert.equal(top.name,root)
    const found=names=>names.reduce((node,step)=>step==='..'?top:node?.children.get(step),top)?.type
    const sets=key=>calls.filter(c=>c.op==='set'&&key.test(c.key))
    const kinds={audio:'AudioStreamPlayer',rotation_3d:'Skeleton3D',blend_shape:'MeshInstance3D'}
    const tracks=sets(/^tracks\/\d+\/type$/)
    assert.equal(tracks.length,5,'two clips move the jaw and the bone, and one plays the voice')
    for(const track of tracks){
      const target=calls.find(c=>c.op==='set'&&c.object===track.object&&c.key===track.key.replace('type','path'))
      assert.equal(found(steps(target.reg)),kinds[string(track.reg)],root+': the '+string(track.reg)+' track finds its node')
    }
    assert.equal(found(steps(sets(/^target$/)[0].reg)),'MeshInstance3D',root+': live face data finds the face')
    assert.equal(found(steps(sets(/^anim_player$/)[0].reg)),'AnimationPlayer')
    const tree=string(sets(/^script\/source$/)[0].reg).match(/get_node\((".*")\)\.animation_finished/)
    assert.equal(found(JSON.parse(tree[1]).split('/')),'AnimationTree',root+': the script finds its tree')
  }
})
test('influences keep the strongest eight and still add up to one',()=>{
  const set=(first,...w)=>({joints:Uint16Array.of(first,first+1,first+2,first+3),weights:Float32Array.from(w)})
  const {bones,weights,width}=influences([set(0,.05,.2,.1,.1),set(4,.1,.1,.1,.1),set(8,.15,0,0,0)])
  assert.equal(width,8)
  assert.equal(bones[0],1);assert.equal(bones[1],8)
  assert.ok(!bones.includes(0),'the weakest is dropped')
  assert.ok(Math.abs(weights.reduce((a,b)=>a+b)-1)<1e-6)
})
test('helpers keep order, seams and handedness',()=>{
  assert.deepEqual(parentsFirst([5,3,4],{5:3,4:5,3:0}),[3,5,4])
  assert.deepEqual(splitMoved([0,1,2,3,4,5],[{array:Float32Array.of(0,0,0,0,0,0,0,2e-4,0,...Array(6).fill(0),9e-5,0,0)}]),{moved:[0,1,2],still:[3,4,5]})
  const {index,take}=compact([7,2,7])
  assert.deepEqual([...index],[0,1,0]);assert.deepEqual([...take(Float32Array.from({length:8},(_,i)=>i),1)],[7,2])
  const flat={position:Float32Array.of(0,0,0,1,0,0,0,1,0),normal:Float32Array.of(0,0,1,0,0,1,0,0,1),index:[0,1,2]}
  assert.deepEqual([...tangents({...flat,uv:Float32Array.of(0,1,1,1,0,0)})].slice(0,4),[1,0,0,1],'V runs down in glTF')
  assert.deepEqual([...tangents({...flat,uv:Float32Array.of(1,1,0,1,1,0)})].slice(0,4),[-1,0,0,-1],'a mirrored chart flips the sign')
})
test('sparse and normalized accessors read as plain numbers',()=>{
  const bin=new Uint8Array(24);new Uint16Array(bin.buffer,0,1)[0]=1;new Float32Array(bin.buffer,4,3).set([1,2,3]);bin.set([255,0,51,0],16)
  const {accessor}=readGlb(writeGlb({asset:{version:'2.0'},buffers:[{byteLength:24}],bufferViews:[{buffer:0,byteLength:2},{buffer:0,byteOffset:4,byteLength:12},{buffer:0,byteOffset:16,byteLength:4}],
    accessors:[{componentType:5126,count:2,type:'VEC3',sparse:{count:1,indices:{bufferView:0,componentType:5123},values:{bufferView:1}}},{bufferView:2,componentType:5121,count:1,type:'VEC4',normalized:true}]},bin))
  assert.deepEqual([...accessor(0).array],[0,0,0,1,2,3])
  assert.deepEqual([...accessor(1).array].map(v=>+v.toFixed(3)),[1,0,.2,0])
})
test('MP3 and 16-bit WAV keep their own samples, other audio is decoded',async()=>{
  const mp3=Uint8Array.of(0xff,0xfb,0x90,0,0,0,0,0,0,0),tagged=Uint8Array.of(0x49,0x44,0x33,4,0,0,0,0,0,2,0,0,0xff,0xfb)
  assert.ok(isMp3(mp3)&&isMp3(tagged));assert.ok(!isMp3(Uint8Array.of(0xff,0xf1,0,0,0,0,0,0,0,0)),'AAC frames look similar')
  assert.equal((await godotAudio(mp3)).properties.data,mp3)
  const samples=pcm16([Float32Array.of(0,.5,-1),Float32Array.of(1,-.5,0)]),wav=new Uint8Array(44+samples.length),v=new DataView(wav.buffer)
  const tag=(at,s)=>[...s].forEach((c,i)=>{wav[at+i]=c.charCodeAt(0)})
  tag(0,'RIFF');tag(8,'WAVEfmt ');v.setUint32(16,16,true);v.setUint16(20,1,true);v.setUint16(22,2,true);v.setUint32(24,44100,true);v.setUint16(34,16,true);tag(36,'data');v.setUint32(40,samples.length,true);wav.set(samples,44)
  assert.deepEqual(readPcm16(wav).data,samples)
  const {type,properties}=await godotAudio(wav,()=>assert.fail('decoded'))
  assert.deepEqual([type,properties.mix_rate,properties.stereo,properties.format],['AudioStreamWAV',44100,true,1])
  v.setUint16(34,24,true)
  assert.equal((await godotAudio(wav,async()=>({rate:48000,channels:1,data:samples}))).properties.mix_rate,48000,'24-bit audio is decoded')
})
