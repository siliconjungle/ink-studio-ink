module Studio.AnimationTerrain;
import "animation_control.ink" as c;
import "js_number.ink" as number;
import "js_math.ink" as math;

// A terrain probe suspends the sweep until the scene has answered that one
// query. Short circuits matter for procedural scenes with observable reads.
record XZ {x:f64,z:f64,}
record Query {op:String,next:String,p:XZ,y:f64,}
record Sweep {
    b:c.Body,w:c.Wall,dt:f64,moving:Bool,canClimb:Bool,goal:XZ,ask:Query,
    roof:u32,stride:XZ,left:f64,attempt:u32,blocked:XZ,
    trial:XZ,h:f64,direction:XZ,front:XZ,top:f64,foot:f64,ledge:Bool,climb:f64,
}
fn xz(x:f64,z:f64)->XZ {return XZ{x:x,z:z};}
fn zero()->XZ {return xz(0f64,0f64);}
fn origin(b:c.Body)->XZ {return xz(b.x,b.z);}
fn offset(p:XZ,dir:XZ,k:f64)->XZ {return xz(p.x+dir.x*k,p.z+dir.z*k);}
fn unit(dx:f64,dz:f64)->XZ {
    let length=math.hypot(dx,dz);
    let d=if number.truthy(length) {length} else {1f64};
    return xz(dx/d,dz/d);
}
fn query(s:Sweep,op:String,next:String,p:XZ,y:f64)->Sweep {
    return Sweep{..s,ask:Query{op:op,next:next,p:p,y:y}};
}
fn height(s:Sweep,next:String,p:XZ,y:f64)->Sweep {return query(s,"height",next,p,y);}
fn done(s:Sweep)->Sweep {return query(s,"done","",zero(),0f64);}
fn raised(h:f64,y:f64,d:f64)->Bool {return h>1e8f64||h>y+d;}
fn ledge(s:Sweep)->Sweep {
    var b:c.Body=s.b;
    var caught:Bool=s.ledge;
    if b.ground {b=c.Body{..b,grab:false};}
    if !b.ground && !b.climb && caught && s.climb-b.y>0f64 && s.climb-b.y<=0.5f64 && s.moving {
        b=c.Body{..b,y:s.climb+0.02f64,vy:if b.vy<0f64 {0f64} else {b.vy}};
        caught=false;
    }
    if b.climb {
        if caught && math.abs(s.climb-b.ctop)<0.3f64 && s.moving {b=c.Body{..b,climbT:0.25f64};}
    } else {
        if caught && s.moving && !b.grab && (!b.ground||s.climb-b.y<=0.92f64) {
            b=c.Body{..b,climbT:0.25f64,ctop:s.climb,grab:true};
        }
    }
    b=c.Body{..b,climb:b.climbT>0f64};
    if b.climb {
        b=c.Body{..b,climbT:b.climbT-s.dt,ground:false,vy:0f64,y:math.min(b.ctop+0.05f64,b.y+3.6f64*s.dt)};
    }
    if b.ground {
        if b.gh<b.y-0.5f64 {b=c.Body{..b,ground:false};}
        else {b=c.Body{..b,y:b.gh};}
    }
    return query(Sweep{..s,b:b},"water","water",origin(b),0f64);
}
fn contact(s:Sweep)->Sweep {
    let d=s.blocked;
    if s.b.ground||s.ledge||(d.x==0f64 && d.z==0f64) {return ledge(s);}
    let dir=unit(d.x,d.z);
    return height(Sweep{..s,direction:dir},"contact",offset(origin(s.b),dir,0.45f64),s.b.y+1.5f64);
}
fn test_z(s:Sweep)->Sweep {
    if s.blocked.z==0f64 {return contact(s);}
    return height(s,"z",xz(s.b.x,s.b.z+s.blocked.z*0.45f64),s.b.y+1.5f64);
}
fn test_x(s:Sweep)->Sweep {
    if s.b.ground {return ledge(s);}
    if s.blocked.x==0f64 {return test_z(s);}
    return height(s,"x",xz(s.b.x+s.blocked.x*0.45f64,s.b.z),s.b.y+1.5f64);
}
fn wall_result(s:Sweep,h:f64)->Sweep {
    let mode=s.ask.next;
    if mode=="x" {
        return test_z(if raised(h,s.b.y,1f64) {s} else {Sweep{..s,blocked:xz(0f64,s.blocked.z)}});
    }
    if mode=="z" {
        return contact(if raised(h,s.b.y,1f64) {s} else {Sweep{..s,blocked:xz(s.blocked.x,0f64)}});
    }
    if mode=="contact" {
        if raised(h,s.b.y,1f64) {return query(s,"slick","grip",s.ask.p,0f64);}
        return ledge(s);
    }
    if mode=="grip" {
        if number.truthy(h) {return ledge(s);}
        return ledge(Sweep{..s,w:c.Wall{..s.w,wnx:-s.direction.x,wnz:-s.direction.z,wallT:0.16f64}});
    }
    let wet=if s.b.y<h-0.06f64 {h-s.b.y} else {0f64};
    return done(Sweep{..s,b:c.Body{..s.b,wet:wet}});
}

// Try the full stride, then slide along X, then along Z. Only the first
// successful probe commits a floor height for this substep.
fn trial(s:Sweep,attempt:u32)->Sweep {
    let x=if attempt==2 {s.b.x} else {s.b.x+s.stride.x};
    let z=if attempt==1 {s.b.z} else {s.b.z+s.stride.z};
    let p=xz(x,z);
    return height(Sweep{..s,attempt:attempt,trial:p},"floor",p,s.b.y+1.5f64);
}
fn remember(step:f64,old:f64)->f64 {return if math.abs(step)>1e-5f64 {math.sign(step)} else {old};}
fn reject(s:Sweep)->Sweep {
    if s.attempt==0 {return trial(s,1);}
    if s.attempt==1 {
        let blocked=xz(remember(s.stride.x,s.blocked.x),s.blocked.z);
        return trial(Sweep{..s,blocked:blocked},2);
    }
    let blocked=xz(s.blocked.x,remember(s.stride.z,s.blocked.z));
    return test_x(Sweep{..s,blocked:blocked});
}
fn accept(s:Sweep)->Sweep {
    let b=c.Body{..s.b,x:s.trial.x,z:s.trial.z,gh:s.h};
    let bz=if s.attempt==1 {remember(s.stride.z,s.blocked.z)} else {s.blocked.z};
    let next=Sweep{..s,b:b,left:s.left-1f64,blocked:xz(s.blocked.x,bz)};
    if next.left>0f64 {return trial(next,0);}
    return test_x(next);
}
fn obstacle(s:Sweep)->Sweep {
    if s.h> -1e8f64 && s.canClimb {
        return query(s,"slick","slip",s.front,0f64);
    }
    return reject(s);
}
fn floor_result(s:Sweep,h:f64)->Sweep {
    let mode=s.ask.next;
    let y=s.b.y;
    if mode=="floor" {
        let dir=unit(s.trial.x-s.b.x,s.trial.z-s.b.z);
        let front=offset(s.trial,dir,0.26f64);
        let next=Sweep{..s,h:h,direction:dir,front:front};
        if h< -1e8f64||raised(h,y,0.45f64) {return obstacle(next);}
        return height(next,"front",front,y+1.5f64);
    }
    if mode=="front" {
        if raised(h,y,0.45f64) {return obstacle(s);}
        return accept(s);
    }
    if mode=="slip" {
        if number.truthy(h) {return reject(s);}
        return height(s,"top",s.front,y+1.08f64);
    }
    if mode=="top" {
        return height(Sweep{..s,top:h},"foot",offset(s.front,s.direction,0.3f64),y+0.25f64);
    }
    if mode=="foot" {
        if math.abs(s.top)<1e8f64 && s.top>y+0.45f64 {
            return height(Sweep{..s,foot:h},"under",origin(s.b),s.top+0.3f64);
        }
        return reject(s);
    }
    if h<s.top-0.3f64 && raised(s.foot,y,0.4f64) {
        return reject(Sweep{..s,ledge:true,climb:s.top});
    }
    return reject(s);
}
fn strides(s:Sweep)->Sweep {
    let dx=s.goal.x-s.b.x;
    let dz=s.goal.z-s.b.z;
    let units= -math.hypot(dx,dz)/0.1f64;
    let n=math.max(1f64,-floor(units));
    if !(n>=1f64) {return test_x(s);}
    return trial(Sweep{..s,stride:xz(dx/n,dz/n),left:n},0);
}
fn roof_axis(i:u32)->XZ {
    if i==1 {return xz(0.3f64,0f64);}
    if i==2 {return xz(-0.3f64,0f64);}
    if i==3 {return xz(0f64,0.3f64);}
    if i==4 {return xz(0f64,-0.3f64);}
    return zero();
}
fn ceiling(s:Sweep,i:u32)->Sweep {
    if i>=5 {return strides(s);}
    let p=offset(origin(s.b),roof_axis(i),1f64);
    return height(Sweep{..s,roof:i},"roof",p,s.b.y+1.45f64);
}
fn roof_result(s:Sweep,h:f64)->Sweep {
    let mode=s.ask.next;
    let axis=roof_axis(s.roof);
    let b=s.b;
    if mode=="roof" {
        if !raised(h,b.y,0.55f64) {return ceiling(s,s.roof+1);}
        if s.roof!=0 {return height(s,"low",s.ask.p,b.y+0.5f64);}
    }
    if mode=="low" && !(h<b.y+0.5f64) {return ceiling(s,s.roof+1);}
    if mode=="roof"||mode=="low" {
        return height(s,"opposite",offset(origin(b),axis,-1f64),b.y+1.45f64);
    }
    if mode=="opposite" && s.roof!=0 && !raised(h,b.y,0.55f64) {
        return height(s,"room",offset(origin(b),axis,-1.4f64),b.y+0.5f64);
    }
    if mode=="room" && h<b.y+0.45f64 {
        let shifted=c.Body{..b,x:b.x-axis.x*0.4f64,z:b.z-axis.z*0.4f64};
        return ceiling(Sweep{..s,b:shifted},s.roof+1);
    }
    return strides(Sweep{..s,b:c.Body{..b,vy:-0.5f64}});
}
pub fn start(b:c.Body,w:c.Wall,dt:f64,move:f64,mz:f64,dash:f64,crouch:f64)->Sweep {
    let goal=xz(b.x+b.vx*dt,b.z+b.vz*dt);
    let s=Sweep{b:b,w:w,dt:dt,moving:number.truthy(move)||number.truthy(mz),canClimb:dash<=0f64 && crouch<=0f64,
        goal:goal,ask:Query{op:"",next:"",p:zero(),y:0f64},
        roof:0,stride:zero(),left:0f64,attempt:0,blocked:zero(),trial:zero(),h:0f64,direction:zero(),
        front:zero(),top:0f64,foot:0f64,ledge:false,climb:0f64};
    if !b.ground && !b.climb && b.vy>0f64 {return ceiling(s,0);}
    return strides(s);
}
pub fn answer(s:Sweep,value:f64)->Sweep {
    let mode=s.ask.next;
    if mode=="roof"||mode=="low"||mode=="opposite"||mode=="room" {return roof_result(s,value);}
    if mode=="x"||mode=="z"||mode=="contact"||mode=="grip"||mode=="water" {return wall_result(s,value);}
    return floor_result(s,value);
}
pub fn free(b:c.Body,dt:f64,world:Bool,radius:f64)->c.Body {
    let x=b.x+b.vx*dt;
    let z=b.z+b.vz*dt;
    if !world {
        return c.Body{..b,x:math.max(-5.4f64,math.min(5.4f64,x)),z:math.max(-2.6f64,math.min(2.8f64,z))};
    }
    let d=math.hypot(x,z);
    if d>radius {return c.Body{..b,x:x*(radius/d),z:z*(radius/d)};}
    return c.Body{..b,x:x,z:z};
}
