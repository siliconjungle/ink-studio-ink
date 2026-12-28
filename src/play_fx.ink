module Studio.PlayFx;

import "rig.ink" as r;
import "marks.ink" as marks;
import "splat_builder.ink" as builder;
import "js_math.ink" as math;
import "js_number.ink" as number;

// kg-play.js loose splats. Bind by row, leaving the world buffer with
// the caller so other systems can edit their own slots between updates.
record Particle {
    kind:u32, life:f64, duration:f64, p:r.Point, v:r.Point, gravity:f64,
    width:f64, extent:f64, keep:Bool, rgb:u32, angle:f64, inner:f64, outer:f64,
}
record Pool {
    total:u32, start:u32, cursor:u32, colors:List<u32>, slots:Buffer<Particle>,
}
record Reservation { scene:builder.Builder, pool:Pool, }
record Frame { pool:Pool, data:Buffer<f32>, valid:Bool, }
fn empty()->Particle {
    return Particle{kind:0,life:0f64,duration:0f64,p:r.zero(),v:r.zero(),gravity:0f64,
        width:0f64,extent:0f64,keep:false,rgb:0,angle:0f64,inner:0f64,outer:0f64};
}

// Bound both reservation and the worst-case scan of a saturated pool.
pub fn fx(b:builder.Builder,count:u32)->Reservation {
    let size=if count<=65536 {count} else {0};
    let start=b.count;
    let settings=b.settings;
    let colors=settings.palette.map_indexed(fn(i)=>fn(h)=>builder.swatch(settings,i,3f64).rgb);
    let paint=builder.Paint{..builder.swatch(settings,14,3f64),flags:48};
    var scene:builder.Builder=b;
    var i:u32=0;
    while i<size limit 65536 {
        scene=builder.iso(scene,r.point(0f64,-50f64,0f64),0.05f64,paint);
        i=i+1;
    }
    let pool=Pool{total:size,start:start,cursor:0,colors:colors,slots:buffer_fill(size,empty())};
    return Reservation{scene:scene,pool:pool};
}
pub fn bind(q:Pool,start:u32)->Pool {return Pool{..q,start:start};}
pub fn clear(q:Pool)->Pool {return Pool{..q,slots:buffer_fill(q.total,empty())};}
fn emit(q:Pool,index:u32,p:Particle)->Pool {
    if q.total==0 {return q;}
    var chosen:u32=q.cursor;
    var k:u32=0;
    while k<q.total limit 65536 {
        let i=rem_or(q.cursor+k,q.total,0);
        if q.slots.at_or(i,empty()).life<=0f64 {chosen=i;k=q.total;} else {k=k+1;}
    }
    let row=Particle{..p,duration:p.life,rgb:q.colors.at_or(index,0)};
    return Pool{..q,slots:q.slots.set(chosen,row),cursor:rem_or(chosen+1,q.total,0)};
}
fn loose(p:r.Point,v:r.Point,life:f64)->Particle {
    return Particle{..empty(),kind:1,p:p,v:v,width:0.03f64,extent:0.09f64,life:life,duration:life};
}
pub fn mote(q:Pool,p:r.Point,v:r.Point,index:u32,life:f64)->Pool {
    return emit(q,index,loose(p,v,life));
}
pub fn flash(q:Pool,p:r.Point,index:u32,size:f64,life:f64)->Pool {
    let duration=if life==0f64 {0.12f64} else {life};
    return emit(q,index,Particle{..empty(),p:p,width:size,life:duration,kind:3});
}
pub fn rain(q:Pool,p:r.Point,index:u32)->Pool {
    return emit(q,index,Particle{..empty(),kind:1,p:p,v:r.point(-2f64,-16f64,1f64),
        width:0.022f64,extent:0.34f64,life:0.48f64,keep:true});
}
// Random arguments are caller-supplied uniform draws in original order.
pub fn flake(q:Pool,p:r.Point,draws:r.Point)->Pool {
    let v=r.point(draws.x-0.5f64,-2.2f64,draws.y-0.5f64);
    return emit(q,14,Particle{..empty(),p:p,v:v,life:3.2f64,width:r.mix(0.03f64,0.05f64,draws.z)});
}
fn tau()->f64 {return 6.283185307179586f64;}
pub fn ring(q:Pool,p:r.Point,index:u32,inner:f64,outer:f64,life:f64,count:u32,width:f64,draw:f64)->Pool {
    let w=if width==0f64 {0.035f64} else {width};
    let row=Particle{..empty(),p:p,life:life,inner:inner,outer:outer,width:w,extent:f64_from_u32(count),kind:2};
    var pool:Pool=q;
    var i:u32=0;
    while i<count limit 65536 {
        let angle=draw*tau()+f64_from_u32(i)/row.extent*tau();
        pool=emit(pool,index,Particle{..row,angle:angle});
        i=i+1;
    }
    return pool;
}

record Shape {p:r.Point,c:marks.Covariance,}
fn ripple(p:Particle,u:f64)->Shape {
    let radius=r.mix(p.inner,p.outer,1f64-(1f64-u)*(1f64-u));
    let c=math.cos(p.angle);
    let s=math.sin(p.angle);
    let w=p.width*(1f64-u*0.85f64);
    let l=r.max(w,radius*tau()/p.extent*0.36f64);
    let d=l*l-w*w;
    let cov=marks.covariance(w*w+d*s*s,0f64,-d*s*c,w*w*0.3f64,0f64,w*w+d*c*c);
    return Shape{p:r.add(p.p,r.point(c*radius,0f64,s*radius)),c:cov};
}
record Streak {center:r.Point,axis:r.Point,width:f64,extent:f64,covariance:marks.Covariance,}
fn streak(p:Particle,u:f64)->Streak {
    let w=if p.keep {p.width} else {p.width*(1f64-u)};
    let l=if p.keep {p.extent} else {r.max(w,p.extent*(1f64-u*0.5f64))};
    let mark=marks.axial_mark(p.v,l,w).fold(fn(a)=>a,
        fn(issue)=>marks.AxialMark{normal:r.zero(),covariance:marks.round_mark(w)});
    return Streak{center:p.p,axis:mark.normal,width:w,extent:l,covariance:mark.covariance};
}
fn phase(p:Particle)->f64 {return r.min(1f64,1f64-p.life/p.duration);}
// A retained emitter can reconstruct a gravity-free mote at its current
// age without replaying prior frames or materialising a scratch world.
record MoteFrame {center:r.Point,velocity:r.Point,phase:f64,}
// For renderers that reconstruct the axial footprint on the GPU.
// Keep the last crossing frame, with phase 1, just like update().
pub fn moteFrame(p:r.Point,v:r.Point,life:f64,age:f64)->MoteFrame {
    let q=step(loose(p,v,life),age);
    return MoteFrame{center:q.p,velocity:q.v,phase:phase(q)};
}
pub fn moteAt(p:r.Point,v:r.Point,life:f64,age:f64)->Streak {
    let q=moteFrame(p,v,life,age);
    return streak(loose(q.center,q.velocity,life),q.phase);
}
fn shape(p:Particle)->Shape {
    let u=phase(p);
    if p.kind==2 {return ripple(p,u);}
    if p.kind==1 {
        let s=streak(p,u);
        return Shape{p:s.center,c:s.covariance};
    }
    let scale=if p.kind==3 {(1f64-u)*(1f64-u)} else {1f64-u*0.8f64};
    return Shape{p:p.p,c:marks.round_mark(p.width*scale)};
}
fn step(p:Particle,dt:f64)->Particle {
    let v=r.point(p.v.x,p.v.y-p.gravity*dt,p.v.z);
    return Particle{..p,v:v,p:r.add(p.p,r.scale(v,dt)),life:p.life-dt};
}
fn write(data:Buffer<f32>,at:u32,p:Particle)->Buffer<f32> {
    let a=shape(p);
    let words=[a.p.x,a.p.y,a.p.z,3f64,a.c.first.x,a.c.first.y,a.c.first.z,
        f64_from_u32(p.rgb),a.c.rest.x,a.c.rest.y,a.c.rest.z];
    var out:Buffer<f32>=data;
    for i in 0..11 {out=out.set(at+i,f32_from_f64(words.at_or(i,0f64)));}
    return out;
}
pub fn update(q:Pool,data:Buffer<f32>,dt:f64)->Frame {
    let rows=quot_or(data.len(),16,0);
    if q.total==0 || q.start>rows || q.total>rows-q.start {return Frame{pool:q,data:data,valid:false};}
    var slots:Buffer<Particle>=q.slots;
    var out:Buffer<f32>=data;
    var i:u32=0;
    while i<q.total limit 65536 {
        let p=slots.at_or(i,empty());
        let at=(q.start+i)*16;
        // An effect that expires during this tick still draws its endpoint.
        if p.life<=0f64 {out=out.set(at+1,-50.0).set(at+3,0.0);}
        else {
            let next=step(p,dt);
            slots=slots.set(i,next);
            out=write(out,at,next);
        }
        i=i+1;
    }
    return Frame{pool:Pool{..q,slots:slots},data:out,valid:true};
}

// One record per particle; fields follow Math.random consumption order.
record Spray {angle:f64,speed:f64,life:f64,rise:f64,width:f64,}
record Spark {spray:Spray,extent:f64,}
pub fn drops(q:Pool,p:r.Point,index:u32,speed:f64,up:f64,draws:List<Spray>)->Pool {
    let lift=if up==0f64 {3f64} else {up};
    var pool:Pool=q;
    for d in draws {
        let a=d.angle*tau();
        let flat=r.point(math.cos(a),0f64,math.sin(a));
        let center=r.add(p,r.scale(flat,0.1f64));
        let rise=r.mix(0.6f64,1f64,d.rise)*lift;
        let v=r.add(r.scale(flat,r.mix(0.3f64,1f64,d.speed)*speed),r.point(0f64,rise,0f64));
        let row=Particle{..empty(),p:center,v:v,life:r.mix(0.3f64,0.55f64,d.life),
            width:r.mix(0.035f64,0.06f64,d.width),gravity:12f64};
        pool=emit(pool,index,row);
    }
    return pool;
}
pub fn sparks(q:Pool,p:r.Point,index:u32,speed:f64,lean:Option<r.Point>,draws:List<Spark>)->Pool {
    let k=if lean==None {0f64} else {0.7f64};
    let dir=lean.fold(fn(v)=>v,fn(unit)=>r.zero());
    var pool:Pool=q;
    for draw in draws {
        let d=draw.spray;
        let a=d.angle*tau();
        let v=r.mix(0.5f64,1f64,d.speed)*speed;
        let velocity=r.point((math.cos(a)*(1f64-k)+dir.x*k)*v,r.mix(-0.2f64,0.9f64,d.rise)*v*0.6f64,
            (math.sin(a)*(1f64-k)+dir.z*k)*v);
        let row=Particle{..empty(),kind:1,p:p,v:velocity,life:r.mix(0.14f64,0.3f64,d.life),
            width:r.mix(0.035f64,0.06f64,d.width),gravity:9f64,extent:r.mix(0.12f64,0.26f64,draw.extent)};
        pool=emit(pool,index,row);
    }
    return pool;
}

record Bolt {color:u32,core:Option<u32>,life:f64,width:f64,forks:i32,}
record Axes {delta:r.Point,d:f64,u:r.Point,v:r.Point,}
record Arc {pool:Pool,consumed:u32,valid:Bool,}
fn distance(v:r.Point)->f64 {
    let d=math.hypot_all([v.x,v.y,v.z]);
    return if d==0f64 {0.001f64} else {d};
}
fn axes(delta:r.Point)->Axes {
    let d=distance(delta);
    let l=math.hypot(delta.x,delta.z);
    let u=if l<0.001f64 {r.point(1f64,0f64,0f64)} else {r.point(-delta.z/l,0f64,delta.x/l)};
    return Axes{delta:delta,d:d,u:u,v:r.scale(r.cross(delta,u),1f64/d)};
}
fn segment(q:Pool,a:r.Point,b:r.Point,style:Bolt,w:f64)->Pool {
    let v=r.sub(b,a);
    let d=distance(v);
    let life=if style.life==0f64 {0.14f64} else {style.life};
    let row=Particle{..empty(),kind:1,keep:true,p:r.scale(r.add(a,b),0.5f64),v:r.scale(v,0.02f64/d),
        width:w,extent:d/2f64+0.05f64,life:life};
    let core=style.core.fold(fn(index)=>index,fn(unit)=>14);
    return emit(emit(q,style.color,row),core,Particle{..row,width:w*0.45f64});
}
fn kink(frame:Axes,t:f64,sign:f64,bend:Bool,x:f64,y:f64)->r.Point {
    let env=if bend {r.min(frame.d*0.16f64,0.2f64+0.5f64*math.sin(t*3.141592653589793f64))} else {0f64};
    let first=sign*r.mix(0.4f64,1f64,x)*0.5f64*env;
    let second=(y-0.5f64)*0.45f64*env;
    return r.add(r.scale(frame.u,first),r.scale(frame.v,second));
}
fn branch(frame:Axes,sign:f64,tape:List<f64>,at:u32)->r.Point {
    let l=r.mix(0.45f64,0.95f64,tape.at_or(at,0f64));
    let spread=r.point(frame.v.x*r.mix(-0.4f64,0.4f64,tape.at_or(at+1,0f64)),
        frame.v.y*r.mix(-0.4f64,0.6f64,tape.at_or(at+2,0f64)),
        frame.v.z*r.mix(-0.4f64,0.4f64,tape.at_or(at+3,0f64)));
    let along=r.add(r.scale(frame.delta,0.5f64/frame.d),r.scale(frame.u,sign*0.85f64));
    return r.scale(r.add(along,spread),l);
}
// Count the conditional fork draws before changing any slot. A caller
// supplying a stream can advance exactly consumed words, or retry intact.
fn required(n:u32,forks:i32,tape:List<f64>)->u32 {
    var at:u32=1;
    var i:u32=1;
    while i<=n limit 65536 {
        at=at+2;
        if i<n && forks!=0 && forks!= -1 {
            let split=tape.at_or(at,1f64)<0.3f64;
            at=at+1;
            if split {at=at+4;}
        }
        i=i+1;
    }
    return at;
}
pub fn arc(q:Pool,a:r.Point,b:r.Point,style:Bolt,tape:List<f64>)->Arc {
    let frame=axes(r.sub(b,a));
    let size=r.max(3f64,ceil(frame.d/0.55f64));
    if !(size<=65536f64) {return Arc{pool:q,consumed:0,valid:false};}
    let n=number.uint32(size);
    let need=required(n,style.forks,tape);
    if length(tape)<need {return Arc{pool:q,consumed:0,valid:false};}
    return bolt(q,a,frame,style,tape,n);
}
record Branch {pool:Pool,at:u32,}
fn fork(q:Pool,frame:Axes,p:r.Point,sign:f64,style:Bolt,tape:List<f64>,at:u32,w:f64)->Branch {
    if tape.at_or(at,1f64)>=0.3f64 {return Branch{pool:q,at:at+1};}
    let tip=r.add(p,branch(frame,sign,tape,at+1));
    return Branch{pool:segment(q,p,tip,style,w*0.55f64),at:at+5};
}
fn bolt(q:Pool,a:r.Point,frame:Axes,style:Bolt,tape:List<f64>,n:u32)->Arc {
    let w=if style.width==0f64 {0.06f64} else {style.width};
    var pool:Pool=q;
    var prev:r.Point=a;
    var sign:f64=if tape.at_or(0,0f64)<0.5f64 {-1f64} else {1f64};
    var at:u32=1;
    var i:u32=1;
    while i<=n limit 65536 {
        let t=f64_from_u32(i)/f64_from_u32(n);
        let delta=kink(frame,t,sign,i<n && style.forks!= -1,tape.at_or(at,0f64),tape.at_or(at+1,0f64));
        at=at+2;
        let p=r.add(r.add(a,r.scale(frame.delta,t)),delta);
        pool=segment(pool,prev,p,style,w);
        if i<n && style.forks!=0 && style.forks!= -1 {
            let f=fork(pool,frame,p,sign,style,tape,at,w);
            pool=f.pool;
            at=f.at;
        }
        prev=p;
        sign= -sign;
        i=i+1;
    }
    return Arc{pool:pool,consumed:at,valid:true};
}
