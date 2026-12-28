module Studio.ParticleEmitters;
import "particle_stage.ink" as ps;
import "physics_particles.ink" as physics;
import "geometry_math.ink" as m;
import "rig.ink" as r;

// k7-particles. Keep only pool-sized state even when a burst wraps it.
// Every overwritten emission still advances both the RNG and the ID.
record Run {slots:Buffer<ps.Particle>,seed:u32,cursor:u32,count:u32,prior:r.Point,}
record Fan {p:r.Point,cols:List<u32>,kind:String,dir:r.Point,speed:f64,}
fn begin(s:ps.Stage,prior:r.Point)->Run {
    return Run{slots:buffer(s.slots),seed:s.seed,cursor:s.cursor,count:s.pool.n,prior:prior};
}
fn write(q:Run,e:ps.Emission,seed:u32)->Run {
    return Run{..q,slots:q.slots.set(q.cursor,ps.born(e)),cursor:rem_or(q.cursor+1,q.count,0),seed:seed};
}
fn finish(s:ps.Stage,q:Run,n:u32)->ps.Stage {
    return ps.Stage{..s,cursor:q.cursor,slots:q.slots.freeze(),seed:q.seed,issued:s.issued+n,pending:true};
}
fn fallback(x:f64,d:f64)->f64 {return choose(x==0f64,d,x);}
fn grit(f:Fan,a:f64,s:f64,h:f64,life:f64,size:f64)->ps.Emission {
    let p=r.add(f.p,physics.radial(a,0.2f64,0.05f64));
    let v=physics.radial(a,r.mix(0.4f64,1.6f64,s)*fallback(f.speed,1f64),r.mix(0.2f64,0.9f64,h));
    return ps.Emission{..ps.particle(p),cols:f.cols,v:v,life:r.mix(0.35f64,0.8f64,life),size:r.mix(0.06f64,0.13f64,size),
        drag:2.5f64,grow:1.2f64,fade:0.6f64,ride:0.2f64};
}
fn rising(f:Fan,unit:r.Point,h:f64,life:f64,size:f64)->ps.Emission {
    let ash=f.kind=="embers";
    let d=r.scale(unit,choose(ash,0.25f64,0.2f64));
    let y=if ash {r.mix(0.8f64,2f64,h)} else {r.mix(0.5f64,1.1f64,h)};
    let e=ps.Emission{..ps.particle(r.add(f.p,d)),cols:f.cols,v:r.point(d.x,y,d.z)};
    if ash {
        return ps.Emission{..e,life:r.mix(1.2f64,3f64,life),size:r.mix(0.03f64,0.05f64,size),
            grav:-0.6f64,ride:0.8f64,fade:0.4f64};
    }
    return ps.Emission{..e,life:r.mix(1.5f64,2.8f64,life),size:r.mix(0.12f64,0.2f64,size),
        grav:-0.4f64,ride:0.6f64,grow:1.5f64,fade:0.7f64,drag:0.6f64};
}
fn chip(f:Fan,d:r.Point,speed:f64,life:f64,size:f64)->ps.Emission {
    let k=fallback(f.speed,4f64)*r.mix(0.3f64,1f64,speed);
    let v=r.point((d.x+f.dir.x)*k,m.abs(d.y)*k+1.5f64,(d.z+f.dir.z)*k);
    return ps.Emission{..ps.particle(m.mad(f.p,d,0.15f64)),cols:f.cols,v:v,life:r.mix(0.7f64,1.4f64,life),
        size:r.mix(0.05f64,0.1f64,size),grav:16f64,bounce:0.35f64,fade:0.25f64};
}
fn spark(f:Fan,d:r.Point,speed:f64,life:f64)->ps.Emission {
    let v=r.scale(r.add(d,f.dir),fallback(f.speed,6f64)*r.mix(0.4f64,1f64,speed));
    return ps.Emission{..ps.particle(f.p),cols:f.cols,v:v,life:r.mix(0.25f64,0.6f64,life),size:0.035f64,
        grav:14f64,streak:0.03f64,fade:0.5f64,bounce:0.3f64};
}
fn scatter(q:Run,f:Fan)->Run {
    let a=m.rnd(q.seed);
    let b=m.rnd(a.state);
    let c=m.rnd(b.state);
    let d=m.rnd(c.state);
    let angle=a.value*6.283f64;
    let e=m.rnd(d.state);
    if f.kind=="dust" {return write(q,grit(f,angle,b.value,c.value,d.value,e.value),e.state);}
    let v=physics.ball(angle,2f64*b.value-1f64,1f64);
    if f.kind=="sparks" {return write(q,spark(f,v,c.value,d.value),d.state);}
    if f.kind=="chips" {return write(q,chip(f,v,c.value,d.value,e.value),e.state);}
    return write(q,rising(f,v,c.value,d.value,e.value),e.state);
}
fn spray(s:ps.Stage,n:u32,f:Fan)->ps.Stage {
    if n==0 || length(s.slots)==0 {return s;}
    let q=repeat_until(n,begin(s,f.p),fn(done)=>false,fn(i)=>fn(run)=>scatter(run,f));
    return finish(s,q,n);
}
pub fn dust(s:ps.Stage,p:r.Point,n:u32,cols:List<u32>,spread:f64)->ps.Stage {
    return spray(s,n,Fan{p:p,cols:cols,kind:"dust",dir:r.zero(),speed:spread});
}
pub fn sparks(s:ps.Stage,p:r.Point,n:u32,cols:List<u32>,dir:Option<r.Point>,speed:f64)->ps.Stage {
    let d=dir.fold(fn(q)=>q,fn(u)=>r.point(0f64,0.6f64,0f64));
    return spray(s,n,Fan{p:p,cols:cols,kind:"sparks",dir:d,speed:speed});
}
pub fn chips(s:ps.Stage,p:r.Point,n:u32,cols:List<u32>,dir:r.Point,speed:f64)->ps.Stage {
    return spray(s,n,Fan{p:p,cols:cols,kind:"chips",dir:dir,speed:speed});
}
pub fn embers(s:ps.Stage,p:r.Point,n:u32,cols:List<u32>)->ps.Stage {
    return spray(s,n,Fan{p:p,cols:cols,kind:"embers",dir:r.zero(),speed:0f64});
}
pub fn smoke(s:ps.Stage,p:r.Point,n:u32,cols:List<u32>)->ps.Stage {
    return spray(s,n,Fan{p:p,cols:cols,kind:"smoke",dir:r.zero(),speed:0f64});
}
fn ray(q:Run,e:ps.Emission,i:u32,n:u32,k:f64)->Run {
    let a=f64_from_u32(i)/f64_from_u32(n)*6.283f64;
    let seed=q.seed;
    return write(q,ps.Emission{..e,v:physics.radial(a,k,0f64)},seed);
}
pub fn ring(s:ps.Stage,p:r.Point,radius:f64,cols:List<u32>,count:u32,life:f64)->ps.Stage {
    if length(s.slots)==0 {return s;}
    let n=choose(count==0,40,count);
    let ttl=fallback(life,0.5f64);
    let e=ps.Emission{..ps.particle(r.point(p.x,p.y+0.06f64,p.z)),cols:cols,life:ttl,size:0.07f64,
        drag:1.5f64,fade:0.5f64,streak:0.015f64};
    let q=repeat_until(n,begin(s,p),fn(done)=>false,fn(i)=>fn(run)=>ray(run,e,i,n,radius/ttl));
    return finish(s,q,n);
}
fn stick(q:Run,p:r.Point,cols:List<u32>,seed:u32)->Run {
    let d=r.sub(p,q.prior);
    let len=fallback(m.len(d),0.001f64);
    let e=ps.Emission{..ps.particle(m.lerp(q.prior,p,0.5f64)),cols:cols,life:0.22f64,size:0.045f64,
        fixed:true,axis:Some(r.scale(d,1f64/len)),span:len*0.55f64,fade:0.6f64};
    return write(Run{..q,prior:p},e,seed);
}
fn bend(q:Run,p:r.Point,j:f64,cols:List<u32>)->Run {
    let a=m.rnd(q.seed);
    let b=m.rnd(a.state);
    let c=m.rnd(b.state);
    let offset=r.point(r.mix(-j,j,a.value),r.mix(-j,j,b.value),r.mix(-j,j,c.value));
    return stick(q,r.add(p,offset),cols,c.state);
}
pub fn bolt(s:ps.Stage,a:r.Point,b:r.Point,cols:List<u32>,jag:Option<f64>)->ps.Stage {
    if length(s.slots)==0 {return s;}
    let steps=r.max(4f64,-floor(-m.dist(a,b)/0.35f64));
    let n=u32_from_f64(steps).fold(fn(v)=>v,fn(unit)=>4);
    let amp=jag.fold(fn(v)=>v,fn(unit)=>0.35f64);
    let q=repeat_until(n-1,begin(s,a),fn(done)=>false,fn(i)=>fn(run)=>bend(run,
        m.lerp(a,b,f64_from_u32(i+1)/steps),amp*m.sin(r.pi()*(f64_from_u32(i+1)/steps)),cols));
    let seed=q.seed;
    return finish(s,stick(q,b,cols,seed),n);
}
