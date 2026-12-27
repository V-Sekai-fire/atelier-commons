// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A planner over the RECTGTN domain: given the actions still to run and
// the effects already satisfied, find an order in which every action's
// requires are met by the initial state or an earlier action's effects.
// Returns the plan, or a refusal by name, like the Taskweft planner.
export function plan(domain, pending, satisfied){
  const actions=new Map(domain.actions.map(a=>[a.name,a]))
  const done=new Set(satisfied)
  const steps=[]
  const remaining=[...pending]
  while(remaining.length){
    const ready=remaining.find(name=>{
      const action=actions.get(name)
      return action&&action.requires.every(r=>done.has(r))
    })
    if(!ready)return {reached:false, refusal:'unreachable', pending:remaining}
    steps.push({action:ready, params:[]})
    for(const effect of actions.get(ready).effects)done.add(effect)
    remaining.splice(remaining.indexOf(ready),1)
  }
  return {reached:true, steps}
}
