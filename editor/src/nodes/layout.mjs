// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Layout for the node graph: actions are placed by dependency rank
// (longest chain of requires through the domain), and within a rank by
// tab order, so the graph reads left to right as a plan. Pure.
import {TABS} from '../app/custom-intern.js'

export function actionRank(domain, action){
  const byName=new Map(domain.actions.map(a=>[a.name,a]))
  const rankOf=(name,seen)=>{
    if(seen.has(name))return 0
    seen.add(name)
    const actionDef=byName.get(name)
    if(!actionDef||!actionDef.requires.length)return 0
    let rank=0
    for(const req of actionDef.requires){
      const producer=[...byName.values()].find(a=>a.effects.includes(req))
      if(producer)rank=Math.max(rank,1+rankOf(producer.name,seen))
    }
    return rank
  }
  return rankOf(action,new Set())
}

export function layoutNodes(domain, nodes){
  const heights={fabric:200,rotate:180,field:54}
  const byRank={}
  for(const node of nodes){
    const rank=actionRank(domain,node.action)
    ;(byRank[rank] ||= []).push(node)
  }
  const placed=[]
  for(const [rank,group] of Object.entries(byRank)){
    group.sort((a,b)=>TABS.indexOf(a.tab||'Body')-TABS.indexOf(b.tab||'Body'))
    let y=20
    for(const node of group){
      const height=heights[node.kind]||heights.field
      placed.push({id:node.id,action:node.action,x:Number(rank)*280+20,y})
      y+=height+12
    }
  }
  return placed
}
