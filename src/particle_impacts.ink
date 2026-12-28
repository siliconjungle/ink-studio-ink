module Studio.ParticleImpacts;
import "rig.ink" as r;
import "physics_particles.ink" as physics;

// pan-particle-impacts.js. Receivers use half-open XZ rectangles.
// Authored tracks use seconds, while live sweeps return a step fraction.
record Receiver {id:String,material:String,y:f64,left:f64,back:f64,right:f64,front:f64,}
record SurfaceSet {planes:List<Receiver>,}
record Hit {receiver:String,material:String,point:r.Point,fraction:f64,}
record Contact {
    id:String,interaction:String,particle:String,receiver:String,material:String,point:r.Point,
    time:f64,normal:r.Point,heading:r.Point,speed:f64,source:Option<String>,
}
record Launch {
    id:String,time:f64,point:r.Point,velocity:r.Point,gravity:f64,radius:f64,life:f64,color:r.Point,
}
record Spec {receivers:List<Receiver>,particles:List<Launch>,}
record Row {launch:Launch,end:f64,}
record Track {authored:Spec,rows:List<Row>,hits:List<Contact>,duration:f64,}
record Dot {point:r.Point,radius:f64,rgb:List<u32>,alpha:u32,}

fn byte(s:String,i:u32)->u32 {return string_byte_at(s,i).fold(fn(v)=>v,fn(unit)=>0);}
fn identifier(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>128 {return false;}
    var valid:Bool=true;
    var i:u32=0;
    while i<n limit 128 {
        let c=byte(s,i);
        let other=(c>=48 && c<=57) || c==46 || c==95 || c==47 || c==45;
        if !(c>=97 && c<=122) && !(i>0 && other) {valid=false;}
        i=i+1;
    }
    return valid;
}
fn bounded(x:f64)->Bool {return x>= -1e6f64 && x<=1e6f64 && is_finite(x);}
fn vector(p:r.Point)->Bool {return bounded(p.x)&&bounded(p.y)&&bounded(p.z);}
fn contains(ids:List<String>,name:String)->Bool {return foldl(ids,false,fn(id)=>fn(found)=>found||id==name);}
fn valid(q:Receiver)->Bool {
    return identifier(q.id)&&identifier(q.material)&&bounded(q.y)&&bounded(q.left)&&bounded(q.right)&&
        bounded(q.back)&&bounded(q.front)&&q.left<q.right&&q.back<q.front;
}
pub fn receivers(rows:List<Receiver>)->Result<SurfaceSet,String> {
    if length(rows)==0 || length(rows)>32 {return Err("Expected 1 to 32 receiving planes");}
    var used:List<String>=[];
    var ok:Bool=true;
    for q in rows {
        if !valid(q)||contains(used,q.id) {ok=false;}
        used=used.concat([q.id]);
    }
    if !ok {return Err("Expected unique receiver IDs, material, height and increasing bounds");}
    return Ok(SurfaceSet{planes:rows});
}
fn first(set:SurfaceSet,candidate:fn(f64)->f64,position:fn(f64)->r.Point)->Option<Hit> {
    // Launch lives are capped at 120 seconds, sweep fractions at one.
    var best:f64=121f64;
    var found:Option<Hit>=None;
    for q in set.planes {
        let at=candidate(q.y);
        if at>=0f64 && at<best {
            let p=position(at);
            if p.x>=q.left && p.x<q.right && p.z>=q.back && p.z<q.front {
                best=at;
                found=Some(Hit{receiver:q.id,material:q.material,point:r.point(p.x,q.y,p.z),fraction:at});
            }
        }
    }
    return found;
}
pub fn sweep(set:SurfaceSet,from:r.Point,to:r.Point,radius:f64)->Result<Option<Hit>,String> {
    if !vector(from)||!vector(to)||!is_finite(radius)||radius<0f64||radius>100f64 {
        return Err("Expected bounded sweep endpoints and radius");
    }
    if from.y<=to.y {return Ok(None);}
    return Ok(first(set,fn(y)=>physics.crossing(from.y,to.y,y,radius),
        fn(t)=>r.point(r.mix(from.x,to.x,t),0f64,r.mix(from.z,to.z,t))));
}
pub fn contact(hit:Hit,particle:String,velocity:r.Point,time:f64,source:Option<String>)->Contact {
    return Contact{id:string_concat("particle-impact/",particle),interaction:"impact",particle:particle,
        receiver:hit.receiver,material:hit.material,point:hit.point,time:time,normal:r.point(0f64,1f64,0f64),
        heading:r.point(velocity.x,0f64,velocity.z),speed:r.max(0f64,-velocity.y),source:source};
}
// Ink colors are normalized RGB triples. Packed swatches use 0xRRGGBB.
pub fn rgb(value:u32)->r.Point {
    return r.point(f64_from_u32(wrapping_shr(value,16))/255f64,
        f64_from_u32(wrapping_shr(value,8)&255)/255f64,f64_from_u32(value&255)/255f64);
}
pub fn launch(id:String,time:f64,point:r.Point,velocity:r.Point)->Launch {
    return Launch{id:id,time:time,point:point,velocity:velocity,gravity:9.81f64,radius:0.035f64,
        life:2f64,color:rgb(0xffe7af)};
}
fn range(x:f64,a:f64,b:f64)->Bool {return is_finite(x)&&x>=a&&x<=b;}
fn ready(p:Launch)->Bool {
    let c=p.color;
    return identifier(p.id)&&range(p.time,0f64,1e6f64)&&vector(p.point)&&vector(p.velocity)&&
        range(p.gravity,0f64,1e4f64)&&range(p.radius,0.001f64,1f64)&&range(p.life,0.001f64,120f64)&&
        p.time+p.life<=1e6f64&&range(c.x,0f64,1f64)&&range(c.y,0f64,1f64)&&range(c.z,0f64,1f64);
}
fn earlier(a:Contact,b:Contact)->Bool {
    if a.time!=b.time {return a.time<b.time;}
    var i:u32=0;
    while i<128 && byte(a.particle,i)==byte(b.particle,i) && i<string_byte_len(a.particle) limit 128 {i=i+1;}
    return byte(a.particle,i)<byte(b.particle,i);
}
fn insert(hits:List<Contact>,next:Contact)->List<Contact> {
    var lo:u32=0;
    var hi:u32=length(hits);
    while lo<hi limit 10 {
        let mid=wrapping_shr(lo+hi,1);
        if earlier(hits.at_or(mid,next),next) {lo=mid+1;}
        else {hi=mid;}
    }
    return hits.take(lo).concat([next]).concat(hits.drop(lo));
}
fn position(p:Launch,t:f64)->r.Point {return physics.trajectory(p.point,p.velocity,p.gravity,t);}
fn impact(set:SurfaceSet,p:Launch)->Option<Contact> {
    let q=first(set,fn(y)=>physics.landing(p.point.y-(y+p.radius),p.velocity.y,p.gravity,p.life),
        fn(t)=>position(p,t));
    return q.fold(fn(h)=>Some(contact(h,p.id,physics.falling(p.velocity,p.gravity,h.fraction),
        p.time+h.fraction,None)),fn(unit)=>None);
}
pub fn compile(spec:Spec)->Result<Track,String> {
    let set=receivers(spec.receivers)?;
    if length(spec.particles)>512 {return Err("Expected at most 512 authored particles");}
    var names:List<String>=[];
    var rows:Buffer<Row>=Buffer.empty();
    var hits:List<Contact>=[];
    var duration:f64=0f64;
    var validRows:Bool=true;
    for p in spec.particles {
        if !ready(p)||contains(names,p.id) {validRows=false;}
        if validRows {
            names=names.concat([p.id]);
            let q=impact(set,p);
            let end=q.fold(fn(h)=>h.time,fn(unit)=>p.time+p.life);
            hits=q.fold(fn(h)=>insert(hits,h),fn(unit)=>hits);
            duration=r.max(duration,end);
            rows=rows.push(Row{launch:p,end:end});
        }
    }
    if !validRows {return Err("Expected unique particle IDs and bounded launch data");}
    return Ok(Track{authored:spec,rows:rows.freeze(),hits:hits,duration:duration});
}
pub fn contacts(t:Track)->List<Contact> {return t.hits;}
pub fn snapshot(t:Track)->Spec {return t.authored;}
fn channel(v:f64)->u32 {return u32_from_f64(floor(255f64*v+0.5f64)).fold(fn(x)=>x,fn(unit)=>0);}
fn dot(p:Launch,time:f64)->Dot {
    let c=p.color;
    return Dot{point:position(p,time-p.time),radius:p.radius,rgb:[channel(c.x),channel(c.y),channel(c.z)],alpha:255};
}
pub fn frame(t:Track,time:f64)->Result<List<Dot>,String> {
    if !bounded(time) {return Err("Invalid frame time");}
    return Ok(t.rows.filter(fn(q)=>time>=q.launch.time&&time<q.end).map(fn(q)=>dot(q.launch,time)));
}
