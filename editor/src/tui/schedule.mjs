// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The schedule between a start and an end, as the curve kind decides.
// Mirrors schedule() in src/conform/custom/config.js, so the VIS draws
// the same intermediate values the solver computes.
export function scheduleValue(start,end,curve,t){
  if(curve===0)return start
  if(curve===3&&start>0&&end>0)return start*(end/start)**t
  return start+(end-start)*(curve===2?t*t:t)
}
