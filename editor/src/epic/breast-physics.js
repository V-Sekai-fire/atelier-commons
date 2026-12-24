// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import {Vector3} from 'three'
import {clamp} from '../math/mesh.js'
import {makeCage,cageMotion} from './soft-body.js'

function cage(surface,patch,settings,base,bindings){
  const {center,sign,side,points}=patch
  const controls=settings[side]||{},cfg=settings.physics
  const apex=new Vector3().fromArray(surface,center)
  const foot=points.reduce((best,p)=>p.foldDistance<best.foldDistance?p:best)
  const depthAt=p=>.89*(p[center+2]-p[foot.i+2])+.45*sign*(p[center]-p[foot.i])
  const depth=clamp(.027+depthAt(surface),.031,.111)
  const span=clamp(Math.abs(base[center]),.064,.115)
  const width=clamp(.018+.54*span+.00032*(controls.size||0)+.00042*(controls.width||0),.042,.098)
  const height=clamp(.038+.37*span+.00029*(controls.size||0),.048,.1)
  const normal=new Vector3(.39*sign,0,.921).normalize()
  const tangent=new Vector3(normal.z*sign,0,-.39).normalize()
  return makeCage({apex,normal,tangent,width,height,depth,points,positions:surface,sign,
    mu:550*Math.pow(6,(cfg.firmness-50)/50),damping:4+.32*cfg.damping,
    support:cfg.support*.01},bindings)
}

export function makeBreastCages(p,patches,settings,base,bindings){
  return patches.map(patch=>cage(p,patch,settings,base,bindings))
}

export function breastMotion(body,rest){
  return cageMotion(body,rest,rest.breastCages,'spine_04')
}
