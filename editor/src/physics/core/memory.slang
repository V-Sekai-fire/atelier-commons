// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Everything the core reads and writes lies in two buffers, one of reals and
// one of integers. Whoever builds a solver lays them out (../avbd.js) and
// writes where each part begins at the front of the integers.
#ifndef REAL
#define REAL double
#endif
typealias real = REAL;

[[vk::binding(0)]] RWStructuredBuffer<int> N;
[[vk::binding(1)]] RWStructuredBuffer<real> D;

// Front of the integers.
static const int OPERATION=0,VERTICES=1,ORDER=2,FREE=3,DRIVEN=4,DRIVES=5,SWEEPS=6,TERMS=7,TERM_COUNT=8,
  FLATS=9,SCALARS=10,SLOWED=11,DONE=12,ARGUMENT=13;
// Front of the reals.
static const int DT=0,IMPLICIT_DT=1,ALPHA=2,GAMMA=3,MEMORY=4,QUANTUM=5,DRAG=6,TOP_SPEED=7,LAST_DT=8,INFINITY=9,BLOCK=10;

static int count,flats,scalars;
// x y z of every vertex, one list after the other.
int flat(int list,int k){return flats+3*count*list+k;}
static const int POSITION=0,START=1,TARGET=2,INERTIAL=3,VELOCITY=4,PREVIOUS_VELOCITY=5,ACCELERATION=6,
  FRAME_VELOCITY=7,FROM=8,OLDER=9,OLDER_VELOCITY=10;
// One number a vertex.
int scalar(int list,int i){return scalars+count*list+i;}
static const int MASS=0,PINNED=1,MASS_OVER_DT2=2,REACH=3,PAST=4,STEADY=5,TRAVEL=6;

// Written out, so that every language and compiler agrees on them.
real least(real a,real b){return a<b?a:b;}
real most(real a,real b){return a>b?a:b;}
real size_of(real a){return a<real(0)?-a:a;}

// The lower triangle of a vertex's 3x3 Hessian, and the gradient.
struct Block{real xx,yx,yy,zx,zy,zz,x,y,z;};
