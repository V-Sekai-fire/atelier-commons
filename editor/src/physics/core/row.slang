// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The constraint row: every spring, rope, stop, contact, friction, weld and
// volume limit in the editor is this one thing. A row has an error, a
// stiffness, and a lower and an upper bound on its force:
//   force = clamp(penalty * (error - kept) + lambda, lower, upper)
// Both ways is (-infinity, infinity). A rope only pulls: lower 0. A stop only
// pushes: upper 0. Friction is bounded by the normal force. The force is the
// gradient of the row's energy, so a positive one drives the error down.
//
// The one distinction, read from the stiffness: a finite one is a spring
// whose penalty is that stiffness and which needs no multiplier; infinity is
// a hard limit, whose penalty ramps up and whose multiplier lambda carries
// the force (Eqs. 11, 16 and 19 of the paper).
static const real penalty_max=1e6lf;   // the cap, in units of the row's inertia
static const real penalty_ramp=4;    // gain per sweep and unit of error over `size`

// The rows of one term: ten reals and two integers each, list after list.
struct Rows{
  int reals,integers,count;
  int error(int k){return reals+k;}
  int force(int k){return reals+count+k;}
  int penalty(int k){return reals+2*count+k;}
  int lambda(int k){return reals+3*count+k;}
  int lower(int k){return reals+4*count+k;}
  int upper(int k){return reals+5*count+k;}
  int kept(int k){return reals+6*count+k;}
  int gain(int k){return reals+7*count+k;}
  int maximum(int k){return reals+8*count+k;}
  int hard(int k){return reals+9*count+k;}
  int idle(int k){return integers+k;}
  int started(int k){return integers+count+k;}
};

// Mass over dt^2 that a row between two vertices works against. Penalties
// are in units of it, so a row acts alike on a hair and on a kilogram.
real inertia_of(int a,int b){
  real x=D[scalar(PINNED,a)]!=real(0)?real(0):real(1)/D[scalar(MASS,a)];
  real y=a==b||D[scalar(PINNED,b)]!=real(0)?real(0):real(1)/D[scalar(MASS,b)];
  return x+y>real(0)?real(1)/((x+y)*D[IMPLICIT_DT]*D[IMPLICIT_DT]):real(0);
}
// How far a vertex can move in this step, about.
real travel_of(int i){return D[scalar(TRAVEL,i)];}
real bounded(Rows rows,int k,real force){return least(D[rows.upper(k)],most(D[rows.lower(k)],force));}

// Start row k's step from its error now. A row whose force stays 0 for any
// error within `reach` of that is idle: nothing looks at it in this step. So
// is one without any stiffness.
// a, b  the vertices it acts between; the same one twice if it is only one.
// size  the error that counts as large, for the ramp.
void begin_row(Rows rows,int k,int a,int b,real stiffness,real size,real error,real reach){
  bool hard=stiffness==D[INFINITY];
  D[rows.hard(k)]=hard?real(1):real(0);
  D[rows.error(k)]=error;D[rows.force(k)]=0;
  N[rows.started(k)]=0;
  N[rows.idle(k)]=stiffness==real(0)||(bounded(rows,k,error-reach)==real(0)&&bounded(rows,k,error+reach)==real(0))?1:0;
  if(N[rows.idle(k)]!=0){D[rows.penalty(k)]=0;D[rows.lambda(k)]=0;return;}
  real inertia=hard?inertia_of(a,b):real(0);
  real share=hard?real(1):real(0),maximum=hard?inertia*penalty_max:stiffness;
  D[rows.maximum(k)]=maximum;
  D[rows.penalty(k)]=least(maximum,most(hard?inertia:stiffness,D[rows.penalty(k)]*D[GAMMA]));
  D[rows.gain(k)]=penalty_ramp*inertia/size;
  N[rows.started(k)]=D[rows.lambda(k)]==real(0)?1:0;
  D[rows.lambda(k)]*=D[ALPHA]*D[GAMMA];
  // An error on the side where the row may not act is no error to keep.
  real kept=error;
  if(D[rows.lower(k)]==real(0))kept=most(kept,real(0));
  if(D[rows.upper(k)]==real(0))kept=least(kept,real(0));
  D[rows.kept(k)]=share*D[ALPHA]*kept;
}
real row_force(Rows rows,int k,real error){
  return bounded(rows,k,D[rows.penalty(k)]*(error-D[rows.kept(k)])+D[rows.lambda(k)]);
}
// A spring has nothing to update between sweeps. Its error and force are only
// noted, once after the last sweep.
bool is_hard(Rows rows,int k){return D[rows.hard(k)]!=real(0);}
void dual_row(Rows rows,int k,real error){
  real force=row_force(rows,k,error);
  D[rows.error(k)]=error;D[rows.force(k)]=force;
  D[rows.lambda(k)]=D[rows.hard(k)]*force;
  // The penalty grows only while the row holds, not at a bound.
  if(force>D[rows.lower(k)]&&force<D[rows.upper(k)])
    D[rows.penalty(k)]=least(D[rows.maximum(k)],D[rows.penalty(k)]+D[rows.gain(k)]*size_of(error-D[rows.kept(k)]));
}

// Add a row to a vertex's block: direction x y z, stiffness and force.
void stamp(inout Block b,real x,real y,real z,real stiffness,real force){
  b.xx+=stiffness*x*x;
  b.yx+=stiffness*y*x;b.yy+=stiffness*y*y;
  b.zx+=stiffness*z*x;b.zy+=stiffness*z*y;b.zz+=stiffness*z*z;
  b.x+=force*x;b.y+=force*y;b.z+=force*z;
}
