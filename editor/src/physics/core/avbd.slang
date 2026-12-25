// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// Augmented Vertex Block Descent (Giles, Diaz and Yuksel, 2025): the one
// solver of the editor. It knows vertices with mass and nothing physical;
// everything physical is a term. Units are metres, seconds, kg and newtons.
//
// Names and arithmetic follow guests/avbd/slang/AvbdSlang/Solve.lean, the
// same method for rigid cubes.
//
// There is one path and no modes. What differs between hair, flesh and
// contact is numbers: stiffness, bounds on a force, rest values, masses.
// Equal input gives equal bits in the page and in a program of ours: the order
// is fixed and only + - * / and sqrt are used, compiled without fused
// multiply-add. ../../../nix/avbd_core.nix builds both and compares them.
#include "memory.slang"
#include "row.slang"
#include "terms.slang"

static int term_count;
static const int NEO_HOOKEAN=0,PULL=1,STRETCH=2,CONTACT=3;

void begin_term(Term t){
  switch(t.kind){
    case PULL:{Pull p={t};p.begin();break;}
    case STRETCH:{Stretch p={t};p.begin();break;}
    case CONTACT:{Contact p={t};p.begin();break;}
    default:break;
  }
}
void dual_term(Term t,bool hard){
  switch(t.kind){
    case PULL:{Pull p={t};p.dual(hard);break;}
    case STRETCH:{Stretch p={t};p.dual(hard);break;}
    case CONTACT:{Contact p={t};p.dual(hard);break;}
    default:break;
  }
}
void primal_term(Term t,int vertex,int from,int to,inout Block b){
  switch(t.kind){
    case NEO_HOOKEAN:{NeoHookean p={t};p.primal(vertex,from,to,b);break;}
    case PULL:{Pull p={t};p.primal(vertex,from,to,b);break;}
    case STRETCH:{Stretch p={t};p.primal(vertex,from,to,b);break;}
    case CONTACT:{Contact p={t};p.primal(vertex,from,to,b);break;}
    default:break;
  }
}

void begin_step(){
  real dt=D[DT],memory=D[MEMORY];
  D[IMPLICIT_DT]=dt*(real(1)-memory);
  // Clock times leave noise in the last digits of a step; that is no change.
  if(size_of(D[LAST_DT]-dt)>real(.01lf)*dt)for(int i=0;i<count;i++)D[scalar(STEADY,i)]=0;
  D[LAST_DT]=dt;
  for(int k=0;k<3*count;k++)D[flat(START,k)]=D[flat(POSITION,k)];
  for(int i=0;i<count;i++){
    real sum=0;
    for(int k=3*i;k<3*i+3;k++)sum+=size_of(D[flat(VELOCITY,k)]*dt)+size_of(D[flat(ACCELERATION,k)]*dt*dt);
    D[scalar(TRAVEL,i)]=sum;
  }
  for(int t=0;t<term_count;t++)begin_term(terms[t]);
  for(int n=0;n<N[DRIVES];n++){
    int o=3*N[N[DRIVEN]+n];
    for(int k=o;k<o+3;k++){
      D[flat(POSITION,k)]=D[flat(TARGET,k)];
      D[flat(VELOCITY,k)]=(D[flat(TARGET,k)]-D[flat(START,k)])/dt;
    }
  }
  for(int n=0;n<N[FREE];n++){
    int i=N[N[ORDER]+n],o=3*i;
    // Adaptive warm start: begin with the share of the load that the last
    // step let act, so a supported vertex doesn't start by falling.
    real along=0,load=real(1e-30lf);
    for(int k=o;k<o+3;k++){
      real a=D[flat(ACCELERATION,k)];
      along+=(D[flat(VELOCITY,k)]-D[flat(PREVIOUS_VELOCITY,k)])/dt*a;
      load+=a*a;
    }
    real weight=most(real(0),least(real(1),along/load));
    // How much of the step before a vertex uses: `memory`, or 0 for a vertex
    // whose speed jumped: at the start, after a change of step, and after a
    // blow. A blow takes two steps, one to reach the surface and one to lose
    // the speed; `steady` counts the steps since.
    real past=D[scalar(STEADY,i)]>=real(2)?memory:real(0);
    D[scalar(PAST,i)]=past;
    D[scalar(STEADY,i)]+=real(1);
    // Drag acts at the step's end, so it adds to the inertia.
    real h=dt*(real(1)-past),resistance=real(1)+D[DRAG]*h;
    D[scalar(REACH,i)]=h;
    D[scalar(MASS_OVER_DT2,i)]=D[scalar(MASS,i)]*resistance/(h*h);
    for(int k=o;k<o+3;k++){
      real x=D[flat(START,k)],v=D[flat(VELOCITY,k)],a=D[flat(ACCELERATION,k)];
      real from=x+past*(x-D[flat(OLDER,k)]);
      real speed=v+past*(v-D[flat(OLDER_VELOCITY,k)])+D[flat(FRAME_VELOCITY,k)]*D[DRAG]*h;
      D[flat(FROM,k)]=from;
      D[flat(INERTIAL,k)]=from+(speed*h+a*h*h)/resistance;
      D[flat(POSITION,k)]=from+(speed*h+weight*a*h*h)/resistance;
      D[flat(OLDER,k)]=x;D[flat(OLDER_VELOCITY,k)]=v;D[flat(PREVIOUS_VELOCITY,k)]=v;
    }
  }
}

Block block_of(int i){
  int o=3*i;
  real inertia=D[scalar(MASS_OVER_DT2,i)];
  Block b;
  b.xx=inertia;b.yy=inertia;b.zz=inertia;b.yx=0;b.zx=0;b.zy=0;
  b.x=(D[flat(POSITION,o)]-D[flat(INERTIAL,o)])*inertia;
  b.y=(D[flat(POSITION,o+1)]-D[flat(INERTIAL,o+1)])*inertia;
  b.z=(D[flat(POSITION,o+2)]-D[flat(INERTIAL,o+2)])*inertia;
  for(int t=0;t<term_count;t++){
    int from=N[terms[t].offsets+i],to=N[terms[t].offsets+i+1];
    if(from<to)primal_term(terms[t],i,from,to,b);
  }
  return b;
}
// Newton's step on one vertex with every other held (Eqs. 4-6): LDL^T.
real primal(int i){
  Block b=block_of(i);
  real D1=b.xx,L21=b.yx/D1,L31=b.zx/D1;
  real D2=b.yy-L21*L21*D1,L32=(b.zy-L21*L31*D1)/D2;
  real D3=b.zz-L31*L31*D1-L32*L32*D2;
  real y1=-b.x,y2=-b.y-L21*y1,y3=-b.z-L31*y1-L32*y2;
  real z=y3/D3,y=y2/D2-L32*z,x=y1/D1-L21*y-L31*z;
  int o=flat(POSITION,3*i);
  D[o]+=x;D[o+1]+=y;D[o+2]+=z;
  return x*x+y*y+z*z;
}

// A row that began to push in this step struck its vertices: their speed
// jumped, so it is taken from this step alone and the past is forgotten.
void forget_blows(){
  for(int n=0;n<term_count;n++){
    Term t=terms[n];
    int each=t.elements>0?t.rows.count/t.elements:0;
    for(int r=0;r<t.rows.count;r++)if(N[t.rows.started(r)]!=0&&D[t.rows.lambda(r)]!=real(0)){
      int e=t.arity*(r/each);
      for(int v=e;v<e+t.arity;v++){D[scalar(PAST,t.vertex(v))]=0;D[scalar(STEADY,t.vertex(v))]=0;}
    }
  }
}

void step(){
  begin_step();
  real dt=D[DT],quantum=D[QUANTUM]*D[QUANTUM],moved=D[INFINITY],top=D[TOP_SPEED];
  int sweep=0;
  for(;sweep<N[SWEEPS]&&moved>=quantum;sweep++){
    moved=0;
    for(int n=0;n<N[FREE];n++)moved=most(moved,primal(N[N[ORDER]+n]));
    for(int t=0;t<term_count;t++)dual_term(terms[t],true);
  }
  for(int t=0;t<term_count;t++)dual_term(terms[t],false);
  N[DONE]=sweep;
  forget_blows();
  N[SLOWED]=0;
  for(int n=0;n<N[FREE];n++){
    int i=N[N[ORDER]+n],o=flat(VELOCITY,3*i),f=flat(FRAME_VELOCITY,3*i);
    real share=D[scalar(PAST,i)]!=real(0)?real(1):real(0),reach=D[scalar(REACH,i)];
    for(int k=3*i;k<3*i+3;k++){
      real p=D[flat(POSITION,k)];
      D[flat(VELOCITY,k)]=share*(p-D[flat(FROM,k)])/reach+(real(1)-share)*(p-D[flat(START,k)])/dt;
    }
    real x=D[o]-D[f],y=D[o+1]-D[f+1],z=D[o+2]-D[f+2],speed=sqrt(x*x+y*y+z*z);
    if(speed>top){
      real keep=top/speed;
      D[o]=D[f]+x*keep;D[o+1]=D[f+1]+y*keep;D[o+2]=D[f+2]+z*keep;
      D[scalar(STEADY,i)]=0;N[SLOWED]++;
    }
  }
}

#include "frame.slang"

// One entry for every operation. 0: a step. 1: the block of vertex ARGUMENT as
// things stand, for looking into a solve. 2: a frame on bones.
[shader("compute")][numthreads(1,1,1)]
void run(uint3 id:SV_DispatchThreadID){
  count=N[VERTICES];flats=N[FLATS];scalars=N[SCALARS];term_count=N[TERM_COUNT];
  for(int t=0;t<term_count;t++)terms[t]=read_term(t);
  if(N[OPERATION]==0)step();
  else if(N[OPERATION]==2)run_frame();
  else{
    Block b=block_of(N[ARGUMENT]);
    D[BLOCK]=b.xx;D[BLOCK+1]=b.yx;D[BLOCK+2]=b.yy;D[BLOCK+3]=b.zx;D[BLOCK+4]=b.zy;D[BLOCK+5]=b.zz;
    D[BLOCK+6]=b.x;D[BLOCK+7]=b.y;D[BLOCK+8]=b.z;
  }
}
