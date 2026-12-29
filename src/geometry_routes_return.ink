module Studio.GeometryRoutesReturn;
import "geometry_routes_reserve.ink" as zone;
import "geometry_routes_strips.ink" as strip;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_sight.ink" as sight;
import "geometry_routes_visibility.ink" as vis;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;

record Options {occupiedHalfWidth:f64,halfWidth:f64,toeExtension:f64,clearance:f64,maxLength:f64,
    obstacles:List<List<p.UV>>,endApproach:Option<List<p.UV>>,}
record Outcome {status:String,points:List<p.UV>,length:f64,}
pub fn defaults(occupiedHalfWidth:f64,halfWidth:f64)->Options {
    return Options{occupiedHalfWidth:occupiedHalfWidth,halfWidth:halfWidth,toeExtension:0f64,clearance:0.025f64,
        maxLength:300f64,obstacles:[],endApproach:None};
}
fn none(status:String)->Outcome {return Outcome{status:status,points:[],length:0f64};}
fn valid(approach:List<p.UV>,destination:p.UV,o:Options)->Bool {
    return hull.ring(approach,2,256) && hull.valid(destination) && strip.positive(o.occupiedHalfWidth) &&
        strip.positive(o.halfWidth) && is_finite(o.clearance) && o.clearance>=0f64 && is_finite(o.toeExtension) &&
        o.toeExtension>=0f64 && strip.positive(o.maxLength) && foldl(o.obstacles,true,fn(row)=>fn(ok)=>ok && hull.ring(row,3,256));
}
fn approachFrame(points:List<p.UV>,end:p.UV,o:Options)->Result<zone.Frame,String> {
    if !valid(points,end,o) {return Err("Return paths need bounded planar geometry, positive widths and ordered clearances");}
    let aligned=o.endApproach.fold(fn(row)=>hull.ring(row,2,256) && strip.distance(end,p.get(row,0))<=1e-8f64,fn(u)=>true);
    if !aligned {return Err("An end approach must start at the destination and have bounded planar geometry");}
    return zone.frame(points);
}
fn arrange(f:zone.Frame,approach:List<p.UV>,destination:p.UV,o:Options,reach:f64)->Result<zone.Layout,String> {
    let region=zone.reserve(approach.map(fn(q)=>zone.project(f,q)),o.occupiedHalfWidth,o.toeExtension,reach)?;
    let pin=zone.project(f,destination);
    if o.endApproach==None {return Ok(zone.exits(pin,o.clearance,reach,region));}
    let incoming=o.endApproach.fold(fn(row)=>row,fn(u)=>[]);
    return zone.incoming(f,incoming,pin,region,o.occupiedHalfWidth,o.toeExtension,reach);
}
record Obstacles {blockers:List<List<p.UV>>,masks:List<zone.Mask>,size:u32,}
fn prepare(f:zone.Frame,obstacles:List<List<p.UV>>,reach:f64)->Result<Obstacles,String> {
    var blockers:Buffer<List<p.UV>>=Buffer.empty();
    var masks:Buffer<zone.Mask>=Buffer.empty();
    var size:u32=0;
    var issue:String="";
    for ring in obstacles {
        if issue=="" {
            let result=hull.convexFootprint(ring.map(fn(pt)=>zone.project(f,pt)),reach,Some(12));
            let row=result.fold(fn(pts)=>pts,fn(err)=>[]);
            issue=result.fold(fn(pts)=>"",fn(err)=>err);
            size=size+length(row);
            blockers=blockers.push(row);
        }
    }
    let polygons=blockers.freeze();
    for polygon in polygons {
        if issue=="" {
            let found=zone.mask(polygon);
            issue=found.fold(fn(x)=>"",fn(err)=>err);
            masks=masks.push(found.fold(fn(x)=>x,fn(err)=>zone.Mask{origin:p.uv(0f64,0f64),planes:[]}));
        }
    }
    if issue!="" {return Err(issue);}
    return Ok(Obstacles{blockers:polygons,masks:masks.freeze(),size:size});
}
fn middle(entry:p.UV,exit:zone.Exit,obstacles:Obstacles)->Result<sight.Found,String> {
    let a=sight.point(entry,0f64);
    let b=sight.point(exit.point,0f64);
    if strip.distance(entry,exit.point)<=1e-8f64 {return Ok(sight.Found{status:"ok",points:[a],links:[],work:sight.zero()});}
    let budget=sight.Options{..sight.defaults(),maxVertices:420,maxTests:200000};
    return vis.find(a,b,exit.barriers.concat(obstacles.blockers),budget,sight.open());
}
fn path(f:zone.Frame,end:p.UV,pin:p.UV,found:sight.Found)->Outcome {
    var points:Buffer<p.UV>=Buffer.empty();
    var prev:p.UV=p.uv(0f64,0f64);
    var total:f64=0f64;
    for pt in found.points.map(fn(q)=>plan.vec(q)).concat([pin]) {
        let delta=strip.distance(pt,prev);
        if delta>1e-8f64 {
            if points.len()==0 {points=points.push(f.origin);}
            else {points=points.push(zone.lift(f,prev));}
            prev=pt;
            total=total+delta;
        }
    }
    return Outcome{status:"ok",points:points.push(end).freeze(),length:total};
}
record Search {frame:zone.Frame,destination:p.UV,layout:zone.Layout,obstacles:Obstacles,o:Options,}
record Best {shape:Outcome,exhausted:Bool,clear:Bool,issue:String,}
fn leads(d:Search,exit:zone.Exit)->Result<Bool,String> {
    if zone.blocked(exit.point,d.layout.pin,d.obstacles.masks) {return Ok(false);}
    if d.o.endApproach==None {return Ok(true);}
    let overlap=zone.overlaps(exit.point,d.layout.pin,d.o.halfWidth,d.layout.occupied)?;
    return Ok(!overlap);
}
fn attempt(d:Search,exit:zone.Exit,best:Best)->Result<Best,String> {
    let open=leads(d,exit)?;
    if !open {return Ok(best);}
    let found=middle(d.layout.entry,exit,d.obstacles)?;
    let state=Best{..best,clear:true,exhausted:best.exhausted || found.status=="budget"};
    if found.status!="ok" {return Ok(state);}
    let shape=path(d.frame,d.destination,d.layout.pin,found);
    if shape.length>d.o.maxLength || (state.shape.status=="ok" && shape.length>=state.shape.length-1e-8f64) {return Ok(state);}
    return Ok(Best{..state,shape:shape});
}
fn selectReturn(d:Search)->Result<Outcome,String> {
    let origin=p.uv(0f64,0f64);
    let overlap=zone.overlaps(origin,d.layout.entry,d.o.halfWidth,d.layout.occupied)?;
    if overlap || zone.blocked(origin,d.layout.entry,d.obstacles.masks) {return Ok(none("blocked-pin"));}
    let base:u32=if d.o.endApproach==None {6} else {10};
    if base+d.obstacles.size>420 {return Ok(none("budget"));}
    var best:Best=Best{shape:none(""),exhausted:false,clear:false,issue:""};
    for exit in d.layout.exits {
        if best.issue=="" {
            let choice=attempt(d,exit,best);
            best=choice.fold(fn(x)=>x,fn(err)=>Best{..best,issue:err});
        }
    }
    if best.issue!="" {return Err(best.issue);}
    if best.shape.status=="ok" {return Ok(best.shape);}
    if best.exhausted {return Ok(none("budget"));}
    return Ok(none(if best.clear {"unreachable"} else {"blocked-pin"}));
}
pub fn fitReturn(approach:List<p.UV>,destination:p.UV,o:Options)->Result<Outcome,String> {
    let f=approachFrame(approach,destination,o)?;
    if strip.distance(f.origin,destination)<=1e-8f64 {return Ok(none("blocked-pin"));}
    if length(o.obstacles)>32 {return Ok(none("budget"));}
    let reach=o.halfWidth+o.clearance;
    let layout=arrange(f,approach,destination,o,reach)?;
    if length(layout.exits)==0 {return Ok(none("blocked-pin"));}
    let obstacles=prepare(f,o.obstacles,reach)?;
    return selectReturn(Search{frame:f,destination:destination,layout:layout,obstacles:obstacles,o:o});
}
