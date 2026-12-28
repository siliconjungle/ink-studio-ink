module Studio.ParticleStage;

import "rig.ink" as r;
import "splat_builder.ink" as builder;
import "splats_frames.ink" as frames;
import "animation_stage.ink" as clock;
import "physics_particles.ink" as physics;
import "particle_impacts.ink" as impacts;
import "geometry_math.ink" as math;
import "geometry_profile.ink" as seq;
import "marks.ink" as marks;
import "render_splat_upload.ink" as upload;

// k1-stage.js and k7-particles.js. The pool can be reserved before the
// rest of a scene is built. Its simulation owns no copy of the splats.
record Pool {first:u32,n:u32,}
record Reservation {next:builder.Builder,pool:Pool,}
record Emission {
    p:r.Point,v:r.Point,life:f64,size:f64,cols:List<u32>,grav:f64,drag:f64,
    streak:f64,fade:f64,ride:f64,grow:f64,bounce:f64,alpha:f64,
    fixed:Bool,axis:Option<r.Point>,span:f64,materialImpact:Bool,
}
record Particle {e:Emission,left:f64,}
record Stage {
    scene:frames.World,pool:Pool,colors:List<f32>,rows:List<u32>,physicsOwned:List<Bool>,
    slots:List<Particle>,cursor:u32,seed:u32,live:u32,pending:Bool,
    origin:Option<f64>,time:f64,carry:f64,issued:u32,
}
record Rain {lo:r.Point,hi:r.Point,rate:f64,ramp:List<u32>,visible:Bool,}

pub fn particle(p:r.Point)->Emission {
    return Emission{p:p,v:r.zero(),life:1f64,size:0.05f64,cols:[1],grav:0f64,drag:0f64,
        streak:0f64,fade:0.3f64,ride:0f64,grow:0f64,bounce:-1f64,alpha:3f64,
        fixed:false,axis:None,span:0f64,materialImpact:true};
}
fn empty()->Particle {return Particle{e:particle(r.zero()),left:0f64};}
// Flag bits include the default outline exclusion bit. The callback can clear
// that bit as well as assign phase, speed and custom metadata per slot.
pub fn poolWith(b:builder.Builder,n:u32,flags:fn(u32,builder.Paint)->builder.Paint)->Reservation {
    let span=Pool{first:b.count,n:n};
    let paint=builder.Paint{..builder.swatch(b.settings,0,0f64),flags:16};
    let pos=r.point(0f64,-99f64,0f64);
    let next=repeat_until(n,b,fn(q)=>false,fn(k)=>fn(q)=>builder.iso(q,pos,0.05f64,flags(k,paint)));
    return Reservation{next:next,pool:span};
}
pub fn pool(b:builder.Builder,n:u32)->Reservation {
    return poolWith(b,n,fn(k)=>fn(paint)=>paint);
}
// Independent of the particle emitter cursor, as in K.pool.take.
record Allocator {span:Pool,cursor:u32,live:List<f32>,}
record Taken {index:u32,next:Allocator,}
pub fn allocator(p:Pool)->Allocator {
    let zero:f32=0.0;
    return Allocator{span:p,cursor:0,live:buffer_fill(p.n,zero).freeze()};
}
pub fn take(a:Allocator)->Taken {
    return Taken{index:a.span.first+a.cursor,next:Allocator{..a,cursor:rem_or(a.cursor+1,a.span.n,0)}};
}
fn clear(n:u32)->List<u32> {
    let bit:u32=0;
    return buffer_fill(n,bit).freeze();
}
pub fn attach(w:frames.World,p:Pool,palette:List<u32>)->Result<Stage,String> {
    let n=wrapping_shr(length(w.data),4);
    if length(w.data)!=16*n || p.n==0 || p.first>n || p.n>n-p.first ||
        (length(w.base)!=0 && length(w.base)!=length(w.data)) {return Err("Invalid particle pool");}
    let scene=if length(w.base)==0 {frames.World{..w,base:w.data}} else {w};
    let settings=builder.makeBuilder(0,palette).settings;
    let colors=palette.map_indexed(fn(i)=>fn(v)=>f32_from_f64(f64_from_u32(builder.swatch(settings,i,3f64).rgb)));
    return Ok(Stage{scene:scene,pool:p,colors:colors,rows:clear(wrapping_shr(n+511,9)),physicsOwned:[],
        slots:buffer_fill(p.n,empty()).freeze(),cursor:0,seed:math.seed(2654435769^n),live:0,pending:false,
        origin:None,time:0f64,carry:0f64,issued:0});
}
pub fn create(b:builder.Builder,n:u32)->Result<Stage,String> {
    let reservation=pool(b,n);
    let world=builder.finish(reservation.next);
    if world.issue!=None {return Err("Invalid particle scene");}
    return attach(frames.world(world.data),reservation.pool,world.palette);
}
pub fn transfers(s:Stage,gap:u32)->Result<List<upload.Transfer>,String> {
    let words=length(s.scene.data);
    let layout=upload.layout(words,wrapping_shr(words,4),0)?;
    return upload.stage(layout,s.rows,gap);
}
pub fn clearRows(s:Stage)->Stage {return Stage{..s,rows:clear(length(s.rows))};}
pub fn sleeping(s:Stage)->Bool {return !s.pending && s.live==0;}

fn born(e:Emission)->Particle {
    let life=choose(e.life==0f64,1f64,e.life);
    let q=Emission{..e,life:life,size:choose(e.size==0f64,0.05f64,e.size),alpha:choose(e.alpha==0f64,3f64,e.alpha)};
    return Particle{e:q,left:life};
}
// K.particles emits into the next slot even if an older particle is
// still there. Neither the live count nor the texture changes until update.
pub fn emitMany(s:Stage,events:List<Emission>)->Stage {
    if length(events)==0 || length(s.slots)==0 {return s;}
    var slots:Buffer<Particle>=buffer(s.slots);
    var i:u32=s.cursor;
    for e in events {
        slots=slots.set(i,born(e));
        i=rem_or(i+1,s.pool.n,0);
    }
    return Stage{..s,slots:slots.freeze(),cursor:i,pending:true,issued:s.issued+length(events)};
}
pub fn emit(s:Stage,e:Emission)->Stage {return emitMany(s,[e]);}

// ps.rain receives the already ordered palette indices. Three random
// draws per drop, in x, z, speed order, including overwritten drops.
record Shower {seed:u32,cursor:u32,slots:Buffer<Particle>,}
fn dropOne(q:Shower,lo:r.Point,hi:r.Point,cols:List<u32>,n:u32)->Shower {
    let x=math.rnd(q.seed);
    let z=math.rnd(x.state);
    let speed=math.rnd(z.state);
    let p=r.point(r.mix(lo.x,hi.x,x.value),hi.y,r.mix(lo.z,hi.z,z.value));
    let v=r.point(0.4f64,-(14f64+4f64*speed.value),0f64);
    let e=Emission{..particle(p),v:v,life:1.2f64,size:0.02f64,cols:cols,streak:0.02f64,fade:0.1f64};
    return Shower{seed:speed.state,cursor:rem_or(q.cursor+1,n,0),slots:q.slots.set(q.cursor,born(e))};
}
pub fn rain(s:Stage,lo:r.Point,hi:r.Point,count:u32,cols:List<u32>)->Stage {
    if count==0 || length(s.slots)==0 {return s;}
    let start=Shower{seed:s.seed,cursor:s.cursor,slots:buffer(s.slots)};
    let n=s.pool.n;
    let q=repeat_until(count,start,fn(v)=>false,fn(i)=>fn(v)=>dropOne(v,lo,hi,cols,n));
    return Stage{..s,seed:q.seed,cursor:q.cursor,slots:q.slots.freeze(),pending:true,issued:s.issued+count};
}

// Stage writes keep painter input (base colour and opacity) in sync,
// leaving flags, pose metadata and the baked positions undisturbed.
record Surface {data:Buffer<f32>,base:Buffer<f32>,rows:Buffer<u32>,}
fn surface(s:Stage)->Surface {
    return Surface{data:buffer(s.scene.data),base:buffer(s.scene.base),rows:buffer(s.rows)};
}
fn hide(w:Surface,i:u32)->Surface {
    let j=i*16;
    return Surface{data:w.data.set(j+3,0.0).set(j+1,-99.0),base:w.base.set(j+3,0.0),
        rows:w.rows.set(wrapping_shr(i,9),1)};
}
fn put(w:Surface,i:u32,e:Emission,c:marks.Covariance,rgb:f32)->Surface {
    let j=i*16;
    let alpha=f32_from_f64(e.alpha);
    let head=w.data.set(j,f32_from_f64(e.p.x)).set(j+1,f32_from_f64(e.p.y)).set(j+2,f32_from_f64(e.p.z)).set(j+3,alpha);
    let mid=head.set(j+4,f32_from_f64(c.first.x)).set(j+5,f32_from_f64(c.first.y)).set(j+6,f32_from_f64(c.first.z));
    let data=mid.set(j+7,rgb).set(j+8,f32_from_f64(c.rest.x)).set(j+9,f32_from_f64(c.rest.y)).set(j+10,f32_from_f64(c.rest.z));
    return Surface{data:data,base:w.base.set(j+3,alpha).set(j+7,rgb),rows:w.rows.set(wrapping_shr(i,9),1)};
}
fn shape(e:Emission,m:physics.Mark)->marks.Covariance {
    if e.axis==None && e.streak==0f64 {return marks.round_mark(m.size);}
    let a=e.axis.fold(fn(v)=>v,fn(u)=>m.axis);
    let span=choose(e.axis==None,m.span,e.span);
    // K.pool.put uses the supplied axis as-is, even for a non-unit stick.
    let p=m.size*m.size;
    let d=span*span-p;
    return marks.Covariance{first:r.point(p+d*a.x*a.x,d*a.x*a.y,d*a.x*a.z),
        rest:r.point(p+d*a.y*a.y,d*a.y*a.z,p+d*a.z*a.z)};
}
fn writable(s:Stage,i:u32)->Bool {
    return i>=s.pool.first && i<s.pool.first+s.pool.n && !s.physicsOwned.at_or(i,false);
}
pub fn poolHide(s:Stage,i:u32)->Stage {
    if !writable(s,i) {return s;}
    return publish(s,hide(surface(s),i));
}
pub fn poolPut(s:Stage,i:u32,p:r.Point,size:f64,rgb:f32,alpha:f64,axis:Option<r.Point>,span:f64)->Stage {
    if !writable(s,i) {return s;}
    let e=Emission{..particle(p),alpha:alpha,axis:axis,span:span};
    let mark=physics.mark(0f64,size,0f64,0f64,1,r.zero(),0f64);
    return publish(s,put(surface(s),i,e,shape(e,mark),rgb));
}
fn paint(w:Surface,i:u32,q:Particle,colors:List<f32>)->Surface {
    let e=q.e;
    let m=physics.mark(1f64-q.left/e.life,e.size,e.grow,e.fade,length(e.cols),e.v,e.streak);
    let slot=u32_from_f64(m.slot).fold(fn(k)=>k,fn(u)=>0);
    let rgb=colors.at_or(e.cols.at_or(slot,4294967295),0.0);
    return put(w,i,e,shape(e,m),rgb);
}

fn flight(e:Emission,w:Option<r.Point>,dt:f64)->Emission {
    let falling=physics.falling(e.v,e.grav,dt);
    let ride=choose(w==None,0f64,e.ride);
    let v=physics.velocity(falling,w.fold(fn(p)=>p,fn(u)=>r.zero()),ride,e.drag,dt);
    return Emission{..e,p:math.mad(e.p,v,dt),v:v};
}
fn landing(e:Emission,left:f64,y:f64)->Particle {
    let floor=physics.land(e.p.y,e.v,y+e.size,e.bounce);
    if floor.hide {return Particle{e:e,left:0f64};}
    if !floor.hit {return Particle{e:e,left:left};}
    let landed=Emission{..e,p:r.point(e.p.x,floor.y,e.p.z),v:floor.v};
    return Particle{e:landed,left:left};
}
fn moving(q:Particle,dt:f64)->Bool {return q.left>dt && !q.e.fixed;}
fn drift(q:Particle,dt:f64,w:Option<r.Point>)->Particle {
    if q.left<=0f64 {return q;}
    let e=if moving(q,dt) {flight(q.e,w,dt)} else {q.e};
    return Particle{e:e,left:q.left-dt};
}
fn publish(s:Stage,w:Surface)->Stage {
    let scene=frames.World{..s.scene,data:w.data.freeze(),base:w.base.freeze()};
    return Stage{..s,scene:scene,rows:w.rows.freeze()};
}
// The original increments live after the lifetime test but before a
// possible ground kill. That last count clears on the next update.
fn writeStep(w:Surface,i:u32,q:Particle,colors:List<f32>,owned:Bool)->Surface {
    if owned {return w;}
    if q.left<=0f64 {return hide(w,i);}
    return paint(w,i,q,colors);
}
fn render(s:Stage,next:List<Particle>,dt:f64)->Stage {
    var w:Surface=surface(s);
    var live:u32=0;
    var k:u32=0;
    for old in s.slots {
        if old.left>0f64 {
            if old.left>dt {live=live+1;}
            let i=s.pool.first+k;
            w=writeStep(w,i,next.at_or(k,empty()),s.colors,s.physicsOwned.at_or(i,false));
        }
        k=k+1;
    }
    return publish(Stage{..s,slots:next,live:live,pending:false},w);
}
fn simulate(s:Stage,f:clock.Frame,flow:fn(r.Point,f64)->Option<r.Point>,ground:fn(f64,f64)->f64)->Stage {
    if sleeping(s) {return s;}
    let air=s.slots.map(fn(q)=>drift(q,f.dt,if moving(q,f.dt) && q.e.ride!=0f64 {flow(q.e.p,f.time)} else {None}));
    let moved=air.map(fn(q)=>if moving(q,0f64) {landing(q.e,q.left,ground(q.e.p.x,q.e.p.z))} else {q});
    return render(s,moved,f.dt);
}
fn tick(s:Stage,dt:f64,time:f64)->clock.Frame {
    return clock.local(dt,time,s.origin.fold(fn(v)=>v,fn(u)=>time));
}
fn timed(s:Stage,time:f64,f:clock.Frame)->Stage {
    return Stage{..s,time:f.time,origin:if s.origin==None {Some(time)} else {s.origin}};
}
pub fn update(s:Stage,dt:f64,time:f64,flow:fn(r.Point,f64)->r.Point,ground:fn(f64,f64)->f64)->Stage {
    if length(s.slots)==0 {return s;}
    let f=tick(s,dt,time);
    return simulate(timed(s,time,f),f,fn(p,t)=>Some(flow(p,t)),ground);
}
// Direct k7 update. None leaves a rising puff in still air. A zero
// flow vector instead couples it to a stationary fluid.
pub fn step(s:Stage,dt:f64,t:f64,flow:fn(r.Point,f64)->Option<r.Point>,ground:fn(f64,f64)->f64)->Stage {
    return simulate(Stage{..s,time:t},clock.Frame{dt:dt,time:t},flow,ground);
}

// kc-data.js registers its rain emitter before the particle system.
// The authoring ramp is reversed and fractional emissions accumulate
// across visible frames. Hiding the emitter lets existing drops drain.
fn showers(s:Stage,e:Rain,f:clock.Frame)->Stage {
    let credit=s.carry+choose(e.visible,e.rate*f.dt,0f64);
    let count=u32_from_f64(floor(credit)).fold(fn(n)=>n,fn(u)=>0);
    let queued=Stage{..s,carry:credit-floor(credit)};
    if count==0 {return queued;}
    let cols=e.ramp.map_indexed(fn(i)=>fn(v)=>e.ramp.at_or(length(e.ramp)-1-i,0));
    return rain(queued,e.lo,e.hi,count,cols);
}
// A scene with no wind has no velocity coupling, even for an emitted
// smoke puff with ride set. The flat floor needs no extra sample pass.
fn flat(q:Particle,dt:f64)->Particle {
    let air=drift(q,dt,None);
    if !moving(air,0f64) {return air;}
    return landing(air.e,air.left,0f64);
}
pub fn rainfall(s:Stage,e:Rain,dt:f64,time:f64)->Stage {
    if length(s.slots)==0 {return s;}
    let f=tick(s,dt,time);
    let next=showers(timed(s,time,f),e,f);
    if sleeping(next) {return next;}
    return render(next,next.slots.map(fn(q)=>flat(q,f.dt)),f.dt);
}

// Detach the system without shrinking or reindexing its neighbours.
// The final dirty bits remain until the owner acknowledges the upload.
pub fn dispose(s:Stage)->Stage {
    if length(s.slots)==0 {return s;}
    var w:Surface=surface(s);
    for k in seq.indices(s.pool.n) {
        let i=s.pool.first+k;
        if !s.physicsOwned.at_or(i,false) && s.scene.data.at_or(i*16+3,0.0)!=0.0 {w=hide(w,i);}
    }
    return publish(Stage{..s,slots:[],live:0,pending:false,carry:0f64},w);
}

// k7-particles. A slot's current emission ID comes from the emitter. An
// empty ID opts out of material hits without changing gravity or the floor.
// The returned contacts can be fed to a material track in emission pool order.
record ImpactStream {surfaces:impacts.SurfaceSet,ids:List<String>,source:Option<String>,}
record ImpactFrame {stage:Stage,contacts:List<impacts.Contact>,}
record Pass {particle:Particle,contact:Option<impacts.Contact>,}
fn stopped(q:Particle,v:r.Point,h:impacts.Hit,f:clock.Frame,id:String,source:Option<String>)->Pass {
    let elapsed=r.min(q.left,f.dt)*h.fraction;
    let time=r.max(0f64,f.time-f.dt+elapsed);
    let prefix=source.fold(fn(x)=>if x=="" {""} else {string_concat(x,"/")},fn(unit)=>"");
    let event=impacts.contact(h,string_concat(prefix,id),v,time,source);
    let item=Particle{e:Emission{..q.e,v:v},left:0f64};
    return Pass{particle:item,contact:Some(event)};
}
fn sweepStep(q:Particle,f:clock.Frame,stream:ImpactStream,id:String,w:Option<r.Point>)->Result<Pass,String> {
    if id=="" || !moving(q,0f64) {return Ok(Pass{particle:drift(q,f.dt,w),contact:None});}
    let step=r.min(q.left,f.dt);
    let e=flight(q.e,w,step);
    let hit=impacts.sweep(stream.surfaces,q.e.p,e.p,q.e.size)?;
    let next=Particle{e:e,left:q.left-f.dt};
    let miss=Pass{particle:next,contact:None};
    return Ok(hit.fold(fn(h)=>if step*h.fraction<q.left {stopped(q,e.v,h,f,id,stream.source)} else {miss},fn(u)=>miss));
}
fn collectHits(s:Stage,steps:List<Result<Pass,String>>)->Result<ImpactFrame,String> {
    var rows:Buffer<Particle>=Buffer.empty();
    var hits:Buffer<impacts.Contact>=Buffer.empty();
    var issue:String="";
    var live:u32=0;
    for result in steps {
        issue=result.fold(fn(v)=>issue,fn(e)=>e);
        let a=result.fold(fn(v)=>v,fn(e)=>Pass{particle:empty(),contact:None});
        let b=a.particle;
        if b.left>0f64 {live=live+1;}
        for h in a.contact.fold(fn(row)=>[row],fn(unit)=>[]) {hits=hits.push(h);}
        rows=rows.push(b);
    }
    if issue!="" {return Err(issue);}
    return Ok(ImpactFrame{stage:Stage{..s,slots:rows.freeze(),live:live},contacts:hits.freeze()});
}
pub fn stepImpacts(s:Stage,dt:f64,time:f64,stream:ImpactStream,flow:fn(r.Point,f64)->Option<r.Point>,
    ground:fn(f64,f64)->f64)->Result<ImpactFrame,String> {
    // The public particle callback receives local time directly. The
    // stage scheduler, when present, already clamped its own update.
    let f=clock.Frame{dt:dt,time:time};
    let next=Stage{..s,time:time};
    if sleeping(s) {return Ok(ImpactFrame{stage:next,contacts:[]});}
    let steps=s.slots.map_indexed(fn(i)=>fn(q)=>sweepStep(q,f,stream,stream.ids.at_or(i,""),
        if moving(q,0f64)&&q.e.ride!=0f64 {flow(q.e.p,f.time)} else {None}));
    let air=collectHits(next,steps)?;
    let moved=air.stage.slots.map(fn(q)=>if moving(q,0f64) {landing(q.e,q.left,ground(q.e.p.x,q.e.p.z))} else {q});
    return Ok(paintImpacts(next,moved,dt,air));
}
fn paintImpacts(next:Stage,moved:List<Particle>,dt:f64,air:ImpactFrame)->ImpactFrame {
    let shown=render(next,moved,dt);
    return ImpactFrame{..air,stage:Stage{..shown,live:air.stage.live}};
}
pub fn updateImpacts(s:Stage,dt:f64,time:f64,stream:ImpactStream,flow:fn(r.Point,f64)->r.Point,
    ground:fn(f64,f64)->f64)->Result<ImpactFrame,String> {
    return stepImpacts(s,dt,time,stream,fn(p,t)=>Some(flow(p,t)),ground);
}
