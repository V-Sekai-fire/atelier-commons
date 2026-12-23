// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import * as T from 'three'
import {fabricGLSL} from './fabric.js'

// Pack the two UDIMs side by side. Rendering in UV space keeps the procedural
// face, cloth cuts, pigment and tailoring seams attached after skinning.
export function expandAttribute(src,ids){
  const count=src.itemSize
  const out=new src.array.constructor(ids.length*count)
  for(let i=0,d=0;i<ids.length;i++){
    const s=ids[i]*count
    for(let j=0;j<count;j++)out[d++]=src.array[s+j]
  }
  return new T.BufferAttribute(out,count,src.normalized)
}
// MetaHuman bodies store welded points, which the texture seams expand here.
// MHR bodies already store one row for each exported vertex.
export const exportRows=({baseIndex,vertexCount})=>
  vertexCount===baseIndex.length?Uint32Array.from(baseIndex,(_,i)=>i):baseIndex
export function exportGeometry(figure){
  const {body:b,geometry:g}=figure
  const out=new T.BufferGeometry(),map=exportRows(b)
  out.setIndex(new T.BufferAttribute(b.indices.slice(),1))
  out.setAttribute('position',expandAttribute(g.attributes.position,map))
  out.setAttribute('normal',expandAttribute(figure.exportNormals(),map))
  const uv=Float32Array.from(b.uv)
  if(b.engine==='epic')for(let i=0;i<uv.length;i+=2)uv[i]*=.5
  out.setAttribute('uv',new T.BufferAttribute(uv,2))
  return out
}
// Grow each chart through empty texels only, simultaneously on all channels.
// A queue avoids rescanning millions of texels for each level of padding.
export function dilate(layers,w,h,levels){
  const n=w*h,src=new Uint32Array(layers[0].buffer)
  const arrays=layers.map(a=>new Uint32Array(a.buffer))
  const queue=new Int32Array(n)
  let head=0,tail=0
  for(let i=0;i<n;i++){
    if(!src[i])continue
    if(i>=w&&!src[i-w]||i<n-w&&!src[i+w]||i%w!==0&&!src[i-1]||i%w<w-1&&!src[i+1])queue[tail++]=i
  }
  function copy(i,j){
    if(src[j])return
    for(const a of arrays)a[j]=a[i]
    queue[tail++]=j
  }
  for(let iter=0;iter<levels&&head<tail;iter++){
    const end=tail
    while(head<end){
      const i=queue[head++]
      if(i>=w)copy(i,i-w)
      if(i<n-w)copy(i,i+w)
      if(i%w)copy(i,i-1)
      if(i%w<w-1)copy(i,i+1)
    }
  }
}
function materialMap(pixels,w,h,name,srgb=false){
  const tex=new T.DataTexture(pixels,w,h)
  tex.name=name
  tex.colorSpace=srgb?T.SRGBColorSpace:T.NoColorSpace
  tex.magFilter=T.LinearFilter;tex.minFilter=T.LinearMipMapLinearFilter
  tex.generateMipmaps=true;tex.needsUpdate=true
  return tex
}
function bakeMesh(stage,geometry,tile){
  const {figure}=stage,{surface,body}=figure
  const mode=stage.look.shade,single=tile!==null
  const tiles=body.engine==='epic'?2:1
  const uvMesh=geometry.clone()
  const rows=exportRows(body)
  for(const [key,attr] of Object.entries(surface.attributes))uvMesh.setAttribute(key,expandAttribute(attr,rows))
  const uniforms={...surface.uniforms,bakeOutput:{value:0},separateMaps:{value:single},bakeTile:{value:new T.Vector2(single?tiles:1,tile??0)},clayMode:{value:mode==='clay'?1:0}}
  const mat=new T.ShaderMaterial({
    uniforms,depthTest:false,depthWrite:false,side:T.DoubleSide,
    vertexShader:surface.attrs+`
      uniform vec2 bakeTile;
      varying vec3 surfaceP;
      varying vec3 surfaceN;
      void main(){
        `+surface.assign+`
        surfaceP=position;
        surfaceN=normal;
        gl_Position=vec4(2.*vec2(uv.x*bakeTile.x-bakeTile.y,uv.y)-1.,0.,1.);
      }`,
    fragmentShader:'#include <common>\n'+fabricGLSL+`
      varying vec3 surfaceP;
      varying vec3 surfaceN;
      uniform int bakeOutput;
      uniform bool separateMaps;
      void main(){
        // A combined atlas keeps its ordinary AO since it has no live lighting pass.
        SurfaceInfo s=surfaceAt(.82,0.);
        if(bakeOutput==0){
          gl_FragColor=sRGBTransferOETF(vec4(max(separateMaps?s.baseColor:s.albedo,vec3(0.)),1.));
        }else if(bakeOutput==1){
          float r=mix(s.skinRough,.77,s.cloth)-s.stocking*.117+s.micro*.16;
          gl_FragColor=vec4(1.,clamp(mix(r,.63,clayMode),.1,1.),s.paint.metal*(1.-s.cloth)*(1.-s.stocking)*(1.-clayMode),1.);
        }else if(bakeOutput==3){
          gl_FragColor=vec4(s.occlusion,s.cavity,max(s.cloth,s.stocking),1.);
        }else{
          // dFdx and dFdy now span the atlas U/V axes. Convert the physical
          // gradient to the orthonormal tangent space used by glTF viewers.
          vec3 dx=dFdx(surfaceP),dy=dFdy(surfaceP),n=normalize(surfaceN);
          vec3 t=normalize(dx-n*dot(dx,n));
          vec3 b=normalize(cross(n,t))*sign(dot(cross(n,t),dy));
          float skin=(1.-s.cloth)*(1.-s.stocking)*(1.-clayMode);
          float bump=.00042*s.seam+.000065*s.micro+.000105*skin*s.pores;
          vec3 slope=skin*s.relief.slope;
          float strain=lipSlopeGain(vForm,dx,dy);
          float u=dFdx(bump)*strain+dot(slope,dFdx(vForm));
          float v=dFdy(bump)*strain+dot(slope,dFdy(vForm));
          float x=u/max(dot(dx,t),.000001);
          float y=(v-dot(dy,t)*x)/max(dot(dy,b),.000001);
          vec3 result=normalize(vec3(clamp(-vec2(x,y),vec2(-1.4),vec2(1.4)),1.));
          result=blendSurfaceNormal(result,s.mapped.ts,s.mapped.clothDirection,s.mapped,skin,s.cloth*(1.-clayMode));
          gl_FragColor=vec4(result*.5+.5,1.);
        }
      }`
  })
  const mesh=new T.Mesh(uvMesh,mat)
  mesh.frustumCulled=false
  return {mesh,uniforms,dispose(){uvMesh.dispose();mat.dispose()}}
}
const bakeTarget=(w,h)=>new T.WebGLRenderTarget(w,h,{depthBuffer:false,stencilBuffer:false})
// Direct3D can take many seconds to build this program. Drawing before it is
// ready blocks the page until the browser ends it, so callers wait here first.
// Keep the returned program alive until bakeOutfit has drawn with it.
export async function prepareBake(stage,geometry,{tile=null,limit=180000}={}){
  const {renderer}=stage,{mesh,dispose}=bakeMesh(stage,geometry,tile),target=bakeTarget(1,1)
  try{
    const prev=renderer.getRenderTarget()
    try{renderer.setRenderTarget(target);renderer.compile(mesh,new T.Camera())}
    finally{renderer.setRenderTarget(prev)}
    const programs=[...renderer.properties.get(mesh.material).programs.values()],end=performance.now()+limit
    while(!programs.every(program=>program.isReady())){
      if(renderer.getContext().isContextLost()||performance.now()>end)
        throw Error('The graphics device could not prepare the material bake.')
      await new Promise(resolve=>setTimeout(resolve,50))
    }
    const gl=renderer.getContext()
    if(!programs.every(({program})=>gl.getProgramParameter(program,gl.LINK_STATUS)))
      throw Error('The graphics device could not build the material bake.')
    return dispose
  }catch(error){dispose();throw error}
  finally{target.dispose()}
}
export function bakeOutfit(stage,geometry,resolution=2048,{tile=null}={}){
  const {figure,renderer}=stage,{surface,body}=figure
  const tiles=body.engine==='epic'?2:1
  const single=tile!==null
  const h=Math.min(resolution,Math.floor(renderer.capabilities.maxTextureSize/tiles)),w=single?h:h*tiles
  const {mesh,uniforms,dispose}=bakeMesh(stage,geometry,tile),camera=new T.Camera()
  const prev=renderer.getRenderTarget(),alpha=renderer.getClearAlpha(),color=renderer.getClearColor(new T.Color())
  const target=bakeTarget(w,h)
  const maps=[]
  try{
    renderer.setRenderTarget(target)
    renderer.setClearColor(0,0)
    for(let k=0;k<(single?4:3);k++){
      uniforms.bakeOutput.value=k;mesh.material.uniformsNeedUpdate=true
      renderer.render(mesh,camera)
      const pixels=new Uint8Array(w*h*4)
      renderer.readRenderTargetPixels(target,0,0,w,h,pixels)
      let populated=0
      for(let j=3;j<pixels.length;j+=256)if(pixels[j])populated++
      if(populated<w*h/1600)throw Error('The graphics device could not bake the material atlas.')
      maps.push(pixels)
    }
  }finally{
    renderer.setRenderTarget(prev)
    renderer.setClearColor(color,alpha)
    dispose();target.dispose()
  }
  dilate(maps,w,h,Math.ceil(h/185))
  if(single)return {maps,w,h}
  const [albedo,roughness,normal]=maps
  const map=materialMap(albedo,w,h,'Surface color',true)
  const roughnessMap=materialMap(roughness,w,h,'Surface roughness')
  const normalMap=materialMap(normal,w,h,'Surface normal')
  return new T.MeshStandardMaterial({map,normalMap,roughnessMap,metalnessMap:roughnessMap,roughness:1,metalness:surface.makeup?.enabled?1:0,name:'Character surface'})
}
