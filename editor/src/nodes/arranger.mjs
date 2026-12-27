// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A faithful port of Godot's GraphEditArranger
// (scene/gui/graph_edit_arranger.cpp): longest-path layering, crossing
// minimisation by splitting, block alignment, then compaction with
// inner shifts and thresholds. No node overlaps another; gap_h is the
// horizontal gap between layers, gap_v the vertical gap in a layer.
const FLT_MAX=Number.MAX_SAFE_INTEGER
const FLT_MIN=Number.MIN_SAFE_INTEGER

function setOps(op, u, v){
  switch(op){
    case 'equal':{
      for(const e of u)if(!v.has(e))return 0
      return u.size===v.size?1:0
    }
    case 'subset':{
      if(u.size===v.size&&!u.size)return 1
      for(const e of u)if(!v.has(e))return 0
      return 1
    }
    case 'difference':{
      for(const e of [...u])if(v.has(e))u.delete(e)
      return u.size
    }
    case 'union':{
      for(const e of v)if(!u.has(e))u.add(e)
      return u.size
    }
  }
  return -1
}

function layering(selected, upperNeighbours){
  const layers=new Map()
  const p=new Set(selected)
  const q=new Set(selected)
  const u=new Set()
  const z=new Set()
  let currentLayer=0
  let selectedFlag=false
  while(setOps('equal',q,u)===0){
    setOps('difference',p,u)
    for(const e of [...p]){
      const n=new Set(upperNeighbours.get(e)||[])
      if(setOps('subset',n,z)===1){
        const t=[e]
        if(!layers.has(currentLayer))layers.set(currentLayer,[])
        selectedFlag=true
        t.push(...layers.get(currentLayer))
        layers.set(currentLayer,t)
        u.add(e)
      }
    }
    if(!selectedFlag){
      currentLayer++
      const previousSize=z.size
      setOps('union',z,u)
      if(z.size===previousSize){
        const t=layers.has(0)?[...layers.get(0)]:[]
        for(const e of [...p])t.push(e)
        layers.set(0,t)
        break
      }
    }
    selectedFlag=false
  }
  return layers
}

function split(layer, crossings){
  if(!layer.length)return []
  const pivot=layer[0]
  const left=[],right=[]
  for(const q of layer){
    if(q!==pivot){
      const crossPq=crossings.get(pivot)?.get(q)||0
      const crossQp=crossings.get(q)?.get(pivot)||0
      if(crossPq>crossQp)left.push(q)
      else right.push(q)
    }
  }
  left.push(pivot)
  left.push(...right)
  return left
}

function crossingMinimisation(layers, upperNeighbours){
  if(layers.size<=1)return
  for(let i=1;i<layers.size;i++){
    const upper=layers.get(i-1)
    const lower=layers.get(i)
    const c=new Map()
    for(let j=0;j<lower.length;j++){
      const p=lower[j]
      const d=new Map()
      for(let k=0;k<lower.length;k++){
        const q=lower[k]
        let crossings=0
        if(j!==k){
          for(let h=1;h<upper.length;h++){
            if(upperNeighbours.get(p)?.has(upper[h])){
              for(let g=0;g<h;g++){
                if(upperNeighbours.get(q)?.has(upper[g]))crossings++
              }
            }
          }
        }
        d.set(q,crossings)
      }
      c.set(p,d)
    }
    layers.set(i, split(lower,c))
  }
}

function horizontalAlignment(layers, upperNeighbours, selected){
  const root=new Map(),align=new Map()
  for(const e of selected){root.set(e,e);align.set(e,e)}
  if(layers.size<=1)return {root,align}
  for(let i=1;i<layers.size;i++){
    const lower=layers.get(i),upper=layers.get(i-1)
    let r=-1
    for(let j=0;j<lower.length;j++){
      const current=lower[j]
      const up=[]
      for(let k=0;k<upper.length;k++)if(upperNeighbours.get(current)?.has(upper[k]))up.push({index:k,name:upper[k]})
      const start=Math.floor((up.length-1)/2)
      const end=((up.length-1)%2)?start+1:start
      for(let p=start;p<=end;p++){
        const alignOf=align.get(current)
        if(alignOf===current&&r<up[p].index){
          align.set(up[p].name,current)
          root.set(current,root.get(up[p].name))
          align.set(current,root.get(up[p].name))
          r=up[p].index
        }
      }
    }
  }
  return {root,align}
}

function calculateInnerShifts(blockHeads,root,sizes,portY,align){
  const innerShift=new Map()
  for(const e of blockHeads)innerShift.set(e,0)
  for(const head of blockHeads){
    let left=0
    let u=head,v=align.get(head)
    while(u!==v&&root.get(u)!==v){
      const s=(innerShift.get(u)||0)+(portY(u,'out')-portY(v,'in'))
      innerShift.set(v,s)
      left=Math.min(left,s)
      u=v
      v=align.get(v)
    }
    u=head
    do{innerShift.set(u,(innerShift.get(u)||0)-left);u=align.get(u)}while(u!==head)
  }
  return innerShift
}

function orderOf(node,layers){
  for(let i=0;i<layers.size;i++){
    const index=layers.get(i).indexOf(node)
    if(index>0)return index
  }
  return 2147483647
}

function calculateThreshold(pV,pW,layers,root,align,innerShift,sizes,portY,connections,nodePositions,currentThreshold){
  let threshold=currentThreshold
  if(pV===pW){
    let minOrder=2147483647
    let incoming=null
    for(const connection of connections){
      if(connection.to===pW&&orderOf(connection.from,layers)<minOrder){
        minOrder=orderOf(connection.from,layers)
        incoming=connection
      }
    }
    if(incoming){
      const connected=nodePositions.get(root.get(incoming.from))
      if(connected&&connected.y!==FLT_MAX){
        threshold=connected.y+(innerShift.get(incoming.from)||0)-(innerShift.get(pW)||0)+portY(incoming.from,'out')-portY(pW,'in')
      }
    }
  }
  if(threshold===FLT_MIN&&align.get(pW)===pV){
    let minOrder=2147483647
    let outgoing=null
    for(const connection of connections){
      if(connection.from===pW&&orderOf(connection.to,layers)<minOrder){
        minOrder=orderOf(connection.to,layers)
        outgoing=connection
      }
    }
    if(outgoing){
      const connected=nodePositions.get(root.get(outgoing.to))
      if(connected&&connected.y!==FLT_MAX){
        threshold=connected.y+(innerShift.get(outgoing.to)||0)-(innerShift.get(pW)||0)+portY(pW,'out')-portY(outgoing.to,'in')
      }
    }
  }
  return threshold
}

function placeBlock(pV,delta,layers,root,align,sizes,innerShift,sink,shift,positions,portY,connections){
  const predecessorOf=w=>{
    for(const layer of layers.values()){
      const index=layer.indexOf(w)
      if(index>0)return layer[index-1]
    }
    return null
  }
  let pos=positions.get(pV)
  if(!pos||pos.y===FLT_MAX){
    pos={x:0,y:0}
    let initial=false
    let w=pV
    let threshold=FLT_MIN
    do{
      const predecessor=predecessorOf(w)
      if(predecessor){
        const u=root.get(predecessor)
        placeBlock(u,delta,layers,root,align,sizes,innerShift,sink,shift,positions,portY,connections)
        threshold=calculateThreshold(pV,w,layers,root,align,innerShift,sizes,portY,connections,positions,threshold)
        if(sink.get(pV)===pV)sink.set(pV,sink.get(u))
        const predecessorRootPos=positions.get(u)
        const predecessorSize=sizes[predecessor]
        if(sink.get(pV)!==sink.get(u)){
          const sc=pos.y+(innerShift.get(w)||0)-predecessorRootPos.y-(innerShift.get(predecessor)||0)-predecessorSize.height-delta
          shift.set(sink.get(u),Math.min(sc,shift.get(sink.get(u))??FLT_MAX))
        }else{
          let sb=predecessorRootPos.y+(innerShift.get(predecessor)||0)+predecessorSize.height-(innerShift.get(w)||0)+delta
          sb=Math.max(sb,threshold)
          if(initial)pos.y=sb
          else pos.y=Math.max(pos.y,sb)
          initial=false
        }
      }
      threshold=calculateThreshold(pV,w,layers,root,align,innerShift,sizes,portY,connections,positions,threshold)
      w=align.get(w)
    }while(w!==pV)
    positions.set(pV,pos)
  }
  return pos
}

// Arrange nodes: ids, sizes {width,height}, connections [{from,to}],
// portY(node, 'in'|'out') returns the port's y in node coordinates.
export function arrangeNodes({ids,sizes,connections,portY,gapH=100,gapV=12}){
  const selected=new Set(ids)
  const upperNeighbours=new Map(ids.map(id=>[id,new Set()]))
  for(const connection of connections){
    if(connection.from!==connection.to&&upperNeighbours.has(connection.to))upperNeighbours.get(connection.to).add(connection.from)
  }
  const layers=layering(selected,upperNeighbours)
  crossingMinimisation(layers,upperNeighbours)
  const {root,align}=horizontalAlignment(layers,upperNeighbours,selected)
  const positions=new Map(ids.map(id=>[id,{x:0,y:FLT_MAX}]))
  const innerShift=new Map(ids.map(id=>[id,0]))
  const sink=new Map(ids.map(id=>[id,id]))
  const shift=new Map(ids.map(id=>[id,FLT_MAX]))
  const blockHeads=ids.filter(id=>root.get(id)===id)
  const shifted=calculateInnerShifts(blockHeads,root,sizes,portY,align)
  for(const [k,v] of shifted)innerShift.set(k,v)
  for(const head of blockHeads){
    placeBlock(head,gapV,layers,root,align,sizes,innerShift,sink,shift,positions,portY,connections)
  }
  // Place every member of each block relative to its head's placed y.
  for(const head of blockHeads){
    const baseY=positions.get(head).y-(innerShift.get(head)||0)
    let u=head
    do{
      positions.get(u).y=baseY+(innerShift.get(u)||0)
      u=align.get(u)
    }while(u!==head)
  }
  // Compute horizontal coordinates per layer, right-aligning smaller nodes.
  let startFrom=20
  for(const layer of layers.values()){
    let largest=0
    for(const id of layer)largest=Math.max(largest,sizes[id].width)
    for(const id of layer){
      const current=sizes[id].width
      const pos=positions.get(id)
      if(current===largest)pos.x=startFrom
      else if(current<largest/2&&startFrom===20&&layer.indexOf(id)===0)pos.x=startFrom
      else pos.x=startFrom+largest-current
    }
    startFrom+=largest+gapH
  }
  const result={}
  for(const [id,pos] of positions)result[id]={x:pos.x,y:pos.y+20}
  return result
}
