module StudioPhysicsSolver;

import "physics_xpbd.ink" as xp;
import "rig.ink" as r;

// ks-xpbd.js. The topology is immutable between frames. Pin and tie targets
// and actuator lengths can be resampled without reallocating constraints.
record Options {
    gravity:r.Point, damp:f64, substeps:u32, fixed:Bool, substepPins:Bool,
    friction:f64, thick:f64, field:Bool,
}
record Point { rest:r.Point, weight:f64, radius:f64, drag:f64, }
record Link { a:u32, b:u32, rest:f64, compliance:f64, tear:f64, guards:List<u32>, }
record Face { a:u32, b:u32, c:u32, air:f64, guards:List<u32>, }
record Target { index:u32, at:r.Point, compliance:f64, }
record Net { points:List<Point>, links:List<Link>, pins:List<Target>, ties:List<Target>, faces:List<Face>, }
record Sphere { center:r.Point, radius:f64, }
record Motion { positions:List<r.Point>, velocities:List<r.Point>, broken:List<Bool>, }
record Tear { index:u32, ratio:f64, }
record Simulation {
    net:Net, options:Options, motion:Motion, previous:List<r.Point>,
    near:List<u32>, age:u32, torn:u32, tears:List<Tear>,
}
// Per-point acceleration, per-link length and per-target coordinates.
// An empty list uses the original setup value. Wind is sampled in space
// for each face and each dragged point, even for a stationary field.
record Drive {
    pins:List<r.Point>, ties:List<r.Point>, lengths:List<f64>, forces:List<r.Point>,
    spheres:List<Sphere>, wind:List<Wind>,
}
record Wind {base:r.Point,gust:Bool,strength:f64,turn:f64,freq:f64,scale:f64,}
pub fn steady(base:r.Point)->Wind {
    return Wind{base:base,gust:false,strength:0.6f64,turn:0.35f64,freq:0.35f64,scale:0.4f64};
}
fn breeze(w:Wind,p:r.Point,t:f64)->r.Point {
    if !w.gust {return w.base;}
    return xp.gust(w.base,w.strength,w.turn,w.freq,w.scale,p.x,p.y,p.z,t);
}
record Batch {
    positions:List<r.Point>, previous:List<r.Point>, points:List<Point>, time:f64,
}

pub fn defaults()->Options {
    return Options{gravity:r.point(0f64,-9.8f64,0f64),damp:0.6f64,substeps:6,
        fixed:false,substepPins:false,friction:0.4f64,thick:0.02f64,field:false};
}
pub fn idle()->Drive {return Drive{pins:[],ties:[],lengths:[],forces:[],spheres:[],wind:[]};}
pub fn empty()->Net {return Net{points:[],links:[],pins:[],ties:[],faces:[]};}
pub fn point(p:r.Point,weight:f64,radius:f64)->Point {
    return Point{rest:xp.stored(p),weight:xp.single(weight),radius:xp.single(radius),drag:0f64};
}
fn none()->Point {return point(r.zero(),0f64,0f64);}
pub fn link(a:u32,b:u32,rest:f64,compliance:f64,tear:f64)->Link {
    return Link{a:a,b:b,rest:rest,compliance:compliance,tear:tear,guards:[]};
}
pub fn join(points:List<Point>,a:u32,b:u32,compliance:f64,tear:f64)->Link {
    let pa=points.at_or(a,none()).rest;
    let pb=points.at_or(b,none()).rest;
    return link(a,b,xp.distance(xp.stored(pa),xp.stored(pb)),compliance,tear);
}
pub fn pin(index:u32,at:r.Point)->Target {return Target{index:index,at:at,compliance:0f64};}
pub fn tie(index:u32,at:r.Point,k:f64)->Target {return Target{index:index,at:at,compliance:k};}
pub fn face(a:u32,b:u32,c:u32,air:f64)->Face {return Face{a:a,b:b,c:c,air:air,guards:[]};}
fn offsetLink(l:Link,n:u32,k:u32)->Link {
    return Link{..l,a:l.a+n,b:l.b+n,guards:l.guards.map(fn(i)=>i+k)};
}
fn offsetFace(f:Face,n:u32,k:u32)->Face {
    return Face{..f,a:f.a+n,b:f.b+n,c:f.c+n,guards:f.guards.map(fn(i)=>i+k)};
}
pub fn append(first:Net,next:Net)->Net {
    let n=length(first.points);
    let k=length(first.links);
    return Net{points:first.points.concat(next.points),links:first.links.concat(next.links.map(fn(l)=>offsetLink(l,n,k))),
        pins:first.pins.concat(next.pins.map(fn(p)=>Target{..p,index:p.index+n})),
        ties:first.ties.concat(next.ties.map(fn(t)=>Target{..t,index:t.index+n})),
        faces:first.faces.concat(next.faces.map(fn(f)=>offsetFace(f,n,k)))};
}
fn stored(p:Point)->Point {
    return Point{..point(p.rest,p.weight,p.radius),drag:xp.single(p.drag)};
}
fn fixed(net:Net)->Net {
    var points:Buffer<Point>=buffer(net.points.map(fn(p)=>stored(p)));
    for t in net.pins {
        if t.index<length(net.points) {
            let old=points.at_or(t.index,none());
            points=points.set(t.index,Point{..old,weight:0f64});
        }
    }
    return Net{..net,points:points.freeze()};
}
// KIT.xpbd.sim
pub fn sim(net:Net,options:Options)->Simulation {
    let q=fixed(net);
    let x=q.points.map(fn(p)=>p.rest);
    let motion=Motion{positions:x,velocities:buffer_fill(length(x),r.zero()).freeze(),
        broken:buffer_fill(length(q.links),false).freeze()};
    let steps=if options.substeps==0 {6} else {options.substeps};
    return Simulation{net:q,options:Options{..options,substeps:steps},motion:motion,previous:x,
        near:[],age:99,torn:0,tears:[]};
}
fn valid(values:List<r.Point>,n:u32)->Bool {
    if length(values)!=n {return false;}
    var ok:Bool=true;
    for p in values {if !is_finite(p.x) || !is_finite(p.y) || !is_finite(p.z) {ok=false;}}
    return ok;
}
pub fn restoreMotion(s:Simulation,v:Motion)->Result<Simulation,String> {
    let n=length(s.net.points);
    if !valid(v.velocities,n) || length(v.broken)!=length(s.net.links) {return Err("Invalid XPBD motion");}
    if !valid(v.positions,n) {return Err("An XPBD pose needs one finite XYZ position per point");}
    let x=v.positions.map(fn(p)=>xp.stored(p));
    let restored=Motion{..v,positions:x,velocities:v.velocities.map(fn(p)=>xp.stored(p))};
    return Ok(Simulation{..s,motion:restored,previous:x,torn:length(v.broken.filter(fn(b)=>b)),
        tears:[],near:[],age:99});
}
pub fn resetPose(s:Simulation,x:List<r.Point>)->Result<Simulation,String> {
    let zeros=buffer_fill(length(s.net.points),r.zero()).freeze();
    return restoreMotion(s,Motion{..s.motion,positions:x,velocities:zeros});
}
pub fn broken(s:Simulation,index:u32)->Bool {return s.motion.broken.at_or(index,false);}
pub fn breakLink(s:Simulation,index:u32,ratio:f64)->Simulation {
    if index>=length(s.net.links) || broken(s,index) {return s;}
    let flags=buffer(s.motion.broken).set(index,true).freeze();
    return Simulation{..s,torn:s.torn+1,motion:Motion{..s.motion,broken:flags},
        tears:s.tears.concat([Tear{index:index,ratio:ratio}])};
}
// A blade cuts links with an endpoint strictly inside its sphere.
// A segment crossing the sphere with both ends outside survives.
pub fn cut(s:Simulation,at:r.Point,radius:f64)->Simulation {
    var flags:Buffer<Bool>=buffer(s.motion.broken);
    var events:Buffer<Tear>=buffer(s.tears);
    var count:u32=s.torn;
    var k:u32=0;
    let x=s.motion.positions;
    for l in s.net.links {
        if !flags.at_or(k,false) && (xp.distance(x.at_or(l.a,r.zero()),at)<radius ||
            xp.distance(x.at_or(l.b,r.zero()),at)<radius) {
            flags=flags.set(k,true);
            events=events.push(Tear{index:k,ratio:0f64});
            count=count+1;
        }
        k=k+1;
    }
    return Simulation{..s,torn:count,motion:Motion{..s.motion,broken:flags.freeze()},tears:events.freeze()};
}
fn anchors(s:Simulation,targets:List<r.Point>,h:f64)->Simulation {
    if length(s.net.pins)==0 {return s;}
    var x:Buffer<r.Point>=buffer(s.motion.positions);
    var v:Buffer<r.Point>=buffer(s.motion.velocities);
    var prev:Buffer<r.Point>=buffer(s.previous);
    var k:u32=0;
    for t in s.net.pins {
        let i=t.index;
        if i<length(s.net.points) {
            let p=x.at_or(i,r.zero());
            let a=xp.stored(targets.at_or(k,t.at));
            let speed=if s.options.substepPins {xp.stored(xp.pace(a,p,h))} else {r.zero()};
            x=x.set(i,a);
            v=v.set(i,speed);
            prev=prev.set(i,p);
        }
        k=k+1;
    }
    let state=Motion{..s.motion,positions:x.freeze(),velocities:v.freeze()};
    return Simulation{..s,motion:state,previous:prev.freeze()};
}
fn guarded(guards:List<u32>,flags:List<Bool>)->Bool {
    var skip:Bool=false;
    for k in guards {if flags.at_or(k,false) {skip=true;}}
    return skip;
}
fn push(v:Buffer<r.Point>,w:f64,i:u32,f:r.Point)->Buffer<r.Point> {
    if w==0f64 {return v;}
    let before=v.at_or(i,r.zero());
    return v.set(i,xp.stored(xp.push(before,f,w)));
}
fn weights(points:List<Point>)->List<f64> {return points.map(fn(p)=>p.weight);}
record Air {faces:List<r.Point>,points:List<r.Point>,}
fn center(x:List<r.Point>,f:Face)->r.Point {
    return xp.mean(x.at_or(f.a,r.zero()),x.at_or(f.b,r.zero()),x.at_or(f.c,r.zero()));
}
pub fn sample(s:Simulation,t:f64,enabled:Bool,wind:fn(r.Point,f64)->r.Point)->Air {
    if !enabled {return Air{faces:[],points:[]};}
    let x=s.motion.positions;
    let flags=s.motion.broken;
    let faces=s.net.faces.map(fn(f)=>if length(f.guards)>0 && guarded(f.guards,flags) {r.zero()} else {wind(center(x,f),t)});
    let points=s.net.points.map_indexed(fn(i)=>fn(node)=>if node.weight!=0f64 && node.drag!=0f64 {
        wind(x.at_or(i,node.rest),t)
    } else {r.zero()});
    return Air{faces:faces,points:points};
}
fn pressure(s:Simulation,h:f64,air:Air)->List<r.Point> {
    var k:u32=0;
    let x=s.motion.positions;
    var v:Buffer<r.Point>=buffer(s.motion.velocities);
    let flags=s.motion.broken;
    let w=weights(s.net.points);
    let gusts=air.faces;
    for f in s.net.faces {
        if length(f.guards)==0 || !guarded(f.guards,flags) {
            let impulse=xp.air(x.at_or(f.a,r.zero()),x.at_or(f.b,r.zero()),x.at_or(f.c,r.zero()),
                v.at_or(f.a,r.zero()),v.at_or(f.b,r.zero()),v.at_or(f.c,r.zero()),gusts.at_or(k,r.zero()),f.air,h);
            v=push(v,w.at_or(f.a,0f64),f.a,impulse);
            v=push(v,w.at_or(f.b,0f64),f.b,impulse);
            v=push(v,w.at_or(f.c,0f64),f.c,impulse);
        }
        k=k+1;
    }
    return v.freeze();
}
fn advance(s:Simulation,step:xp.Step,d:Drive,air:Air)->Simulation {
    let faces=length(air.faces)>0 && length(s.net.faces)>0;
    let v=if faces {pressure(s,step.h,air)} else {s.motion.velocities};
    var i:u32=0;
    var x:Buffer<r.Point>=Buffer.empty();
    var prev:Buffer<r.Point>=Buffer.empty();
    let gravity=s.options.gravity;
    let before=s.previous;
    let positions=s.motion.positions;
    let forces=d.forces;
    let winds=air.points;
    for node in s.net.points {
        let q=positions.at_or(i,r.zero());
        if node.weight==0f64 {
            x=x.push(q);
            prev=prev.push(before.at_or(i,q));
        } else {
            let speed=v.at_or(i,r.zero());
            let drag=if length(winds)>0 {node.drag} else {0f64};
            let w=winds.at_or(i,r.zero());
            let moved=xp.integrate(q,speed,gravity,w,forces.at_or(i,r.zero()),drag,step);
            prev=prev.push(q);
            x=x.push(xp.stored(moved));
        }
        i=i+1;
    }
    return Simulation{..s,previous:prev.freeze(),motion:Motion{..s.motion,positions:x.freeze()}};
}
fn correction(l:Link,a:r.Point,b:r.Point,wa:f64,wb:f64,substepPins:Bool,rest:f64,h2:f64)->xp.Correction {
    // Fixed anchors do not test the distance between themselves unless
    // they have velocities from substep sampling.
    if wa+wb==0f64 && !substepPins {
        return xp.Correction{a:a,b:b,torn:false,stretch:0f64};
    }
    return xp.link(a,b,wa,wb,rest,l.tear,l.compliance,h2);
}
fn constrain(s:Simulation,lengths:List<f64>,h2:f64)->Simulation {
    var x:Buffer<r.Point>=buffer(s.motion.positions);
    var flags:Buffer<Bool>=buffer(s.motion.broken);
    var events:Buffer<Tear>=buffer(s.tears);
    var k:u32=0;
    var torn:u32=s.torn;
    let substepPins=s.options.substepPins;
    let w=weights(s.net.points);
    let size=length(w);
    for l in s.net.links {
        var skip:Bool=flags.at_or(k,false);
        for id in l.guards {if flags.at_or(id,false) {skip=true;}}
        if !skip && l.a<size && l.b<size {
            let q=correction(l,x.at_or(l.a,r.zero()),x.at_or(l.b,r.zero()),
                w.at_or(l.a,0f64),w.at_or(l.b,0f64),substepPins,lengths.at_or(k,l.rest),h2);
            if q.torn {
                flags=flags.set(k,true);
                torn=torn+1;
                events=events.push(Tear{index:k,ratio:q.stretch});
            } else {
                x=x.set(l.a,xp.stored(q.a));
                x=x.set(l.b,xp.stored(q.b));
            }
        }
        k=k+1;
    }
    let moved=Motion{..s.motion,positions:x.freeze(),broken:flags.freeze()};
    return Simulation{..s,motion:moved,tears:events.freeze(),torn:torn};
}
fn attract(s:Simulation,targets:List<r.Point>,h2:f64)->List<r.Point> {
    if length(s.net.ties)==0 {return s.motion.positions;}
    var x:Buffer<r.Point>=buffer(s.motion.positions);
    var k:u32=0;
    for t in s.net.ties {
        let w=s.net.points.at_or(t.index,none()).weight;
        if w!=0f64 {
            let p=x.at_or(t.index,r.zero());
            let moved=xp.tie(p,targets.at_or(k,t.at),w,t.compliance,h2);
            x=x.set(t.index,xp.stored(moved));
        }
        k=k+1;
    }
    return x.freeze();
}
fn spheres(s:Simulation,positions:List<r.Point>,obstacles:List<Sphere>)->List<r.Point> {
    if length(obstacles)==0 {return positions;}
    var x:Buffer<r.Point>=buffer(positions);
    for obstacle in obstacles {
        var i:u32=0;
        for node in s.net.points {
            if node.weight!=0f64 {
                let p=x.at_or(i,r.zero());
                let q=xp.sphere(p,s.previous.at_or(i,p),obstacle.center,obstacle.radius+node.radius,s.options.friction);
                x=x.set(i,xp.stored(q));
            }
            i=i+1;
        }
    }
    return x.freeze();
}
// Sample the expensive field near mobile nodes only. The seven-frame
// cache expires on resetPose and restoreMotion, independently of tears.
fn nearby(s:Simulation,distances:List<f64>)->Simulation {
    if !s.options.field {return s;}
    if s.age<6 {return Simulation{..s,age:s.age+1};}
    var near:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for p in s.net.points {
        if p.weight>0f64 && distances.at_or(i,1f64)<0.6f64 {near=near.push(i);}
        i=i+1;
    }
    return Simulation{..s,age:0,near:near.freeze()};
}
// A nearby hit may be useful to the caller without requiring projection.
// Positive infinity is the empty field. NaN and negative infinity are errors.
fn stencil(p:r.Point,e:f64)->List<r.Point> {
    let a=r.point(e,0f64,0f64);
    let b=r.point(0f64,e,0f64);
    let c=r.point(0f64,0f64,e);
    return [r.add(p,a),r.sub(p,a),r.add(p,b),r.sub(p,b),r.add(p,c),r.sub(p,c)];
}
fn signed(d:f64)->Bool {return is_finite(d) || d>0f64;}
pub fn fieldHit(p:r.Point,radius:f64,tolerance:f64,fallback:r.Point,sdf:fn(r.Point)->f64)->Result<Option<xp.Contact>,String> {
    let d=sdf(p);
    if !signed(d) {return Err("Contact field must return a signed distance");}
    if d>radius+tolerance {return Ok(None);}
    let values=stencil(p,r.max(0.0001f64,radius*0.01f64)).map(sdf);
    if !foldl(values,true,fn(v)=>fn(ok)=>ok && signed(v)) {return Err("Invalid gradient distance");}
    let gradient=r.point(slope(values,0),slope(values,2),slope(values,4));
    return Ok(Some(xp.hit(p,d,gradient,fallback)));
}
pub fn contactField(p:r.Point,radius:f64,tolerance:f64,fallback:r.Point,sdf:fn(r.Point)->f64)->Option<xp.Contact> {
    return fieldHit(p,radius,tolerance,fallback,sdf).fold(fn(v)=>v,fn(e)=>None);
}
pub fn projectContact(p:r.Point,previous:r.Point,radius:f64,tolerance:f64,friction:f64,fallback:r.Point,
    sdf:fn(r.Point)->f64)->Result<Option<r.Point>,String> {
    let hit=fieldHit(p,radius,tolerance,fallback,sdf)?;
    let q:Option<r.Point>=hit.fold(fn(h)=>if h.distance<radius {
        Some(xp.project(p,previous,h.normal,radius-h.distance,friction))
    } else {None},fn(u)=>None);
    return Ok(q);
}
pub fn contact(p:r.Point,previous:r.Point,radius:f64,friction:f64,fallback:r.Point,sdf:fn(r.Point)->f64)->r.Point {
    let hit=contactField(p,radius,0f64,fallback,sdf);
    return hit.fold(fn(q)=>if q.distance<radius {xp.project(p,previous,q.normal,radius-q.distance,friction)} else {p},fn(unit)=>p);
}
fn probes(s:Simulation,sub:u32)->List<r.Point> {
    if !s.options.field || (sub&1)==0 {return [];}
    let a=r.point(0.01f64,0f64,0f64);
    let b=r.point(0f64,0.01f64,0f64);
    let c=r.point(0f64,0f64,0.01f64);
    var x:Buffer<r.Point>=Buffer.empty();
    for i in s.near {
        let p=s.motion.positions.at_or(i,r.zero());
        x=x.push(p).push(r.add(p,a)).push(r.sub(p,a)).push(r.add(p,b)).push(r.sub(p,b)).push(r.add(p,c)).push(r.sub(p,c));
    }
    return x.freeze();
}
fn slope(v:List<f64>,i:u32)->f64 {return v.at_or(i,0f64)-v.at_or(i+1,0f64);}
fn field(s:Simulation,values:List<f64>)->List<r.Point> {
    if length(values)==0 {return s.motion.positions;}
    var x:Buffer<r.Point>=buffer(s.motion.positions);
    var k:u32=0;
    for i in s.near {
        let p=x.at_or(i,r.zero());
        let d=values.at_or(k,0f64)-s.net.points.at_or(i,none()).radius-s.options.thick;
        if d<0f64 {
            let diff=r.point(slope(values,k+1),slope(values,k+3),slope(values,k+5));
            let q=xp.field(p,s.previous.at_or(i,p),diff,d,s.options.friction);
            x=x.set(i,xp.stored(q));
        }
        k=k+7;
    }
    return x.freeze();
}
// Expose the pre-velocity batch for cloth against moving rigs and for
// callers maintaining a second state such as the load on a rope.
pub fn batch(s:Simulation,time:f64)->Batch {
    return Batch{positions:s.motion.positions,previous:s.previous,points:s.net.points,time:time};
}
pub fn driven(s:Simulation,d:Drive,h:f64)->Simulation {
    return if s.options.substepPins {anchors(s,d.pins,h)} else {s};
}
pub fn predict(s:Simulation,step:xp.Step,d:Drive,air:Air)->Simulation {
    let falling=advance(s,step,d,air);
    let linked=constrain(falling,d.lengths,step.h2);
    let tied=attract(linked,d.ties,step.h2);
    let x=spheres(linked,tied,d.spheres);
    return Simulation{..linked,motion:Motion{..linked.motion,positions:x}};
}
pub fn finish(s:Simulation,positions:List<r.Point>,h:f64)->Simulation {
    var x:Buffer<r.Point>=Buffer.empty();
    var v:Buffer<r.Point>=Buffer.empty();
    var i:u32=0;
    let predicted=s.motion.positions;
    let velocities=s.motion.velocities;
    let previous=s.previous;
    for node in s.net.points {
        let p=xp.stored(positions.at_or(i,predicted.at_or(i,node.rest)));
        let speed=if node.weight==0f64 {velocities.at_or(i,r.zero())}
            else {xp.stored(xp.pace(p,previous.at_or(i,p),h))};
        x=x.push(p);
        v=v.push(speed);
        i=i+1;
    }
    return Simulation{..s,motion:Motion{..s.motion,positions:x.freeze(),velocities:v.freeze()}};
}
fn fieldSites(s:Simulation)->List<WindSite> {
    if !s.options.field || s.age<6 {return [];}
    return s.net.points.map_indexed(fn(i)=>fn(node)=>WindSite{at:s.motion.positions.at_or(i,node.rest),active:node.weight>0f64});
}
pub fn begin(s:Simulation,pins:List<r.Point>,h:f64,sdf:fn(r.Point)->f64)->Simulation {
    let values=fieldSites(s).map(fn(a)=>if a.active {sdf(a.at)} else {1f64});
    return cached(s,pins,h,values);
}
fn cached(s:Simulation,pins:List<r.Point>,h:f64,values:List<f64>)->Simulation {
    let checked=nearby(Simulation{..s,tears:[]},values);
    return if s.options.substepPins {checked} else {anchors(checked,pins,h)};
}
pub fn solve(s:Simulation,h:xp.Step,t:f64,d:Drive)->Simulation {
    let q=driven(s,d,h.h);
    let w=d.wind.at_or(0,steady(r.zero()));
    let air=sample(q,t,length(d.wind)>0,fn(point,time)=>breeze(w,point,time));
    return predict(q,h,d,air);
}
fn start(s:Simulation,d:Drive,h:f64)->Simulation {
    return cached(s,d.pins,h,[]);
}
// Each positive interval has an explicit end time. Non-fixed playback
// shortens it from the start, so the last pin sample is always at 'time'.
fn times(h:xp.Step,time:f64,n:u32)->List<f64> {
    let initial:Buffer<u32>=buffer_fill(n,0);
    let rows=initial.freeze();
    return rows.map_indexed(fn(i)=>fn(unused)=>time-h.dt+f64_from_u32(i+1)*h.h);
}
fn advanceN(s:Simulation,seconds:f64,time:f64,steps:u32,drive:fn(Motion,f64)->Drive,
    project:fn(Batch)->List<r.Point>)->Simulation {
    let h=xp.timestep(seconds,steps,s.options.fixed,s.options.damp);
    let initial=start(s,drive(s.motion,time),h.h);
    return foldl(times(h,time,steps),initial,fn(t)=>fn(q)=>through(solve(q,h,t,drive(q.motion,t)),h.h,t,project));
}
fn through(moved:Simulation,h:f64,t:f64,project:fn(Batch)->List<r.Point>)->Simulation {
    return finish(moved,project(batch(moved,t)),h);
}
pub fn stepWith(s:Simulation,seconds:f64,time:f64,steps:u32,drive:fn(Motion,f64)->Drive,
    project:fn(Batch)->List<r.Point>)->Result<Simulation,String> {
    return if seconds<=0f64 {Ok(s)} else {if steps==0 {Err("XPBD substeps must be a positive integer")}
        else {Ok(advanceN(s,seconds,time,steps,drive,project))}};
}
pub fn step(s:Simulation,seconds:f64,time:f64,d:Drive)->Simulation {
    if seconds<=0f64 {return s;}
    return advanceN(s,seconds,time,s.options.substeps,fn(m,t)=>d,fn(row)=>row.positions);
}
// The SDF path samples only on alternate substeps. Its gradient stencil
// is in world space and is independent of contactField's radius stencil.
record Instant {time:f64,index:u32,}
fn moments(h:xp.Step,time:f64,n:u32)->List<Instant> {
    return times(h,time,n).map_indexed(fn(i)=>fn(t)=>Instant{time:t,index:i});
}
fn collideField(moved:Simulation,values:List<f64>)->Simulation {
    let x=field(moved,values);
    return Simulation{..moved,motion:Motion{..moved.motion,positions:x}};
}
fn collide(moved:Simulation,sub:u32,sdf:fn(r.Point)->f64)->Simulation {
    return collideField(moved,probes(moved,sub).map(sdf));
}
// The field, moving constraints and custom projection share one velocity
// recovery. Performing separate steps would integrate gravity twice and
// sample the anchors and the near-field cache at the wrong instants.
pub fn stepFieldWith(s:Simulation,seconds:f64,time:f64,steps:u32,drive:fn(Motion,f64)->Drive,
    sdf:fn(r.Point)->f64,project:fn(Batch)->List<r.Point>)->Result<Simulation,String> {
    if seconds<=0f64 {return Ok(s);}
    if steps==0 {return Err("XPBD substeps must be a positive integer");}
    let h=xp.timestep(seconds,steps,s.options.fixed,s.options.damp);
    let pins=if s.options.substepPins || length(s.net.pins)==0 {idle().pins} else {drive(s.motion,time).pins};
    let first=begin(s,pins,h.h,sdf);
    return Ok(foldl(moments(h,time,steps),first,fn(t)=>fn(q)=>
        through(collide(solve(q,h,t.time,drive(q.motion,t.time)),t.index,sdf),h.h,t.time,project)));
}
pub fn stepField(s:Simulation,seconds:f64,time:f64,d:Drive,sdf:fn(r.Point)->f64)->Simulation {
    if seconds<=0f64 {return s;}
    let n=s.options.substeps;
    let h=xp.timestep(seconds,n,s.options.fixed,s.options.damp);
    let first=begin(s,d.pins,h.h,sdf);
    return foldl(moments(h,time,n),first,fn(t)=>fn(q)=>resolved(collide(solve(q,h,t.time,d),t.index,sdf),h.h));
}
fn resolved(moved:Simulation,h:f64)->Simulation {return finish(moved,moved.motion.positions,h);}

// Spatial wind is evaluated at each current face center or dragged point,
// after moving the pins. As in stepFieldWith, recover velocity only once.
record WindSite {at:r.Point,active:Bool,}
record WindSites {probes:List<WindSite>,faces:u32,}
fn windSites(s:Simulation)->WindSites {
    let x=s.motion.positions;
    let flags=s.motion.broken;
    let faces=s.net.faces.map(fn(f)=>WindSite{at:center(x,f),active:!guarded(f.guards,flags)});
    let points=s.net.points.map_indexed(fn(i)=>fn(p)=>WindSite{at:x.at_or(i,p.rest),active:p.weight!=0f64 && p.drag!=0f64});
    return WindSites{probes:faces.concat(points),faces:length(faces)};
}
pub fn stepWind(s:Simulation,seconds:f64,time:f64,d:Drive,wind:fn(r.Point,f64)->r.Point)->Simulation {
    if seconds<=0f64 {return s;}
    let h=xp.timestep(seconds,s.options.substeps,s.options.fixed,s.options.damp);
    var q:Simulation=start(s,d,h.h);
    for t in times(h,time,s.options.substeps) {
        let a=driven(q,d,h.h);
        let sites=windSites(a);
        let values=sites.probes.map(fn(p)=>if p.active {wind(p.at,t)} else {r.zero()});
        q=resolved(windy(a,h,d,sites,values),h.h);
    }
    return q;
}

// ku-motion.fromFlow clears the output vector between calls. Ink fields
// return that vector by value, including when they fill only one component.
pub fn fromFlow(p:r.Point,time:f64,flow:fn(f64,f64,f64,f64,r.Point)->r.Point)->r.Point {
    return flow(p.x,p.y,p.z,time,r.zero());
}

// A live solver can acquire another panel or strand after its first tick.
// Append in registration order, keeping existing point IDs, cuts, cached
// near-field membership and velocity history. The next normal refresh
// includes the new points, just as when growing the JS typed arrays.
pub fn extend(s:Simulation,extra:Net)->Simulation {
    let tail=sim(extra,s.options);
    let a=s.motion;
    let b=tail.motion;
    let motion=Motion{positions:a.positions.concat(b.positions),velocities:a.velocities.concat(b.velocities),
        broken:a.broken.concat(b.broken)};
    return Simulation{..s,net:append(s.net,tail.net),motion:motion,previous:s.previous.concat(tail.previous)};
}
// A late link takes its default rest length from the *current* pose.
pub fn connect(s:Simulation,a:u32,b:u32,compliance:f64,tear:f64,guards:List<u32>,rest:Option<f64>)->Result<Simulation,String> {
    let x=s.motion.positions;
    if a>=length(x) || b>=length(x) {return Err("Unknown attachment point");}
    if !foldl(guards,true,fn(i)=>fn(ok)=>ok && i<length(s.net.links)) {return Err("Unknown attachment guard");}
    let size=rest.fold(fn(q)=>q,fn(u)=>xp.distance(x.at_or(a,r.zero()),x.at_or(b,r.zero())));
    let edge=Link{..link(a,b,size,compliance,tear),guards:guards};
    let net=Net{..s.net,links:s.net.links.concat([edge])};
    return Ok(Simulation{..s,net:net,motion:Motion{..s.motion,broken:s.motion.broken.concat([false])}});
}

// The batch runs once after sphere and field collisions. It can move pins
// and the previous positions as well as the predicted pose. Point contacts
// then run only on mobile nodes and see those Float32 writes immediately.
record ContactSite {index:u32,position:r.Point,previous:r.Point,radius:f64,time:f64,}
record Projection {positions:List<r.Point>,previous:List<r.Point>,}
pub fn unchanged(b:Batch)->Projection {return Projection{positions:b.positions,previous:b.previous};}
fn site(b:Batch,i:u32)->ContactSite {
    return ContactSite{index:i,position:b.positions.at_or(i,r.zero()),previous:b.previous.at_or(i,r.zero()),
        radius:b.points.at_or(i,none()).radius,time:b.time};
}
fn commitBatch(q:Simulation,edit:Projection)->Simulation {
    let n=length(q.net.points);
    let x=edit.positions.take(n).concat(q.motion.positions.drop(length(edit.positions)));
    let p=edit.previous.take(n).concat(q.previous.drop(length(edit.previous)));
    return Simulation{..q,motion:Motion{..q.motion,positions:x.map(fn(v)=>xp.stored(v))},previous:p.map(fn(v)=>xp.stored(v))};
}
fn freeSites(q:Simulation,t:f64)->List<ContactSite> {
    let b=batch(q,t);
    return b.positions.map_indexed(fn(i)=>fn(p)=>site(b,i)).filter(fn(a)=>b.points.at_or(a.index,none()).weight!=0f64);
}
fn storeContacts(q:Simulation,h:f64,sites:List<ContactSite>,updates:List<Option<r.Point>>)->Simulation {
    var x:Buffer<r.Point>=buffer(q.motion.positions);
    var i:u32=0;
    for a in sites {
        let v=updates.at_or(i,None).fold(fn(p)=>p,fn(u)=>a.position);
        x=x.set(a.index,v);
        i=i+1;
    }
    return finish(q,x.freeze(),h);
}
fn contacts(q:Simulation,t:f64,h:f64,project:fn(ContactSite)->Option<r.Point>)->Simulation {
    let sites=freeSites(q,t);
    return storeContacts(q,h,sites,sites.map(project));
}
fn windy(s:Simulation,h:xp.Step,d:Drive,sites:WindSites,values:List<r.Point>)->Simulation {
    let air=Air{faces:values.take(sites.faces),points:values.drop(sites.faces)};
    return predict(s,h,d,air);
}
pub fn windMove(q:Simulation,d:Drive,h:xp.Step,t:f64,wind:fn(r.Point,f64)->r.Point)->Simulation {
    let held=driven(q,d,h.h);
    let sites=windSites(held);
    let values=sites.probes.map(fn(p)=>if p.active {wind(p.at,t)} else {r.zero()});
    return windy(held,h,d,sites,values);
}
fn editedContact(hit:Simulation,last:u32,t:f64,h:f64,projectBatch:fn(Batch,List<Tear>)->Projection,
    project:fn(ContactSite)->Option<r.Point>)->Simulation {
    let edited=projectBatch(batch(hit,t),hit.tears.drop(last));
    return contacts(commitBatch(hit,edited),t,h,project);
}
// A named callback composes the stages without re-integrating the
// interval. The time belongs to the end of this particular substep.
record Tick {step:xp.Step,time:f64,index:u32,priorTears:u32,}
fn tick(h:xp.Step,t:Instant,q:Simulation)->Tick {
    return Tick{step:h,time:t.time,index:t.index,priorTears:length(q.tears)};
}
pub fn stepPipeline(s:Simulation,seconds:f64,time:f64,steps:u32,pins:List<r.Point>,
    sdf:fn(r.Point)->f64,substep:fn(Simulation,Tick)->Simulation)->Result<Simulation,String> {
    if seconds<=0f64 {return Ok(s);}
    if steps==0 {return Err("XPBD substeps must be a positive integer");}
    let h=xp.timestep(seconds,steps,s.options.fixed,s.options.damp);
    let initial=begin(s,pins,h.h,sdf);
    return Ok(foldl(moments(h,time,steps),initial,fn(t)=>fn(q)=>substep(q,tick(h,t,q))));
}
pub fn projectWith(moved:Simulation,t:Tick,sdf:fn(r.Point)->f64,
    projectBatch:fn(Batch,List<Tear>)->Projection,project:fn(ContactSite)->Option<r.Point>)->Simulation {
    return editedContact(collide(moved,t.index,sdf),t.priorTears,t.time,t.step.h,projectBatch,project);
}

// One interval for scene-driven cloth and preview proxies. Sample animated
// targets before the wind, then resolve spheres and the shared SDF cache
// before reconstructing velocity from the previous Float32 pose.
pub fn stepEnvironment(s:Simulation,seconds:f64,time:f64,drive:fn(Motion,f64)->Drive,
    wind:fn(r.Point,f64)->r.Point,sdf:fn(r.Point)->f64)->Simulation {
    if seconds<=0f64 {return s;}
    let h=interval(s,seconds);
    let initial=begin(s,drive(s.motion,time).pins,h.h,sdf);
    return foldl(moments(h,time,s.options.substeps),initial,fn(t)=>fn(q)=>
        resolved(collide(windMove(q,drive(q.motion,t.time),h,t.time,wind),t.index,sdf),h.h));
}
fn interval(s:Simulation,seconds:f64)->xp.Step {
    return xp.timestep(seconds,s.options.substeps,s.options.fixed,s.options.damp);
}

// Bind existing node IDs after a solver has started. These operations must
// leave the prior positions, accumulator and velocity history intact.
pub fn drag(s:Simulation,index:u32,k:f64)->Result<Simulation,String> {
    if index>=length(s.net.points) || !is_finite(k) {return Err("Invalid drag point");}
    let old=s.net.points.at_or(index,none());
    let nodes=buffer(s.net.points).set(index,Point{..old,drag:xp.single(k)}).freeze();
    return Ok(Simulation{..s,net:Net{..s.net,points:nodes}});
}
fn validTargets(nodes:u32,items:List<Target>)->Bool {
    return foldl(items,true,fn(t)=>fn(ok)=>ok && t.index<nodes && valid([t.at],1) && is_finite(t.compliance));
}
fn validFace(f:Face,n:u32,links:u32)->Bool {
    return f.a<n && f.b<n && f.c<n && is_finite(f.air) && foldl(f.guards,true,fn(k)=>fn(ok)=>ok && k<links);
}
pub fn attach(s:Simulation,pins:List<Target>,ties:List<Target>,faces:List<Face>)->Result<Simulation,String> {
    let count=length(s.net.points);
    if !validTargets(count,pins) || !validTargets(count,ties) ||
        !foldl(faces,true,fn(f)=>fn(ok)=>ok && validFace(f,count,length(s.net.links))) {return Err("Invalid solver binding");}
    var rows:Buffer<Point>=buffer(s.net.points);
    for t in pins {
        let node=rows.at_or(t.index,none());
        rows=rows.set(t.index,Point{..node,weight:0f64});
    }
    let next=Net{..s.net,points:rows.freeze(),pins:s.net.pins.concat(pins),ties:s.net.ties.concat(ties),
        faces:s.net.faces.concat(faces)};
    return Ok(Simulation{..s,net:next});
}
