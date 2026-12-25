// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: MIT
// One frame of something that hangs on bones: hair on a head, a skirt on
// hips. Whoever drives the solver writes where the bones are and how long the
// frame is, and nothing else; the arithmetic of a frame is here, so that the
// page and a program of ours cannot differ in it.
//
// The styled shape is how the thing hangs at rest, gravity included. So a
// vertex feels gravity less what its bone at rest already carries, and stays
// exactly where it was styled while the bones stand as they did.
//
// Integers from N[FRAME]: how many bones, shapes and outputs; where the lists of
// each begin; the pull and the contact, if any, that follow the bones; and
// whether the next frame starts afresh.
static const int FRAME=14;
static const int BONES=0,BONE_REALS=1,BINDINGS=2,BINDING_REALS=3,SHAPES=4,SHAPE_BONES=5,SHAPE_REALS=6,
  OUTPUTS=7,OUTPUT_INTEGERS=8,OUTPUT_REALS=9,SETTINGS=10,PULL_TERM=11,CONTACT_TERM=12,AFRESH=13,STEPS_DONE=14;
// Settings: length of the frame, steps per second, the longest frame that is
// solved, how far a bone may go in one, gravity x y z, a push x y z; how much
// of its bone's speed the still air takes from a vertex a second, and the most
// that this may be, as an acceleration.
static const int TIME=0,RATE=1,LONGEST=2,JUMP=3,GRAVITY=4,PUSH=7,AIR=10,AIR_MOST=11;
static int frame,frame_settings;
int part(int k){return N[frame+k];}

// A bone is three lists of 3x4 numbers, rows first: where it was at the end
// of the last frame, where it is to be at the end of this one, now, and a step
// before. After those, per bone, which way was up at rest, as the bone has it.
static const int WAS=0,WILL_BE=1,NOW=2,BEFORE=3;
int bone_at(int list,int bone){return part(BONE_REALS)+12*(list*part(BONES)+bone);}
struct Place{real x,y,z;};
Place turned(int m,real x,real y,real z){
  Place p;
  p.x=D[m]*x+D[m+1]*y+D[m+2]*z;p.y=D[m+4]*x+D[m+5]*y+D[m+6]*z;p.z=D[m+8]*x+D[m+9]*y+D[m+10]*z;
  return p;
}
Place carried(int m,real x,real y,real z){
  Place p=turned(m,x,y,z);
  p.x+=D[m+3];p.y+=D[m+7];p.z+=D[m+11];
  return p;
}
Place turned_back(int m,real x,real y,real z){
  Place p;
  p.x=D[m]*x+D[m+4]*y+D[m+8]*z;p.y=D[m+1]*x+D[m+5]*y+D[m+9]*z;p.z=D[m+2]*x+D[m+6]*y+D[m+10]*z;
  return p;
}
// Per vertex: its place at rest on its bone, and its share of the push.
Place resting(int list,int i){
  int r=part(BINDING_REALS)+4*i;
  return carried(bone_at(list,N[part(BINDINGS)+i]),D[r],D[r+1],D[r+2]);
}

void hang(real dt){
  real gx=D[frame_settings+GRAVITY],gy=D[frame_settings+GRAVITY+1],gz=D[frame_settings+GRAVITY+2];
  real weight=sqrt(gx*gx+gy*gy+gz*gz);
  for(int i=0;i<count;i++){
    int r=part(BINDING_REALS)+4*i,m=bone_at(NOW,N[part(BINDINGS)+i]),o=3*i;
    Place now=resting(NOW,i),before=resting(BEFORE,i);
    D[flat(TARGET,o)]=now.x;D[flat(TARGET,o+1)]=now.y;D[flat(TARGET,o+2)]=now.z;
    D[flat(FRAME_VELOCITY,o)]=(now.x-before.x)/dt;
    D[flat(FRAME_VELOCITY,o+1)]=(now.y-before.y)/dt;
    D[flat(FRAME_VELOCITY,o+2)]=(now.z-before.z)/dt;
    int up=part(BONE_REALS)+48*part(BONES)+3*N[part(BINDINGS)+i];
    Place held=turned(m,D[up]*weight,D[up+1]*weight,D[up+2]*weight);
    real share=D[r+3];
    // The solver's own drag slows a vertex against its bone. This is the wind of
    // going: what hangs on a bone that goes on at one speed trails behind it.
    real vx=D[flat(FRAME_VELOCITY,o)],vy=D[flat(FRAME_VELOCITY,o+1)],vz=D[flat(FRAME_VELOCITY,o+2)];
    real air=D[frame_settings+AIR],most_air=D[frame_settings+AIR_MOST],speed=sqrt(vx*vx+vy*vy+vz*vz);
    if(air*speed>most_air)air=most_air/speed;
    D[flat(ACCELERATION,o)]=gx+held.x+share*D[frame_settings+PUSH]-air*vx;
    D[flat(ACCELERATION,o+1)]=gy+held.y+share*D[frame_settings+PUSH+1]-air*vy;
    D[flat(ACCELERATION,o+2)]=gz+held.z+share*D[frame_settings+PUSH+2]-air*vz;
  }
  if(part(PULL_TERM)>=0){
    Term t=terms[part(PULL_TERM)];
    for(int e=0;e<t.elements;e++)for(int k=0;k<3;k++)D[t.reals+3*e+k]=D[flat(TARGET,3*t.vertex(e)+k)];
  }
}

// A shape is a cone with round ends: two places on its bone, each with a
// radius. Each vertex looks at the shape it is deepest in or nearest to. One
// that was styled inside a shape may stay as deep as it was, but no deeper.
struct Near{int bone;real x,y,z,radius,distance;};
Near nearest(int list,real x,real y,real z){
  Near best;best.distance=D[INFINITY];best.bone=0;best.x=0;best.y=0;best.z=0;best.radius=0;
  for(int s=0;s<part(SHAPES);s++){
    int r=part(SHAPE_REALS)+8*s,bone=N[part(SHAPE_BONES)+s],m=bone_at(list,bone);
    Place q=turned_back(m,x-D[m+3],y-D[m+7],z-D[m+11]);
    real ax=D[r+4]-D[r],ay=D[r+5]-D[r+1],az=D[r+6]-D[r+2],length=ax*ax+ay*ay+az*az;
    real t=length>real(0)?((q.x-D[r])*ax+(q.y-D[r+1])*ay+(q.z-D[r+2])*az)/length:real(0);
    t=most(real(0),least(real(1),t));
    real cx=D[r]+t*ax,cy=D[r+1]+t*ay,cz=D[r+2]+t*az,radius=D[r+3]+t*(D[r+7]-D[r+3]);
    real far=sqrt((q.x-cx)*(q.x-cx)+(q.y-cy)*(q.y-cy)+(q.z-cz)*(q.z-cz))-radius;
    if(far<best.distance){best.distance=far;best.bone=bone;best.x=cx;best.y=cy;best.z=cz;best.radius=radius;}
  }
  return best;
}
void touch(real dt){
  if(part(CONTACT_TERM)<0)return;
  Term t=terms[part(CONTACT_TERM)];
  for(int e=0;e<t.elements;e++){
    int i=t.vertex(e),s=t.reals+7*e;
    real x=D[flat(POSITION,3*i)],y=D[flat(POSITION,3*i+1)],z=D[flat(POSITION,3*i+2)];
    Near n=nearest(NOW,x,y,z);
    Place c=carried(bone_at(NOW,n.bone),n.x,n.y,n.z);
    real dx=x-c.x,dy=y-c.y,dz=z-c.z,l=sqrt(dx*dx+dy*dy+dz*dz);
    if(l<real(1e-9lf)){dx=0;dy=1;dz=0;l=1;}
    D[s]=dx/l;D[s+1]=dy/l;D[s+2]=dz/l;
    // How deep it was styled, at the front of the outputs' reals.
    D[s+3]=n.distance-D[part(OUTPUT_REALS)+i];
    // The surface under the vertex goes with the bone.
    Place q=turned_back(bone_at(NOW,n.bone),x-D[bone_at(NOW,n.bone)+3],y-D[bone_at(NOW,n.bone)+7],z-D[bone_at(NOW,n.bone)+11]);
    Place before=carried(bone_at(BEFORE,n.bone),q.x,q.y,q.z);
    D[s+4]=(x-before.x)/dt;D[s+5]=(y-before.y)/dt;D[s+6]=(z-before.z)/dt;
  }
}

// Put everything where it rests on its bones, standing still.
void settle(){
  for(int k=0;k<12*part(BONES);k++){
    D[bone_at(WAS,0)+k]=D[bone_at(WILL_BE,0)+k];
    D[bone_at(NOW,0)+k]=D[bone_at(WILL_BE,0)+k];
    D[bone_at(BEFORE,0)+k]=D[bone_at(WILL_BE,0)+k];
  }
  for(int i=0;i<count;i++){
    Place p=resting(NOW,i);
    int o=3*i;
    D[flat(POSITION,o)]=p.x;D[flat(POSITION,o+1)]=p.y;D[flat(POSITION,o+2)]=p.z;
    for(int k=o;k<o+3;k++){
      D[flat(OLDER,k)]=D[flat(POSITION,k)];
      D[flat(VELOCITY,k)]=0;D[flat(PREVIOUS_VELOCITY,k)]=0;D[flat(OLDER_VELOCITY,k)]=0;
    }
    D[scalar(STEADY,i)]=0;
    // Shapes at rest are where the bones are, so depths are the styled ones.
    D[part(OUTPUT_REALS)+i]=part(SHAPES)>0?least(real(0),nearest(NOW,p.x,p.y,p.z).distance):real(0);
  }
  for(int t=0;t<term_count;t++)for(int k=0;k<terms[t].rows.count;k++){D[terms[t].rows.penalty(k)]=0;D[terms[t].rows.lambda(k)]=0;}
}

// For whoever draws it: how far each listed place has gone from its rest, on
// its bone at rest. A place lies between two vertices of one bone.
// Per output, integers: the two vertices. Reals: the share of the second.
void tell(){
  int from=part(OUTPUT_REALS)+count,shares=from,out_at=from+part(OUTPUTS);
  for(int k=0;k<part(OUTPUTS);k++){
    int a=N[part(OUTPUT_INTEGERS)+2*k],b=N[part(OUTPUT_INTEGERS)+2*k+1],o=out_at+3*k;
    real w=D[shares+k];
    for(int c=0;c<3;c++)D[o+c]=0;
    for(int turn=0;turn<2;turn++){
      int i=turn==0?a:b,m=bone_at(NOW,N[part(BINDINGS)+i]),r=part(BINDING_REALS)+4*i;
      real share=turn==0?real(1)-w:w;
      Place p=turned_back(m,D[flat(POSITION,3*i)]-D[m+3],D[flat(POSITION,3*i+1)]-D[m+7],D[flat(POSITION,3*i+2)]-D[m+11]);
      D[o]+=share*(p.x-D[r]);D[o+1]+=share*(p.y-D[r+1]);D[o+2]+=share*(p.z-D[r+2]);
    }
  }
}

void run_frame(){
  frame=N[FRAME];frame_settings=part(SETTINGS);
  real time=D[frame_settings+TIME],jump=D[frame_settings+JUMP];
  bool afresh=part(AFRESH)!=0||time>D[frame_settings+LONGEST];
  for(int b=0;b<part(BONES);b++){
    real sum=0;
    for(int k=3;k<12;k+=4){real d=D[bone_at(WILL_BE,b)+k]-D[bone_at(WAS,b)+k];sum+=d*d;}
    if(sum>jump*jump)afresh=true;
  }
  N[frame+STEPS_DONE]=0;
  if(afresh){settle();N[frame+AFRESH]=0;}
  else if(time>real(0)){
    int steps=1;
    while(real(steps)<time*D[frame_settings+RATE]-real(1e-9lf))steps++;
    real dt=time/real(steps);
    D[DT]=dt;
    for(int s=0;s<steps;s++){
      real w=real(s+1)/real(steps);
      for(int k=0;k<12*part(BONES);k++){
        D[bone_at(BEFORE,0)+k]=D[bone_at(NOW,0)+k];
        real a=D[bone_at(WAS,0)+k],b=D[bone_at(WILL_BE,0)+k];
        D[bone_at(NOW,0)+k]=s+1==steps?b:a+(b-a)*w;
      }
      hang(dt);touch(dt);step();
    }
    for(int k=0;k<12*part(BONES);k++)D[bone_at(WAS,0)+k]=D[bone_at(WILL_BE,0)+k];
    N[frame+STEPS_DONE]=steps;
  }
  tell();
}
