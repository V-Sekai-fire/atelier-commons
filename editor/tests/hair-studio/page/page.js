// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The real hair panel, solver, renderer and project files on a mannequin.
// Character data is licensed separately and never part of a test, so only
// the body and the editor shell around the panel are stand-ins here.
import '../../../src/app/editor.css'
import * as T from 'three'
import {hairPanel} from '../../../src/hair-studio/panel.js'
import {hairStudio} from '../../../src/hair-studio/index.js'
import {mannequin} from '../../../src/hair-studio/mannequin.js'
import {project} from '../../../src/app/models.js'
import {bundle,readProject,getAsset} from '../../../src/app/storage.js'

const $=id=>document.getElementById(id)

function mannequinBody(){
  const bust=mannequin(new T.MeshBasicMaterial())
  bust.scale.setScalar(.001)
  bust.position.set(0,1.19,.01)
  bust.updateMatrixWorld(true)
  const points=[],triangles=[],p=new T.Vector3()
  bust.traverse(part=>{
    if(!part.isMesh)return
    const {position}=part.geometry.attributes,first=points.length/3
    for(let i=0;i<position.count;i++)points.push(...p.fromBufferAttribute(position,i).applyMatrix4(part.matrixWorld).toArray())
    for(const id of part.geometry.index.array)triangles.push(first+id)
  })
  // The editor finds the skull by vertex number. Trade places so that each
  // number names the nearest mannequin vertex to the point it stands for.
  const landmarks=[[9958,[.05,1.57,.07]],[15954,[-.05,1.57,.07]],[2949,[0,1.66,.1]],[2970,[0,1.54,.09]],[16642,[0,1.72,0]]]
  const taken=new Set()
  for(const [id,[x,y,z]] of landmarks){
    let best=0,nearest=Infinity
    for(let i=0;i<points.length/3;i++){
      if(taken.has(i))continue
      const d=(points[3*i]-x)**2+(points[3*i+1]-y)**2+(points[3*i+2]-z)**2
      if(d<nearest){nearest=d;best=i}
    }
    for(let d=0;d<3;d++)[points[3*id+d],points[3*best+d]]=[points[3*best+d],points[3*id+d]]
    for(let i=0;i<triangles.length;i++)triangles[i]=triangles[i]===id?best:triangles[i]===best?id:triangles[i]
    taken.add(id)
  }
  return {engine:'epic',anchor:new Float32Array(points),triangles:new Uint32Array(triangles)}
}

const renderer=new T.WebGLRenderer({antialias:true,preserveDrawingBuffer:true})
renderer.setSize(900,900)
$('view').append(renderer.domElement)
const scene=new T.Scene()
scene.background=new T.Color(0x8d8a86)
scene.add(new T.HemisphereLight(0xffffff,0xbac5d2,1.6))
const key=new T.DirectionalLight(0xfff8ef,2.2)
key.position.set(-2,3,3)
scene.add(key)
const camera=new T.PerspectiveCamera(24,1,.05,20)
const body=mannequinBody()
const figure=new T.Group(),portrait=new T.Group()
figure.add(portrait)
scene.add(figure)
const skin=new T.BufferGeometry()
skin.setAttribute('position',new T.BufferAttribute(body.anchor,3))
skin.setIndex(new T.BufferAttribute(body.triangles,1))
skin.computeVertexNormals()
figure.add(new T.Mesh(skin,new T.MeshStandardMaterial({color:0xc5a898,roughness:.8,side:T.DoubleSide})))
const studio=hairStudio(body,portrait)
const head={anchor:body.anchor,scale:1}
const model={positions:body.anchor,head,rest:{head}}

const onRender=new Set()
const stage={renderer,camera,scene,onRender,model,figure:{studio,group:figure},
  render(){
    scene.updateMatrixWorld(true)
    renderer.render(scene,camera)
    for(const fn of onRender)fn()
  }}
function look(turn=0,height=1.58,distance=1.35){
  camera.position.set(Math.sin(turn)*distance,height,Math.cos(turn)*distance)
  camera.lookAt(0,height-.03,0)
  camera.updateMatrixWorld(true)
  stage.render()
}
const undo=[]
const fresh=()=>({...project('neutral','epic'),hairHistoryId:crypto.randomUUID()})
const ctx=window.ctx={s:fresh(),tab:'Hair',sub:'Hairstyle',stage,loading:false,open:new Map(),watchers:[],
  origin:null,resetLabel:'starting point',motion:{active:false,refresh(){}},errors:[],messages:[],
  watch(fn){ctx.watchers.push(fn);fn()},
  refresh(){for(const fn of ctx.watchers)fn();stage.render()},
  repaint(){ctx.refresh();ctx.draw()},
  draw(){studio.update(model,ctx.hairPreview?.look??ctx.s.look);stage.render()},
  panel(){
    ctx.clearHairPanel?.()
    ctx.watchers.length=0
    $('panel').replaceChildren(hairPanel(ctx,['#302328','#61372b','#d9b382']))
  },
  snapshot:()=>structuredClone(ctx.s),
  edit(write,phase='commit',options={}){
    if(phase!=='drag')undo.push(ctx.snapshot())
    write(ctx.s)
    ctx.draw()
    if(options.panel)ctx.panel()
    ctx.refresh()
  },
  async replace(next){
    ctx.s=next
    const item=next.attachments.groom
    if(studio.assetId!==item?.id)studio.attach(item?.id,item?await getAsset(item.id):null)
    ctx.hairPreview=null
    ctx.panel()
    ctx.draw()
    return true
  },
  async undo(){await ctx.replace(undo.pop())},
  task:(label,fn)=>fn(),
  focus(){},notify(text){ctx.messages.push(text);$('toast').textContent=text},
  error(e){console.error(e);ctx.errors.push(e.message);$('toast').textContent=e.message},
  preferences(){},showMenu(){},modal(){throw Error('No dialogs on the test page.')}
}
window.lab={look,studio,fresh,
  save:async()=>Array.from(await bundle(ctx.s)),
  async open(bytes){await ctx.replace(await readProject(new Uint8Array(bytes)))},
  async start(){await ctx.replace(fresh())},
  // Stay in Strands so that a comparison sees every fiber.
  digest:async array=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',array)),n=>n.toString(16).padStart(2,'0')).join('')
}
look()
ctx.panel()
ctx.draw()
document.documentElement.dataset.ready='true'
