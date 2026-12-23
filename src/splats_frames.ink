module StudioSplatFrames;
import "rig.ink" as r;
import "geometry_math.ink" as m;

pub fn pose(previous:r.Matrix,current:r.Matrix,alpha:f64)->r.Matrix {
    return r.Matrix{x:m.lerp(previous.x,current.x,alpha),y:m.lerp(previous.y,current.y,alpha),z:m.lerp(previous.z,current.z,alpha)};
}
pub fn symmetric(a:r.Point,b:r.Point)->r.Matrix {
    return r.Matrix{x:a,y:r.point(a.y,b.x,b.y),z:r.point(a.z,b.y,b.z)};
}
pub fn orbit(p:r.Point,c:f64,s:f64)->r.Point {
    return r.point(c*p.x+s*p.z,p.y,c*p.z-s*p.x);
}
fn phase(time:f64,ph:f64,sp:f64,rg:f64)->f64 {
    let tick=time*sp/rg+ph;
    return tick-floor(tick);
}
fn smooth(a:f64,b:f64,x:f64)->f64 {
    let u=r.max(0f64,r.min(1f64,(x-a)/(b-a)));
    return u*u*(3f64-2f64*u);
}
pub fn opacity(kind:f64,a:f64,time:f64,ph:f64,sp:f64,rg:f64)->f64 {
    if kind==1f64 { return a*(0.62f64+0.38f64*m.sin(time*sp+ph)); }
    if kind==7f64 { return a*(0.82f64+0.18f64*m.sin(time*sp+ph)); }
    if rg!=0f64&&(kind==2f64||kind==3f64||kind==15f64) {
        let u=phase(time,ph,sp,rg);
        if kind==2f64 { return a*(1f64-u*u); }
        if kind==3f64 { return a*((1f64-u)*smooth(0f64,0.1f64,u)); }
        return a*(smooth(0f64,0.05f64,u)*(1f64-smooth(0.92f64,1f64,u)));
    }
    return a;
}
pub fn variance(kind:f64,time:f64,ph:f64,sp:f64,rg:f64,ex:f64)->f64 {
    if rg!=0f64&&(kind==2f64||kind==3f64) {
        let base=if kind==3f64 {0.6f64} else {1f64};
        let scale=base+phase(time,ph,sp,rg)*ex;
        return scale*scale;
    }
    return 1f64;
}
pub fn position(kind:f64,p:r.Point,time:f64,ph:f64,sp:f64,rg:f64,ex:f64)->r.Point {
    let t=time*sp;
    if kind==5f64 { return orbit(p,m.cos(t),m.sin(t)); }
    if rg!=0f64&&(kind==2f64||kind==3f64||kind==15f64) {
        let u=phase(time,ph,sp,rg);
        if kind==3f64 { return r.point(p.x+m.sin(u*7f64+ph*50f64)*0.25f64*u,p.y+u*rg,p.z); }
        if kind==15f64 { return r.point(p.x+m.sin(u*11f64+ph*40f64)*ex,p.y-u*rg,p.z+m.cos(u*7f64+ph*23f64)*ex*0.6f64); }
        return r.point(p.x,p.y-u*rg,p.z);
    }
    if kind==6f64 { return r.point(p.x,p.y+m.sin(t+ph)*rg,p.z); }
    if kind==8f64 {
        let flap=0.2f64+0.8f64*m.abs(m.sin(t+ph));
        return r.point(rg+(p.x-rg)*flap,p.y+0.14f64*m.sin(t*0.31f64+ph),ex+(p.z-ex)*flap);
    }
    if kind==9f64 {
        let scale=1f64+rg*m.sin(t+ph-p.y*ex);
        return r.point(p.x*scale,p.y,p.z*scale);
    }
    if kind==10f64 {
        let d=m.len(r.point(p.x,p.z,0f64));
        return r.point(p.x,p.y+rg*r.min(1f64,d*0.22f64)*m.sin(t+d*ex),p.z);
    }
    if kind==11f64 {
        let x=p.x+rg*m.sin(t+p.y*1.3f64+p.z*0.9f64+ph);
        return r.point(x,p.y+rg*0.6f64*m.sin(t*1.3f64+x*1.1f64+ph),p.z);
    }
    if kind==14f64 {
        let spread=rg*r.max(0f64,p.y-ex);
        return r.point(p.x+spread*m.sin(t+ph),p.y,p.z+spread*0.6f64*m.sin(t*0.73f64+ph*1.7f64));
    }
    return p;
}
fn bone(a:r.Transform,p:r.Point)->r.Point { return r.add(r.apply(a.axes,p),a.offset); }
pub fn skin(kind:f64,p:r.Point,time:f64,a:r.Transform,b:r.Transform,w:f64)->r.Point {
    let first=r.scale(bone(a,p),1f64-w);
    let other=if w==0f64 { r.zero() } else { r.scale(bone(b,p),w) };
    let q=r.add(first,other);
    if kind==13f64 {
        let x=q.x+0.022f64*m.sin(time*1.9f64+q.y*1.3f64+q.z*0.9f64+1f64);
        return r.point(x,q.y+0.0132f64*m.sin(time*2.47f64+x*1.1f64+1f64),q.z);
    }
    return q;
}
