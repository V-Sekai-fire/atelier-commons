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
  // Field nodes keep the tab hierarchy as their columns; action nodes
  // (fabric, rotate) sit to the right, ordered by dependency rank.
  const placed=[]
  const byTab={}
  const actionNodes=[]
  for(const node of nodes){
    if(node.kind==='field'){(byTab[node.tab||'Body'] ||= []).push(node)}
    else actionNodes.push(node)
  }
  for(const tab of TABS){
    const group=byTab[tab]||[]
    group.forEach((node,i)=>placed.push({id:node.id,action:node.action,x:TABS.indexOf(tab)*250+20,y:20+i*(heights.field+12)}))
  }
  actionNodes.sort((a,b)=>actionRank(domain,a.action)-actionRank(domain,b.action))
  let y=20
  for(const node of actionNodes){
    placed.push({id:node.id,action:node.action,x:TABS.length*250+20,y})
    y+=(heights[node.kind]||heights.field)+12
  }
  return placed
}
