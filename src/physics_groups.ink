module StudioPhysicsGroups;
import "rig.ink" as r;
import "geometry_math.ink" as g;
import "portworld_core.ink" as core;
import "physics_colliders.ink" as hull;
import "physics_contacts.ink" as c;
import "physics_world.ink" as w;

// pu41-world-contact-motion.js. The root name is the translation owner.
// An empty name denotes a mount fixed to the world, with no dynamic root.
record Bend {axis:u32,offsets:List<r.Point>,}
record Body {
    bend:Option<Bend>,
    id:String,entity:String,material:String,root:String,fixed:Bool,mass:f64,friction:f64,
    position:r.Point,rotation:r.Matrix,velocity:r.Point,angular:r.Point,parts:List<hull.Primitive>,simple:Bool,
}
pub fn rigid(id:String,at:r.Point,parts:List<hull.Primitive>)->Body {
    return Body{bend:None,id:id,entity:id,material:"stone",root:id,fixed:false,mass:1f64,friction:-1f64,
        position:at,rotation:r.identity(),velocity:r.zero(),angular:r.zero(),parts:parts,simple:false};
}
pub fn box(id:String,at:r.Point,half:r.Point)->Body {return Body{..rigid(id,at,[hull.box(half)]),simple:true};}
pub fn blank()->Body {return rigid("",r.zero(),[]);}
pub fn index(rows:List<Body>,id:String)->u32 {
    let n=length(rows);
    return repeat_until(n,0,fn(i)=>rows.at_or(i,blank()).id==id,fn(i)=>fn(q)=>q+1);
}
pub fn find(rows:List<Body>,id:String)->Body {return rows.at_or(index(rows,id),blank());}
record Sheet {system:String,surfaces:List<c.Fabric>,}
record Options {floor:Bool,ground:f64,friction:f64,measure:Bool,fabric:List<Sheet>,rolling:List<String>,}
pub fn options()->Options {return Options{floor:false,ground:0f64,friction:-1f64,measure:false,fabric:[],rolling:[]};}
record Group {root:u32,mass:f64,inverse:f64,}
record Impact {
    a:String,b:String,partA:u32,partB:i32,normal:r.Point,at:f64,speed:f64,system:String,seat:c.Hit,
    measured:Bool,point:r.Point,basis:String,slip:r.Point,impulse:r.Point,
}
// pu41 adjust calls onContact before moving either owner. The same
// receipt gives onGround its root and speed or identifies the loaded sheet.
// These include settlement impulses, unlike the timed flight impacts.
record Push {
    a:String,b:String,root:String,partA:u32,partB:i32,normal:r.Point,speed:f64,impulse:f64,
    ground:Bool,system:String,seat:c.Hit,
}
record Prepared {
    pushes:List<Push>,
    bodies:List<Body>,units:List<Group>,opts:Options,impacts:List<Impact>,loads:List<w.Reaction>,
    remaining:f64,limited:Bool,moved:Bool,
}
fn eps()->f64 {return 1e-8f64;}
fn finite(p:r.Point)->Bool {return is_finite(p.x) && is_finite(p.y) && is_finite(p.z);}
fn validPart(p:hull.Primitive)->Bool {
    if !is_finite(p.radius) || p.radius<0f64 || !foldl(p.points,true,fn(x)=>fn(ok)=>ok && finite(x)) {return false;}
    if length(p.faces)==0 {return length(p.points)==2 && p.radius>0f64;}
    return p.radius==0f64 && length(p.faces)>=4 && length(p.points)>=4 &&
        foldl(p.faces,true,fn(f)=>fn(ok)=>ok && length(f.nodes)>=3 && g.len(f.normal)>eps() && hull.boundary(p.points,f));
}
// The permanent bend stores local offsets only. Recompose its geometry
// from the current half sizes, translation and rotation on every query.
fn validBend(q:Bend)->Bool {
    if q.axis>2 || length(q.offsets)<3 || length(q.offsets)>13 {return false;}
    return foldl(q.offsets,true,fn(v)=>fn(ok)=>ok && finite(v) && c.dim(v,q.axis)==0f64);
}
pub fn bent(body:Body,axis:u32,offsets:List<r.Point>)->Result<Body,String> {
    let q=Bend{axis:axis,offsets:offsets};
    if !body.simple || !validBend(q) {return Err("Invalid saved permanent bend");}
    return Ok(Body{..body,bend:Some(q)});
}
pub fn bendOf(b:Body)->Option<hull.Bend> {
    return b.bend.fold(fn(q)=>Some(hull.Bend{axis:q.axis,offsets:q.offsets,position:b.position,
        rotation:b.rotation,half:hull.half(b.parts)}),fn(u)=>None);
}
fn physical(b:Body)->List<hull.Primitive> {
    return bendOf(b).fold(fn(q)=>hull.sections(q),fn(u)=>b.parts);
}
fn valid(body:Body)->Bool {
    if !body.bend.fold(fn(q)=>body.simple && validBend(q),fn(u)=>true) {return false;}
    return core.identifier(body.id) && core.identifier(body.entity) && body.mass>0f64 && is_finite(body.mass) &&
        finite(body.position) && finite(body.velocity) && finite(body.angular) && finite(body.rotation.x) &&
        finite(body.rotation.y) && finite(body.rotation.z) && length(body.parts)>=1 && length(body.parts)<=12 &&
        foldl(body.parts,true,fn(p)=>fn(ok)=>ok && validPart(p));
}
fn unit(rows:List<Body>,body:Body)->Group {
    let k=index(rows,body.root);
    let root=rows.at_or(k,blank());
    if k>=length(rows) || root.fixed {return Group{root:k,mass:0f64,inverse:0f64};}
    let total=foldl(rows,0f64,fn(b)=>fn(m)=>if b.root==body.root {m+b.mass} else {m});
    return Group{root:k,mass:total,inverse:1f64/total};
}
fn sorted(rows:List<Body>)->List<Body> {
    let names=rows.map(fn(b)=>b.id);
    return core.agent_order([names]).map(fn(slot)=>rows.at_or(slot.i,blank()));
}
fn consistent(rows:List<Body>)->Bool {
    var prev:String="";
    var ok:Bool=true;
    for b in rows {
        if b.id==prev || !valid(b) {ok=false;}
        if b.root!="" && find(rows,b.root).root!=b.root {ok=false;}
        prev=b.id;
    }
    return ok;
}
fn ready(rows:List<Body>,opts:Options)->Prepared {
    let bindings=rows.map(fn(b)=>unit(rows,b));
    return Prepared{pushes:[],bodies:rows,units:bindings,opts:opts,impacts:[],loads:[],remaining:0f64,limited:false,moved:false};
}
// KIT.world.contactMotion.prepare
pub fn prepare(bodies:List<Body>,opts:Options)->Result<Prepared,String> {
    if length(bodies)>512 || !is_finite(opts.ground) || length(opts.fabric)>16 {return Err("Invalid contact options");}
    let rows=sorted(bodies);
    if !consistent(rows) {return Err("Invalid rigid body or translation owner");}
    return Ok(ready(rows,opts));
}
fn binding(s:Prepared,i:u32)->Group {return s.units.at_or(i,Group{root:length(s.bodies),inverse:0f64,mass:0f64});}
fn bodyAt(s:Prepared,i:u32)->Body {return s.bodies.at_or(i,blank());}
fn velocity(s:Prepared,a:Group)->r.Point {return if a.inverse>0f64 {bodyAt(s,a.root).velocity} else {r.zero()};}
fn drift(s:Prepared,i:u32,dt:f64)->r.Point {return r.scale(velocity(s,binding(s,i)),dt);}
pub fn geometry(body:Body)->hull.Geometry {
    if body.bend==None {return hull.identified(body.id,body.material,body.parts,body.position,body.rotation);}
    let out=hull.identified(body.id,body.material,physical(body),body.position,body.rotation);
    return hull.Geometry{..out,bend:bendOf(body)};
}
fn envelope(body:Body)->hull.Envelope {return hull.envelope(physical(body),body.position,body.rotation);}
pub fn move(s:Prepared,duration:f64)->Prepared {
    if duration<=0f64 {return s;}
    let rows=s.bodies.map_indexed(fn(i)=>fn(b)=>Body{..b,position:r.add(b.position,drift(s,i,duration))});
    return Prepared{..s,bodies:rows};
}
record Event {a:u32,b:u32,hit:hull.Contact,system:String,seat:c.Hit,}
fn none()->Event {return Event{a:0,b:0,hit:hull.missing(),system:"",seat:c.absent()};}
fn plain(i:u32,j:u32,h:hull.Contact)->Event {return Event{..none(),a:i,b:j,hit:h};}
fn speedAt(s:Prepared,a:Group,p:r.Point)->r.Point {
    if a.inverse==0f64 {return r.zero();}
    let row=bodyAt(s,a.root);
    return c.contact_velocity(row.velocity,row.angular,p,row.position);
}
fn boundsOf(s:Prepared,i:u32,part:u32)->hull.Bounds {
    let member=bodyAt(s,i);
    return hull.extent(physical(member).at_or(part,hull.empty()),member.position,member.rotation);
}
fn pointAt(s:Prepared,e:Event)->r.Point {
    if e.seat.hit {return e.seat.point;}
    let left=boundsOf(s,e.a,e.hit.a);
    if e.b<length(s.bodies) {return hull.midpoint(left,boundsOf(s,e.b,e.hit.b));}
    let mid=hull.midpoint(left,left);
    return r.point(mid.x,s.opts.ground,mid.z);
}
fn recordHit(s:Prepared,t:Prepared,e:Event,speed:f64,dt:f64)->Impact {
    let right=e.b<length(s.bodies);
    let a=binding(s,e.a);
    let b=binding(s,e.b);
    let n=e.hit.normal;
    let p=if s.opts.measure {pointAt(s,e)} else {r.zero()};
    let owner=if a.inverse>0f64 {a} else {b};
    let sign=if a.inverse>0f64 {1f64} else {-1f64};
    let impulse=r.scale(r.sub(velocity(s,owner),velocity(t,owner)),sign*owner.mass);
    let slip=c.tangent(r.sub(speedAt(s,a,p),speedAt(s,b,p)),n);
    let basis=if e.seat.hit {"surface"} else {if right {"overlap"} else {"ground"}};
    return Impact{a:bodyAt(s,e.a).id,b:bodyAt(s,e.b).id,partA:e.hit.a,partB:if right {i32_from_f64(f64_from_u32(e.hit.b)).fold(fn(v)=>v,fn(u)=>-1)} else {-1},
        normal:n,at:1f64-s.remaining/dt,speed:speed,system:e.system,seat:e.seat,measured:s.opts.measure,point:p,
        basis:basis,slip:if s.opts.measure {slip} else {r.zero()},impulse:if s.opts.measure {impulse} else {r.zero()}};
}

fn groundDrag(v:r.Point,approach:f64,coefficient:f64,floor:f64)->r.Point {
    let speed=g.len(r.point(v.x,0f64,v.z));
    if speed==0f64 || (coefficient<0f64 && floor<0f64) {return v;}
    let mu=if coefficient>=0f64 && floor>=0f64 {sqrt(coefficient*floor)} else {r.max(coefficient,floor)};
    let keep=r.max(0f64,1f64-mu*approach/speed);
    return r.point(v.x*keep,v.y,v.z*keep);
}
fn reposition(s:Prepared,i:u32,a:Group,b:Group,q:c.Response)->Body {
    let member=binding(s,i);
    let row=bodyAt(s,i);
    if member.inverse==0f64 {return row;}
    if member.root==a.root {
        return Body{..row,position:r.add(row.position,q.da),velocity:if i==a.root {q.va} else {row.velocity}};
    }
    if member.root==b.root {
        return Body{..row,position:r.add(row.position,q.db),velocity:if i==b.root {q.vb} else {row.velocity}};
    }
    return row;
}
fn transfer(s:Prepared,e:Event,a:Group,speed:f64)->List<w.Reaction> {
    if !e.seat.hit || speed<=eps() {return s.loads;}
    let force=r.scale(e.hit.normal,speed*a.mass);
    let item=w.reaction(e.seat,bodyAt(s,e.a).id,force);
    return w.addReaction(s.loads,w.Reaction{..item,system:e.system,entity:bodyAt(s,e.a).entity});
}
pub fn clearPushes(s:Prepared)->Prepared {return Prepared{..s,pushes:[]};}
fn notify(s:Prepared,e:Event,a:Group,q:c.Response)->List<Push> {
    if q.speed<=eps() {return s.pushes;}
    let right=e.b<length(s.bodies);
    let part=i32_from_f64(f64_from_u32(e.hit.b)).fold(fn(v)=>v,fn(u)=>-1);
    let push=Push{a:bodyAt(s,e.a).id,b:bodyAt(s,e.b).id,root:bodyAt(s,a.root).id,
        partA:e.hit.a,partB:choose(right,part,-1),normal:e.hit.normal,speed:q.speed,impulse:q.impulse,
        ground:!right && !e.seat.hit,system:e.system,seat:e.seat};
    return s.pushes.concat([push]);
}
// A zero dt marks overlap cleanup. Its reactions are real loads, although
// only contacts along a timed flight belong to the impacts event stream.
fn adjust(s:Prepared,e:Event,dt:f64)->Prepared {
    let a=binding(s,e.a);
    let b=binding(s,e.b);
    let depth=if dt==0f64 && e.hit.gap< -eps() {-e.hit.gap} else {0f64};
    let start=c.response(velocity(s,a),velocity(s,b),a.inverse,b.inverse,e.hit.normal,depth);
    if dt==0f64 && depth==0f64 && start.speed<=eps() {return s;}
    let rolling=foldl(s.opts.rolling,false,fn(k)=>fn(found)=>found || k==bodyAt(s,a.root).id);
    let ground=!rolling && !e.seat.hit && e.b>=length(s.bodies) && start.speed>eps();
    let after=if ground {groundDrag(start.va,start.speed,bodyAt(s,e.a).friction,s.opts.friction)} else {start.va};
    let q=c.Response{..start,va:after};
    let bodies=s.bodies.map_indexed(fn(i)=>fn(row)=>reposition(s,i,a,b,q));
    let t=Prepared{..s,bodies:bodies,moved:true,loads:transfer(s,e,a,q.speed),pushes:notify(s,e,a,q)};
    if dt==0f64 {return t;}
    return Prepared{..t,impacts:s.impacts.concat([recordHit(s,t,e,q.speed,dt)])};
}
fn earlier(best:Event,e:Event,n:u32)->Bool {
    if !best.hit.hit {return true;}
    if e.hit.time!=best.hit.time {return e.hit.time<best.hit.time;}
    if e.a!=best.a {return e.a<best.a;}
    if e.b==n {return best.b!=n;}
    return best.b!=n && e.b<best.b;
}
record Search {state:Prepared,best:Event,duration:f64,}
fn visit(scan:Search,e:Event)->Search {
    if !e.hit.hit {return scan;}
    if scan.duration==0f64 {return Search{..scan,state:adjust(scan.state,e,0f64)};}
    if earlier(scan.best,e,length(scan.state.bodies)) {return Search{..scan,best:e};}
    return scan;
}
fn floorHit(scan:Search,i:u32)->Search {
    let s=scan.state;
    if binding(s,i).inverse==0f64 {return scan;}
    let shape=envelope(bodyAt(s,i));
    let gap=shape.bounds.low.y-s.opts.ground;
    let t=c.floor_time(gap,velocity(s,binding(s,i)).y,scan.duration);
    if t<0f64 {return scan;}
    let hit=hull.Contact{..hull.missing(),hit:true,a:shape.foot,normal:r.point(0f64,-1f64,0f64),gap:gap,time:t};
    return visit(scan,plain(i,length(s.bodies),hit));
}
fn fabricHit(scan:Search,i:u32)->Search {
    let s=scan.state;
    if binding(s,i).inverse==0f64 {return scan;}
    let shape=envelope(bodyAt(s,i));
    let boxAt=shape.bounds;
    let center=hull.midpoint(boxAt,boxAt);
    let p=r.point(center.x,boxAt.low.y,center.z);
    let d=drift(s,i,scan.duration);
    let skin=if scan.duration==0f64 {r.min(0.12f64,(boxAt.high.y-boxAt.low.y)*0.5f64)} else {0f64};
    var best:Search=scan;
    for sheet in s.opts.fabric {
        let h=c.sweep(sheet.surfaces,p,d,skin);
        if h.hit {
            let hit=hull.Contact{..hull.missing(),hit:true,a:shape.foot,normal:h.normal,gap:h.gap,time:h.time};
            best=visit(best,Event{a:i,b:length(s.bodies),hit:hit,system:sheet.system,seat:h});
        }
    }
    return best;
}
record Span {index:u32,motion:r.Point,bounds:hull.Bounds,shape:hull.Geometry,}
fn span(s:Prepared,i:u32,duration:f64)->Span {
    let shape=geometry(bodyAt(s,i));
    let d=drift(s,i,duration);
    return Span{index:i,motion:d,bounds:hull.stretched(shape.bounds,d),shape:shape};
}
fn vacant()->Span {
    let shape=hull.nothing();
    return Span{index:0,motion:r.zero(),bounds:shape.bounds,shape:shape};
}
fn before(a:Span,b:Span)->Bool {
    return a.bounds.low.x<b.bounds.low.x || (a.bounds.low.x==b.bounds.low.x && a.index<b.index);
}
// Sweep and prune uses the bounds at the start of a pass. A preceding
// overlap correction can still change the narrow-phase geometry.
fn mergePass(rows:List<Span>,width:u32)->List<Span> {
    var merged:Buffer<Span>=Buffer.empty();
    var base:u32=0;
    var i:u32=0;
    var j:u32=width;
    var k:u32=0;
    for item in rows {
        let a=rows.at_or(i,vacant());
        let b=rows.at_or(j,vacant());
        if i<base+width && (j>=length(rows) || j>=base+width*2 || before(a,b)) {
            merged=merged.push(a);
            i=i+1;
        } else {
            merged=merged.push(b);
            j=j+1;
        }
        k=k+1;
        if k==base+width*2 {
            base=k;
            i=k;
            j=k+width;
        }
    }
    return merged.freeze();
}
fn intervals(initial:List<Span>)->List<Span> {
    var rows:List<Span>=initial;
    var width:u32=1;
    for stage in 0..9 {
        if width<length(rows) {rows=mergePass(rows,width);}
        width=width*2;
    }
    return rows;
}
fn eligible(a:Group,b:Group)->Bool {
    return a.root!=b.root && (a.inverse>0f64 || b.inverse>0f64);
}
record Pair {a:u32,b:u32,}
record Queue {scan:Search,rows:List<Span>,pairs:List<Pair>,}
fn partner(rows:List<Span>,i:u32,j:u32)->Bool {
    return rows.at_or(j,vacant()).bounds.low.x<=rows.at_or(i,vacant()).bounds.high.x+eps();
}
fn possible(s:Prepared,a:Span,b:Span,rows:Buffer<Pair>)->Buffer<Pair> {
    if !eligible(binding(s,a.index),binding(s,b.index)) || !hull.intersects(a.bounds,b.bounds) {return rows;}
    let pair=if a.index<b.index {Pair{a:a.index,b:b.index}} else {Pair{a:b.index,b:a.index}};
    return rows.push(pair);
}
fn shortlist(scan:Search)->Queue {
    if length(scan.state.bodies)<2 {return Queue{scan:scan,rows:[],pairs:[]};}
    let raw=scan.state.bodies.map_indexed(fn(i)=>fn(b)=>span(scan.state,i,scan.duration));
    let sorted=intervals(raw);
    var keys:Buffer<Pair>=Buffer.empty();
    var i:u32=0;
    for a in sorted {
        let count:u32=repeat_until(length(sorted)-i-1,0,fn(k)=>!partner(sorted,i,i+1+k),fn(j)=>fn(k)=>k+1);
        let cursor=i+1;
        keys=repeat_until(count,keys,fn(out)=>false,fn(k)=>fn(out)=>possible(scan.state,a,sorted.at_or(cursor+k,vacant()),out));
        i=i+1;
    }
    return Queue{scan:scan,rows:raw,pairs:keys.freeze()};
}
fn relative(a:Span,b:Span,stationary:Bool)->hull.Contact {
    if stationary {return hull.contact(a.shape,b.shape);}
    return hull.sweep(a.shape,b.shape,r.sub(a.motion,b.motion),false);
}
fn orderedPair(scan:Search,rows:List<Span>,p:Pair)->Search {
    let hit=if scan.duration==0f64 && scan.state.moved {
        hull.contact(geometry(bodyAt(scan.state,p.a)),geometry(bodyAt(scan.state,p.b)))
    } else {relative(rows.at_or(p.a,vacant()),rows.at_or(p.b,vacant()),scan.duration==0f64)};
    return visit(scan,plain(p.a,p.b,hit));
}
fn pairs(q:Queue)->Search {
    return foldl(q.pairs,q.scan,fn(pair)=>fn(scan)=>orderedPair(scan,q.rows,pair));
}
fn surfaces(s:Prepared,duration:f64)->Search {
    let n=length(s.bodies);
    let start=Search{state:s,best:none(),duration:duration};
    let floors=if s.opts.floor {repeat_until(n,start,fn(t)=>false,fn(i)=>fn(t)=>floorHit(t,i))} else {start};
    return if length(s.opts.fabric)>0 {repeat_until(n,floors,fn(t)=>false,fn(i)=>fn(t)=>fabricHit(t,i))} else {floors};
}
fn hits(s:Prepared,duration:f64)->Search {return pairs(shortlist(surfaces(s,duration)));}
fn resolve(s:Prepared)->Prepared {return hits(Prepared{..s,moved:false},0f64).state;}
pub fn settle(s:Prepared,iterations:u32)->Prepared {
    return repeat_until(iterations,Prepared{..s,moved:true},fn(t)=>!t.moved,fn(i)=>fn(t)=>resolve(t));
}
record Flight {state:Prepared,cleanup:u32,}
fn landing(s:Prepared,event:Event,dt:f64,iterations:u32)->Flight {
    if !event.hit.hit {return Flight{state:Prepared{..move(s,s.remaining),remaining:0f64},cleanup:0};}
    let travel=event.hit.time*s.remaining;
    let at=Prepared{..move(s,travel),remaining:s.remaining-travel};
    let after=adjust(at,event,dt);
    return Flight{state:Prepared{..after,limited:event.hit.limited},cleanup:iterations};
}
// Keep cleanup and travel in one bounded loop. All cleanup iterations
// complete before the next flight, even on a hit at the end of the tick.
fn advance(t:Flight,dt:f64,iterations:u32)->Flight {
    if t.cleanup==0 {return landing(t.state,hits(t.state,t.state.remaining).best,dt,iterations);}
    let settled=resolve(t.state);
    return Flight{state:settled,cleanup:if settled.moved {t.cleanup-1} else {0}};
}
fn done(t:Flight)->Bool {
    return t.state.limited || (t.cleanup==0 && (t.state.remaining<=eps() || length(t.state.impacts)>=64));
}
pub fn sweep(s:Prepared,dt:f64,iterations:u32)->Prepared {
    let start=Flight{state:Prepared{..s,impacts:[],remaining:dt,limited:false},cleanup:0};
    let after=repeat_until(64*(iterations+1),start,fn(t)=>done(t),fn(i)=>fn(t)=>advance(t,dt,iterations)).state;
    return Prepared{..after,limited:after.limited || after.remaining>eps()};
}
