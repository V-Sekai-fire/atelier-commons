// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The exports AnyHair adds for hair that was made from a mesh.
import * as T from 'three'
import {zipSync} from 'fflate'
import {fittedGeometry,solverMesh} from './import.js'
import {meshSolve} from './mesh-solve.js'
import {encodeCardsAtlasPng,exportCardsGlb} from './cardsGltfExport.ts'
import {exportXGenBundleZip} from './xgenExport.ts'

const planes={0x201:'color',0x202:'normal-flow',0x203:'lock-depth'}
const bytes=async blob=>new Uint8Array(await blob.arrayBuffer())

// These cards are solved from the source mesh, so later strand edits are not
// in them. The two styles are different solves in AnyHair.
export async function cardFiles(studio,groom,color,{style='realistic',budget=15000},progress,signal){
  const anime=style==='anime'
  const mesh=solverMesh(fittedGeometry(studio.asset,groom.fit),studio.asset.flowMap,new T.Color(color).toArray())
  const cards=await meshSolve(mesh,{frontAxis:4,partingMode:groom.fit.parting,seed:317,flowPrecision:2,threadMode:'half',
    volumeLoft:1,headClearanceMm:1.5,styleMode:anime?1:2,materialMode:anime?1:2,triangleBudget:budget,
    atlasWidth:anime?0:1024,atlasHeight:anime?0:1024,tileCount:0,cardFlags:anime?8:0},progress,signal,'solveCards')
  // Return to the height the rest of the character uses.
  for(let i=2;i<cards.positions.length;i+=3)cards.positions[i]+=1.61
  const files={'hair-cards.glb':await bytes(exportCardsGlb(cards,{alphaMode:'mask',alphaCutoff:.36,roughness:.54,normalStrength:1}))}
  for(const plane of cards.atlasPlanes)files['textures/'+planes[plane.semantic]+'.png']=encodeCardsAtlasPng(plane)
  return {files,stats:cards.stats}
}
export const zipCards=files=>zipSync(files,{level:6})

// XGen binds guides to a surface that has the same root coordinates.
export function scalpGrid(radius,cols=64,rows=28){
  const positions=[],uv=[],indices=[]
  for(let j=0;j<rows;j++)for(let i=0;i<=cols;i++){
    const u=i/cols,angle=(u-.5)*2*Math.PI,lift=-.95+j/(rows-1)*(Math.PI/2-.02+.95),r=radius(angle,lift)*.001
    const across=r*Math.cos(lift)
    positions.push(across*Math.sin(angle),-.01-across*Math.cos(angle),1.61+r*Math.sin(lift))
    uv.push(u,.5+lift/Math.PI)
    const k=j*(cols+1)+i
    if(j&&i)indices.push(k-cols-2,k-cols-1,k-1,k-cols-1,k,k-1)
  }
  return {scalpVertexCount:positions.length/3,scalpTriangleCount:indices.length/3,
    scalpPositions:new Float32Array(positions),scalpIndices:new Int32Array(indices),scalpUv:new Float32Array(uv)}
}
export function xgenZip(data,radius,name,interactive){
  const groom={...data,...scalpGrid(radius)}
  for(const key of ['guide','render'])groom[key+'PointCount']=groom[key+'Positions'].length/3
  return bytes(exportXGenBundleZip(groom,name,interactive?'XGEN_INTERACTIVE':'XGEN_GUIDES').blob)
}
