// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import test from 'node:test'
import {pt,line,circle,arc,polyline,spline,dist,length,offset,trim,fillet,mirror,scale,rotate,move,intersect,catmullRom} from '../../src/tui/fabric.mjs'

test('line length and distance',()=>{
  assert.equal(dist(pt(0,0),pt(3,4)),5)
  assert.equal(length(line(pt(0,0),pt(3,4))),5)
})
test('circle and arc lengths',()=>{
  assert.ok(Math.abs(length(circle(pt(0,0),2))-4*Math.PI)<1e-9)
  assert.ok(Math.abs(length(arc(pt(0,0),1,0,180))-Math.PI)<1e-9)
})
test('offset moves a line by the distance and grows a circle',()=>{
  assert.deepEqual(offset(line(pt(0,0),pt(4,0)),1).p1,pt(0,-1))
  assert.equal(offset(circle(pt(0,0),2),1).r,3)
})
test('trim cuts a line at the point',()=>{
  assert.deepEqual(trim(line(pt(0,0),pt(10,0)),pt(4,0)).p2,pt(4,0))
})
test('fillet makes an arc at the corner',()=>{
  const f=fillet(line(pt(0,0),pt(4,0)),line(pt(4,0),pt(4,4)),1)
  assert.equal(f.type,'arc')
  assert.equal(f.r,1)
})
test('mirror flips across an axis',()=>{
  assert.deepEqual(mirror(line(pt(1,2),pt(3,4)),'x').p1,pt(1,-2))
  assert.deepEqual(mirror(line(pt(1,2),pt(3,4)),'y').p1,pt(-1,2))
})
test('scale and rotate about the origin',()=>{
  assert.deepEqual(scale(line(pt(1,0),pt(2,0)),2).p2,pt(4,0))
  const r=rotate(line(pt(1,0),pt(1,0)),90)
  assert.ok(Math.abs(r.p1.x)<1e-9&&Math.abs(r.p1.y-1)<1e-9)
})
test('move translates',()=>{
  assert.deepEqual(move(circle(pt(1,1),2),3,-1).center,pt(4,0))
})
test('intersect finds the crossing and refuses parallels',()=>{
  assert.deepEqual(intersect(line(pt(0,0),pt(4,4)),line(pt(0,4),pt(4,0))),pt(2,2))
  assert.equal(intersect(line(pt(0,0),pt(4,0)),line(pt(0,1),pt(4,1))),null)
  assert.equal(intersect(line(pt(0,0),pt(1,0)),line(pt(2,1),pt(3,1))),null)
})
test('spline samples through its control points',()=>{
  const sampled=catmullRom([pt(0,0),pt(1,1),pt(2,0)],8)
  assert.equal(sampled.length,17)
  assert.deepEqual(sampled[0],pt(0,0))
  assert.deepEqual(sampled.at(-1),pt(2,0))
  assert.ok(length(spline([pt(0,0),pt(1,1),pt(2,0)]))>1.9)
})
test('polyline closes its loop in length',()=>{
  assert.ok(Math.abs(length(polyline([pt(0,0),pt(1,0),pt(1,1)],true))-(2+Math.SQRT2))<1e-9)
})
