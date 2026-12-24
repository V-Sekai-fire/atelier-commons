// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// A trial, for the test bench only: the equations of runs.mjs for strands of
// 24 points, several strands in each vector, as WebAssembly. A strand is one
// run. Places are kept as movement from the styled shape, so that single
// precision has its digits where they matter.
//
// -DREAL=double gives the same arithmetic two strands at a time.
#ifndef REAL
#define REAL float
#endif
typedef REAL V __attribute__((vector_size(16)));
typedef __typeof__((V){0}<(V){0}) Mask;
#define LANES ((int)(16/sizeof(REAL)))
#define EXPORT(name) __attribute__((export_name(#name))) name
enum{POINTS=24,HELD=2,STRANDS=480,BLOCKS=STRANDS/(16/sizeof(REAL)),ROWS=3*(POINTS-HELD),WIDTH=8,ROOM=9,CELLS=48};

typedef float F4 __attribute__((vector_size(16)));
typedef double D2 __attribute__((vector_size(16)));
static inline V root(V a){return sizeof(REAL)==4?(V)__builtin_wasm_sqrt_f32x4((F4)a):(V)__builtin_wasm_sqrt_f64x2((D2)a);}
static inline V pick(Mask m,V a,V b){return (V)(((Mask)a&m)|((Mask)b&~m));}
static inline V larger(V a,V b){return pick(a>b,a,b);}
static inline V smaller(V a,V b){return pick(a<b,a,b);}
static inline V all(REAL x){return x-(V){0};}

typedef struct{V x,y,z;}P;
static inline P plus(P a,P b){return (P){a.x+b.x,a.y+b.y,a.z+b.z};}
static inline P less(P a,P b){return (P){a.x-b.x,a.y-b.y,a.z-b.z};}
static inline P times(P a,V s){return (P){a.x*s,a.y*s,a.z*s};}
static inline V dot(P a,P b){return a.x*b.x+a.y*b.y+a.z*b.z;}
static inline P cross(P a,P b){return (P){a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}

// Set by the host: the styled shape, strands one after another, metres; the
// pull of each point and the bending stiffness of each strand, per unit mass.
REAL shape[STRANDS*POINTS*3],pulls[STRANDS*POINTS],bending[STRANDS];
// For each cell of a grid about the head, the plane that is its surface near
// there: unit normal, then the distance of the cell's middle to the surface.
float head[CELLS*CELLS*CELLS][4];
// See `enum` in kernel.mjs for the order.
REAL input[24];
REAL output[STRANDS*POINTS*3];

typedef struct{
  P styled,moved,older,speed,older_speed,previous_speed;
  P edge,tangent,curve;       // styled edge from the point before, chord and bend
  V rest,before,after,middle,stiffness,pull,along,sine_y,cosine_y,sine_i,cosine_i;
}Point;
static Point points[BLOCKS][POINTS];
static int steps;

REAL *EXPORT(shape_at)(void){return shape;}
REAL *EXPORT(pulls_at)(void){return pulls;}
REAL *EXPORT(bending_at)(void){return bending;}
float *EXPORT(head_at)(void){return head[0];}
REAL *EXPORT(input_at)(void){return input;}
REAL *EXPORT(output_at)(void){return output;}
int EXPORT(real_size)(void){return sizeof(REAL);}

// waves: sine and cosine of the wind's phase at each point, four a point.
REAL waves[STRANDS*POINTS*4];
REAL *EXPORT(waves_at)(void){return waves;}

void EXPORT(start)(int strands){
  steps=0;
  for(int b=0;b*LANES<strands;b++)for(int j=0;j<POINTS;j++){
    Point *q=&points[b][j];
    *q=(Point){0};
    for(int l=0;l<LANES;l++){
      int i=(b*LANES+l)*POINTS+j;
      q->styled.x[l]=shape[3*i];q->styled.y[l]=shape[3*i+1];q->styled.z[l]=shape[3*i+2];
      q->pull[l]=pulls[i];q->stiffness[l]=bending[b*LANES+l];q->along[l]=(REAL)j/(POINTS-1);
      q->sine_y[l]=waves[4*i];q->cosine_y[l]=waves[4*i+1];q->sine_i[l]=waves[4*i+2];q->cosine_i[l]=waves[4*i+3];
    }
  }
  for(int b=0;b*LANES<strands;b++){
    Point *q=points[b];
    for(int j=1;j<POINTS;j++){
      q[j].edge=less(q[j].styled,q[j-1].styled);
      q[j].rest=root(dot(q[j].edge,q[j].edge));
    }
    for(int j=1;j<POINTS-1;j++){
      q[j].before=1/q[j].rest;q[j].after=1/q[j+1].rest;q[j].middle=-q[j].before-q[j].after;
      q[j].stiffness=q[j].stiffness*2/(q[j].rest+q[j+1].rest);
      P chord=less(q[j+1].styled,q[j-1].styled);
      q[j].tangent=times(chord,1/root(dot(chord,chord)));
      q[j].curve=less(times(q[j+1].edge,q[j].after),times(q[j].edge,q[j].before));
    }
  }
}

// The surface near each lane's place, from the one cell that holds it.
static inline V surface(P place,REAL cell,const REAL *middle,P *normal){
  V plane[4];
  for(int l=0;l<LANES;l++){
    int at[3];
    REAL p[3]={place.x[l],place.y[l],place.z[l]};
    for(int d=0;d<3;d++){
      int i=(int)((p[d]-middle[d])/cell+CELLS/2);
      at[d]=i<0?0:i>CELLS-1?CELLS-1:i;
    }
    const float *s=head[(at[2]*CELLS+at[1])*CELLS+at[0]];
    REAL gap=s[3];
    for(int d=0;d<3;d++){
      plane[d][l]=s[d];
      gap+=s[d]*(p[d]-middle[d]-((REAL)at[d]+(REAL).5-CELLS/2)*cell);
    }
    plane[3][l]=gap;
  }
  *normal=(P){plane[0],plane[1],plane[2]};
  return plane[3];
}

static void step_block(Point *q,int sweeps){
  const REAL dt=input[0],drag=input[1],past=steps>=2?(REAL)1/3:0,h=dt*(1-past);
  const V rigid=all(input[2]),stop=all(input[3]),mass=all((1+drag*h)/(h*h)),inverse_resistance=all(1/(1+drag*h));
  const V zero={0},one=all(1),shake=all(input[4]),wind=all(input[11]);
  const P force={all(input[5]),all(input[6]),all(input[7])},turn={all(input[8]),all(input[9]),all(input[10])};
  const V sine4=all(input[12]),cosine4=all(input[13]),sine6=all(input[14]),cosine6=all(input[15]);
  const REAL *middle=input+16,cell=input[19];
  const P center={all(middle[0]),all(middle[1]),all(middle[2])};
  P aim[POINTS],from[POINTS],place[POINTS],normal[POINTS];
  V gap[POINTS];
  for(int j=0;j<HELD;j++)place[j]=(P){zero,zero,zero};
  for(int j=HELD;j<POINTS;j++){
    Point *o=q+j;
    from[j]=plus(o->moved,times(less(o->moved,o->older),all(past)));
    P speed=plus(o->speed,times(less(o->speed,o->older_speed),all(past)));
    P guess=plus(from[j],times(speed,h*inverse_resistance));
    P load=force;
    load.x+=shake*((REAL).6+2*o->along)+wind*(13+5*(sine4*o->cosine_y+cosine4*o->sine_y));
    load.z+=wind*4*(sine6*o->cosine_i+cosine6*o->sine_i);
    load=plus(load,cross(turn,less(plus(o->styled,guess),center)));
    // Begin with the share of the load that the last step let act.
    V weight=dot(less(o->speed,o->previous_speed),load)/(dt*(dot(load,load)+(REAL)1e-20));
    weight=larger(zero,smaller(one,weight));
    P pushed=times(load,h*h*inverse_resistance);
    aim[j]=plus(guess,pushed);
    place[j]=plus(guess,times(pushed,weight));
    gap[j]=surface(plus(o->styled,place[j]),cell,middle,&normal[j]);
    gap[j]=gap[j]-dot(normal[j],place[j]);
    o->older=o->moved;o->older_speed=o->speed;o->previous_speed=o->speed;
  }
  // The lower triangle of the band, the diagonal last in each row. Three
  // points of room on both sides take what belongs to the held points, and
  // let every loop below run its full length: what it reads there is zero.
  V room[(ROWS+2*ROOM)*(WIDTH+1)],right_room[ROWS+2*ROOM],inverse_room[ROWS+2*ROOM];
  V *band=room+ROOM*(WIDTH+1),*right=right_room+ROOM,*inverse=inverse_room+ROOM;
#define AT(j,k,c,d) band[(3*((j)-HELD)+(c))*(WIDTH+1)+WIDTH-3*((j)-(k))-(c)+(d)]
#define FORCE(j,f) do{V *r=right+3*((j)-HELD);P t=f;r[0]-=t.x;r[1]-=t.y;r[2]-=t.z;}while(0)
  for(int sweep=0;sweep<sweeps;sweep++){
    __builtin_memset(room,0,sizeof room);
    __builtin_memset(right_room,0,sizeof right_room);
    __builtin_memset(inverse_room,0,sizeof inverse_room);
    for(int j=HELD;j<POINTS;j++){
      const Point *o=q+j;
      V diagonal=mass+o->pull;
      FORCE(j,plus(times(less(place[j],aim[j]),mass),times(place[j],o->pull)));
      V depth=gap[j]+dot(normal[j],place[j]);
      V push=pick(depth<zero,stop,zero);
      P n=normal[j],pushed=times(n,push);
      FORCE(j,times(pushed,depth));
      AT(j,j,0,0)+=diagonal+pushed.x*n.x;AT(j,j,1,1)+=diagonal+pushed.y*n.y;AT(j,j,2,2)+=diagonal+pushed.z*n.z;
      AT(j,j,1,0)+=pushed.x*n.y;AT(j,j,2,0)+=pushed.x*n.z;AT(j,j,2,1)+=pushed.y*n.z;
      // Length, from the point before.
      P d=less(place[j],place[j-1]),e=plus(o->edge,d);
      V l=root(dot(e,e)),error=(2*dot(o->edge,d)+dot(d,d))/(l+o->rest);
      V tension=rigid*error/l,across=larger(zero,tension),k=larger(zero,rigid-across)/(l*l);
      P f=times(e,tension),s=times(e,k);
      V xx=s.x*e.x+across,yy=s.y*e.y+across,zz=s.z*e.z+across,xy=s.x*e.y,xz=s.x*e.z,yz=s.y*e.z;
      FORCE(j,f);
      AT(j,j,0,0)+=xx;AT(j,j,1,1)+=yy;AT(j,j,2,2)+=zz;AT(j,j,1,0)+=xy;AT(j,j,2,0)+=xz;AT(j,j,2,1)+=yz;
      FORCE(j-1,times(f,all(-1)));
      AT(j-1,j-1,0,0)+=xx;AT(j-1,j-1,1,1)+=yy;AT(j-1,j-1,2,2)+=zz;AT(j-1,j-1,1,0)+=xy;AT(j-1,j-1,2,0)+=xz;AT(j-1,j-1,2,1)+=yz;
      if(j>HELD){
        AT(j,j-1,0,0)-=xx;AT(j,j-1,0,1)-=xy;AT(j,j-1,0,2)-=xz;
        AT(j,j-1,1,0)-=xy;AT(j,j-1,1,1)-=yy;AT(j,j-1,1,2)-=yz;
        AT(j,j-1,2,0)-=xz;AT(j,j-1,2,1)-=yz;AT(j,j-1,2,2)-=zz;
      }
    }
    // Bending about the styled curve, turned to the present chord, and the
    // force on the chord's ends because that curve turns.
    for(int j=1;j<POINTS-1;j++){
      const Point *o=q+j;
      P chord=less(plus(q[j+1].styled,place[j+1]),plus(q[j-1].styled,place[j-1]));
      V shorter=1/root(dot(chord,chord));
      P u=times(chord,shorter),t=o->tangent,x=o->curve,axis=cross(t,u);
      V c=dot(t,u),share=1/(1+c),s=dot(axis,x)*share;
      P styled=plus(plus(times(x,c-1),cross(axis,x)),times(axis,s));
      P bent=plus(plus(times(place[j-1],o->before),times(place[j],o->middle)),times(place[j+1],o->after));
      P f=times(less(bent,styled),o->stiffness);
      V twist=dot(f,axis)*share;
      P a=plus(plus(times(t,dot(f,x)),cross(cross(x,f),t)),plus(times(cross(f,t),s),times(less(cross(x,t),times(t,s)),twist)));
      P swing=times(less(a,times(u,dot(u,a))),shorter);
      V ka=o->stiffness*o->before,km=o->stiffness*o->middle,kc=o->stiffness*o->after;
      if(j-1>=0&&j+1>=HELD){
        FORCE(j+1,less(times(f,o->after),swing));
        for(int d=0;d<3;d++)AT(j+1,j+1,d,d)+=kc*o->after;
      }
      if(j>=HELD){
        FORCE(j,times(f,o->middle));
        for(int d=0;d<3;d++){AT(j,j,d,d)+=km*o->middle;AT(j+1,j,d,d)+=kc*o->middle;}
      }
      if(j-1>=HELD){
        FORCE(j-1,plus(times(f,o->before),swing));
        for(int d=0;d<3;d++){AT(j-1,j-1,d,d)+=ka*o->before;AT(j,j-1,d,d)+=km*o->before;AT(j+1,j-1,d,d)+=kc*o->before;}
      }
    }
    // Clear what the held points left in the room in front.
    for(int i=0;i<ROOM*(WIDTH+1);i++)room[i]=zero;
    for(int i=0;i<ROOM;i++)right_room[i]=zero;
    // L D L^T of the band in place. Column c of a row is c-WIDTH from its
    // diagonal; the row of that column has it WIDTH-c further along.
    for(int i=0;i<ROWS;i++){
      V *row=band+i*(WIDTH+1),scaled[WIDTH];
      #pragma clang loop unroll(full)
      for(int c=1;c<WIDTH;c++){
        const V *other=band+(i-WIDTH+c)*(WIDTH+1)+WIDTH-c;
        V value=row[c];
        #pragma clang loop unroll(full)
        for(int k=0;k<c;k++)value-=row[k]*other[k];
        row[c]=value;
      }
      V diagonal=row[WIDTH],answer=right[i];
      #pragma clang loop unroll(full)
      for(int c=0;c<WIDTH;c++){
        scaled[c]=row[c]*inverse[i-WIDTH+c];
        diagonal-=scaled[c]*row[c];
        answer-=scaled[c]*right[i-WIDTH+c];
        row[c]=scaled[c];
      }
      inverse[i]=1/diagonal;right[i]=answer;
    }
    for(int i=ROWS-1;i>=0;i--){
      V x=right[i]*inverse[i];
      #pragma clang loop unroll(full)
      for(int c=1;c<=WIDTH;c++)x-=band[(i+c)*(WIDTH+1)+WIDTH-c]*right[i+c];
      right[i]=x;
    }
    for(int j=HELD;j<POINTS;j++){const V *r=right+3*(j-HELD);place[j]=plus(place[j],(P){r[0],r[1],r[2]});}
  }
  const REAL second=3*past/h,first=(1-3*past)/dt;
  for(int j=HELD;j<POINTS;j++){
    q[j].speed=plus(times(less(place[j],from[j]),all(second)),times(less(place[j],q[j].moved),all(first)));
    q[j].moved=place[j];
  }
}

void EXPORT(step)(int strands,int sweeps){
  for(int b=0;b*LANES<strands;b++)step_block(points[b],sweeps);
  steps++;
}
void EXPORT(write)(int strands){
  for(int b=0;b*LANES<strands;b++)for(int j=0;j<POINTS;j++)for(int l=0;l<LANES;l++){
    P p=points[b][j].moved;
    REAL *o=output+3*((b*LANES+l)*POINTS+j);
    o[0]=p.x[l];o[1]=p.y[l];o[2]=p.z[l];
  }
}
void *memset(void *to,int value,unsigned long n){for(unsigned char *p=to;n--;)*p++=value;return to;}
