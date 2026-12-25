// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// The terms: everything physical. A term is a list of elements of one kind,
// each on `arity` vertices, with the same number of rows an element. A new
// kind is a struct with these three functions and a line in each of the
// three lists in avbd.slang.
//   begin()       at the step start, before any vertex moves
//   primal(vertex,from,to,block)   add the gradient and the Hessian of the
//                 listed elements for this vertex; an entry of the list is
//                 element*arity + slot. The Hessian added must be positive
//                 semidefinite.
//   dual(hard)    update the rows: the hard ones after each sweep, the others
//                 once after the last
struct Term{
  int kind,elements,arity,vertices,offsets,list,reals,integers;
  Rows rows;
  int vertex(int slot){return N[vertices+slot];}
};
static const int TERM_SIZE=11,MOST_TERMS=16;
static Term terms[MOST_TERMS];
Term read_term(int t){
  int o=N[TERMS]+TERM_SIZE*t;
  Term s;
  s.kind=N[o];s.elements=N[o+1];s.arity=N[o+2];s.vertices=N[o+3];s.offsets=N[o+4];s.list=N[o+5];
  s.reals=N[o+6];s.integers=N[o+7];s.rows.reals=N[o+8];s.rows.integers=N[o+9];s.rows.count=N[o+10];
  return s;
}

// Stable Neo-Hookean tetrahedra; ../neo_hookean.js says which, and works out
// the numbers: per element the moduli and the volume, then per corner w and
// V g . g_a, V g . g_b, V g . g_c; then per element the damping of its volume,
// and two that the core fills in at the step start: J there, and that damping
// times the volume over dt. Per corner the opposite face, as integers.
struct NeoHookean{
  Term term;
  int damping(int e){return term.reals+19*term.elements+e;}
  int before(int e){return term.reals+20*term.elements+e;}
  int grip(int e){return term.reals+21*term.elements+e;}
  void begin(){
    int place=flat(POSITION,0),n=term.elements;
    for(int e=0;e<n;e++){
      int k=4*e,o=place+3*term.vertex(k),A=place+N[term.integers+3*k],B=place+N[term.integers+3*k+1],C=place+N[term.integers+3*k+2];
      real ux=D[B]-D[A],uy=D[B+1]-D[A+1],uz=D[B+2]-D[A+2],vx=D[C]-D[A],vy=D[C+1]-D[A+1],vz=D[C+2]-D[A+2];
      D[before(e)]=D[term.reals+3*n+4*k]*((uy*vz-uz*vy)*(D[o]-D[A])+(uz*vx-ux*vz)*(D[o+1]-D[A+1])+(ux*vy-uy*vx)*(D[o+2]-D[A+2]));
      D[grip(e)]=D[damping(e)]*D[term.reals+2*n+e]/D[DT];
    }
  }
  void primal(int vertex,int from,int to,inout Block b){
    int o=flat(POSITION,3*vertex),place=flat(POSITION,0),n=term.elements,constants=term.reals+3*n;
    real x=D[o],y=D[o+1],z=D[o+2];
    real diagonal=0,force_x=0,force_y=0,force_z=0;
    for(int m=from;m<to;m++){
      int k=N[term.list+m],e=k>>2,A=place+N[term.integers+3*k],B=place+N[term.integers+3*k+1],C=place+N[term.integers+3*k+2];
      real ax=D[A]-x,ay=D[A+1]-y,az=D[A+2]-z;
      real bx=D[B]-x,by=D[B+1]-y,bz=D[B+2]-z;
      real cx=D[C]-x,cy=D[C+1]-y,cz=D[C+2]-z;
      real mu=D[term.reals+e],volume=D[term.reals+2*n+e];
      real ka=mu*D[constants+4*k+1],kb=mu*D[constants+4*k+2],kc=mu*D[constants+4*k+3];
      diagonal-=ka+kb+kc;
      force_x+=ka*ax+kb*bx+kc*cx;force_y+=ka*ay+kb*by+kc*cy;force_z+=ka*az+kb*bz+kc*cz;
      real w=D[constants+4*k],ux=bx-ax,uy=by-ay,uz=bz-az,vx=cx-ax,vy=cy-ay,vz=cz-az;
      real sx=w*(uy*vz-uz*vy),sy=w*(uz*vx-ux*vz),sz=w*(ux*vy-uy*vx);
      real J=-(sx*ax+sy*ay+sz*az),bulk=D[term.reals+n+e]*volume;
      real hold=D[grip(e)];
      stamp(b,sx,sy,sz,bulk+hold,bulk*(J-real(1))-mu*volume+hold*(J-D[before(e)]));
    }
    b.xx+=diagonal;b.yy+=diagonal;b.zz+=diagonal;
    b.x+=force_x;b.y+=force_y;b.z+=force_z;
  }
};

// Vertices pulled towards places of their own, three rows each along x y z.
// Reals: target, stiffness, size (one for all).
struct Pull{
  Term term;
  void begin(){
    int n=term.elements;
    for(int e=0;e<n;e++){
      int i=term.vertex(e);
      for(int k=0;k<3;k++)
        begin_row(term.rows,3*e+k,i,i,D[term.reals+3*n+e],D[term.reals+4*n],
          D[flat(POSITION,3*i+k)]-D[term.reals+3*e+k],D[INFINITY]);
    }
  }
  void primal(int vertex,int from,int to,inout Block b){
    for(int m=from;m<to;m++){
      int r=3*N[term.list+m],o=flat(POSITION,3*vertex);
      b.xx+=D[term.rows.penalty(r)];b.x+=row_force(term.rows,r,D[o]-D[term.reals+r]);
      b.yy+=D[term.rows.penalty(r+1)];b.y+=row_force(term.rows,r+1,D[o+1]-D[term.reals+r+1]);
      b.zz+=D[term.rows.penalty(r+2)];b.z+=row_force(term.rows,r+2,D[o+2]-D[term.reals+r+2]);
    }
  }
  void dual(bool hard){
    for(int e=0;e<term.elements;e++)if(N[term.rows.idle(3*e)]==0&&is_hard(term.rows,3*e)==hard)for(int k=0;k<3;k++)
      dual_row(term.rows,3*e+k,D[flat(POSITION,3*term.vertex(e)+k)]-D[term.reals+3*e+k]);
  }
};

// The distance between two vertices against its rest length, one row a pair.
// Reals: rest, stiffness, stiffening.
struct Stretch{
  Term term;
  real rest(int e){return D[term.reals+e];}
  real growth(int e,real d){real s=d/rest(e);return D[term.reals+2*term.elements+e]*s*s*s*s;}
  real load(int e,real d){return d*(real(1)+growth(e,d));}
  real error(int e){
    int a=flat(POSITION,3*term.vertex(2*e)),b=flat(POSITION,3*term.vertex(2*e+1));
    real x=D[a]-D[b],y=D[a+1]-D[b+1],z=D[a+2]-D[b+2];
    return sqrt(x*x+y*y+z*z)-rest(e);
  }
  void begin(){
    for(int e=0;e<term.elements;e++){
      int a=term.vertex(2*e),b=term.vertex(2*e+1);
      begin_row(term.rows,e,a,b,D[term.reals+term.elements+e],rest(e),load(e,error(e)),
        real(.25)*rest(e)+travel_of(a)+travel_of(b));
    }
  }
  void primal(int vertex,int from,int to,inout Block block){
    for(int k=from;k<to;k++){
      int entry=N[term.list+k],e=entry>>1;
      if(N[term.rows.idle(e)]!=0)continue;
      int a=flat(POSITION,3*vertex),b=flat(POSITION,3*term.vertex(entry^1));
      real x=D[a]-D[b],y=D[a+1]-D[b+1],z=D[a+2]-D[b+2];
      real l=sqrt(x*x+y*y+z*z);
      if(l==real(0))l=real(1e-12lf);
      real d=l-rest(e),force=row_force(term.rows,e,load(e,d));
      // Tension also resists a sideways turn. Under compression that part
      // of the Hessian is negative, so leave it out.
      real turn=most(real(0),force/l);
      stamp(block,x/l,y/l,z/l,most(real(0),D[term.rows.penalty(e)]*(real(1)+real(5)*growth(e,d))-turn),force);
      block.xx+=turn;block.yy+=turn;block.zz+=turn;
    }
  }
  void dual(bool hard){
    for(int e=0;e<term.elements;e++)if(N[term.rows.idle(e)]==0&&is_hard(term.rows,e)==hard)dual_row(term.rows,e,load(e,error(e)));
  }
};

// Vertices outside a surface, with Coulomb friction along it: a stop along the
// normal and two rows across it whose bounds follow the normal force.
//
// As in the cube solver, the normal is taken once at the step start and the
// distance is linear in the step's movement, so a vertex moving fast cannot
// pass through.
// Reals: per vertex a sample of the surface, for where it will be at the
// step's end: unit normal, signed distance (negative inside), velocity there;
// then per vertex the frame n t1 t2 and each row's error at the step start;
// then friction, margin and size, one each. Whoever drives the solver writes
// the samples before each step.
struct Contact{
  Term term;
  int sample(int e){return term.reals+7*e;}
  int basis(int e){return term.reals+7*term.elements+9*e;}
  int offset(int r){return term.reals+16*term.elements+r;}
  int numbers(){return term.reals+19*term.elements;}
  void begin(){
    real dt=D[DT],friction=D[numbers()],margin=D[numbers()+1],size=D[numbers()+2];
    // Without friction the two rows across have no stiffness at all.
    real across=friction>real(0)?D[INFINITY]:real(0);
    for(int e=0;e<term.elements;e++){
      int i=term.vertex(e),b=basis(e),r=3*e,s=sample(e);
      real x=D[s],y=D[s+1],z=D[s+2];
      D[b]=x;D[b+1]=y;D[b+2]=z;
      D[offset(r)]=D[s+3];
      // Depth that the surface's own movement adds in this step is not an
      // old error: measure that from where the surface was.
      real carried=(x*D[s+4]+y*D[s+5]+z*D[s+6])*dt;
      begin_row(term.rows,r,i,i,D[INFINITY],size,D[offset(r)]+carried,margin+travel_of(i)+size_of(carried));
      for(int row=1;row<3;row++){
        // Unbounded until the normal force is known.
        D[term.rows.upper(r+row)]=D[INFINITY];D[term.rows.lower(r+row)]=-D[INFINITY];
        begin_row(term.rows,r+row,i,i,across,size,real(0),D[INFINITY]);
      }
      if(N[term.rows.idle(r)]!=0)continue;
      // A tangent from the axis least along the normal; t2 completes the frame.
      int axis=size_of(x)<=size_of(y)&&size_of(x)<=size_of(z)?0:size_of(y)<=size_of(z)?1:2;
      real d=D[b+axis],scale=real(1)/sqrt(real(1)-d*d);
      for(int k=0;k<3;k++)D[b+3+k]=((k==axis?real(1):real(0))-d*D[b+k])*scale;
      real u=D[b+3],v=D[b+4],w=D[b+5];
      D[b+6]=y*w-z*v;D[b+7]=z*u-x*w;D[b+8]=x*v-y*u;
      for(int row=1;row<3;row++){
        int t=b+3*row;
        D[offset(r+row)]=-(D[t]*D[s+4]+D[t+1]*D[s+5]+D[t+2]*D[s+6])*dt;
      }
    }
  }
  real error(int e,int row){
    int o=3*term.vertex(e),t=basis(e)+3*row,p=flat(POSITION,o),s=flat(START,o);
    return D[offset(3*e+row)]+D[t]*(D[p]-D[s])+D[t+1]*(D[p+1]-D[s+1])+D[t+2]*(D[p+2]-D[s+2]);
  }
  // Friction bounds from the normal force. Where the two rows together leave
  // the cone, each is bounded by its share of the edge.
  void bound(int e,real normal_force,real u,real v){
    Rows w=term.rows;
    int r=3*e;
    real limit=-normal_force*D[numbers()];
    real a=D[w.penalty(r+1)]*(u-D[w.kept(r+1)])+D[w.lambda(r+1)],b=D[w.penalty(r+2)]*(v-D[w.kept(r+2)])+D[w.lambda(r+2)];
    real scale=sqrt(a*a+b*b);
    bool slides=scale>limit;
    D[w.upper(r+1)]=slides?size_of(a)*limit/scale:limit;
    D[w.upper(r+2)]=slides?size_of(b)*limit/scale:limit;
    D[w.lower(r+1)]=-D[w.upper(r+1)];D[w.lower(r+2)]=-D[w.upper(r+2)];
  }
  void primal(int vertex,int from,int to,inout Block block){
    for(int k=from;k<to;k++){
      int e=N[term.list+k],r=3*e,b=basis(e);
      if(N[term.rows.idle(r)]!=0)continue;
      real force=row_force(term.rows,r,error(e,0));
      stamp(block,D[b],D[b+1],D[b+2],D[term.rows.penalty(r)],force);
      if(N[term.rows.idle(r+1)]!=0)continue;
      real u=error(e,1),v=error(e,2);
      bound(e,force,u,v);
      // Each row's penalty resists even at zero force. Without that, a
      // multiplier left from a blow throws the vertex to and fro every sweep.
      stamp(block,D[b+3],D[b+4],D[b+5],D[term.rows.penalty(r+1)],row_force(term.rows,r+1,u));
      stamp(block,D[b+6],D[b+7],D[b+8],D[term.rows.penalty(r+2)],row_force(term.rows,r+2,v));
    }
  }
  void dual(bool hard){
    if(!hard)return;
    for(int e=0;e<term.elements;e++){
      int r=3*e;
      if(N[term.rows.idle(r)]!=0)continue;
      real n=error(e,0);
      if(N[term.rows.idle(r+1)]==0){
        real u=error(e,1),v=error(e,2);
        bound(e,row_force(term.rows,r,n),u,v);
        dual_row(term.rows,r+1,u);dual_row(term.rows,r+2,v);
      }
      dual_row(term.rows,r,n);
    }
  }
};
