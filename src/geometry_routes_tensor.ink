module Studio.GeometryRoutesTensor;
import "geometry_routes.ink" as route;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_strips.ink" as strip;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "portcurve_strips.ink" as kernel;
import "portauthor_records.ink" as records;
import "std:binary64_decimal" as digits;
import "js_math.ink" as js;
import "rig.ink" as v;

record Component {kind:String,origin:p.UV,angle:f64,radius:f64,strength:f64,falloff:f64,}
record Field {components:List<kernel.Component>,fallback:f64,}
record Axes {major:p.UV,minor:p.UV,strength:f64,}
pub fn component(kind:String)->Component {
    return Component{kind:kind,origin:p.uv(0f64,0f64),angle:0f64,radius:js.infinity(),strength:1f64,falloff:2f64};
}
fn positive(x:f64)->Bool {return is_finite(x)&&x>1e-8f64;}
fn valid(c:Component)->Bool {
    return (c.kind=="grid" || c.kind=="radial" || c.kind=="ring") && hull.valid(c.origin) && is_finite(c.angle) &&
        (c.radius==js.infinity() || positive(c.radius)) && positive(c.strength) && positive(c.falloff);
}
fn numeric(c:Component)->kernel.Component {
    return kernel.Component{origin:strip.coords(c.origin),angle:c.angle,radius:c.radius,strength:c.strength,
        falloff:c.falloff,radial:c.kind!="grid",ring:c.kind=="ring"};
}
pub fn tensor(components:List<Component>,fallback:f64)->Result<Field,String> {
    if length(components)==0 || length(components)>256 || !is_finite(fallback) {
        return Err("Street tensors need one or more directional components");
    }
    if !foldl(components,true,fn(c)=>fn(ok)=>ok && valid(c)) {return Err("Invalid street tensor component");}
    return Ok(Field{components:components.map(fn(c)=>numeric(c)),fallback:fallback});
}
fn axes(field:Field,pt:p.UV)->Axes {
    let t=kernel.tensor(field.components,pt.x,pt.y,field.fallback);
    return Axes{major:strip.uv(t.major),minor:strip.uv(t.minor),strength:t.strength};
}
pub fn sample(field:Field,x:f64,z:f64)->Result<Axes,String> {
    if !is_finite(x) || !is_finite(z) {return Err("Street tensor coordinates must be finite");}
    return Ok(axes(field,p.uv(x,z)));
}
fn direction(field:Field,pt:p.UV,family:String)->p.UV {
    let a=axes(field,pt);
    return if family=="minor" {a.minor} else {a.major};
}
fn domain(b:p.Span)->Bool {return hull.valid(b.lo)&&hull.valid(b.hi)&&b.lo.x<b.hi.x&&b.lo.y<b.hi.y;}
fn domainIssue()->String {return "Street generation needs bounded XZ coordinates, a height sampler and an optional mask";}
fn inside(b:p.Span,q:p.UV)->Bool {return q.x>=b.lo.x && q.y>=b.lo.y && q.x<=b.hi.x && q.y<=b.hi.y;}
fn move(q:p.UV,d:p.UV,step:f64)->p.UV {return p.uv(q.x+d.x*step,q.y+d.y*step);}
fn opposite(q:p.UV)->p.UV {return p.uv(-q.x,-q.y);}
fn aligned(q:p.UV,prior:p.UV)->p.UV {
    let size=plan.size(q);
    let direction0=if plan.dot(q,prior)<0f64 {opposite(q)} else {q};
    return p.uv(direction0.x/size,direction0.y/size);
}
fn good(q:p.UV)->Bool {return hull.valid(q) && positive(plan.size(q));}
record Seed {id:Option<String>,point:p.UV,family:String,}
record Root {id:String,point:p.UV,family:String,}
record Options {bounds:p.Span,step:f64,length:f64,maxSteps:u32,}
record Street {id:String,family:String,route:route.Route,}
record ResultSet {streets:List<Street>,steps:u32,}
pub fn seed(q:p.UV)->Seed {return Seed{id:None,point:q,family:"major"};}
pub fn defaults(bounds:p.Span)->Options {return Options{bounds:bounds,step:0.28f64,length:12f64,maxSteps:60000};}
fn streetId(i:u32)->String {
    return string_concat("street-",digits.finite(f64_from_u32(i)).fold(fn(x)=>x,fn(err)=>""));
}
fn roots(seeds:List<Seed>,o:Options)->Result<List<Root>,String> {
    if length(seeds)==0 || length(seeds)>4096 || !positive(o.step) || !positive(o.length) || o.maxSteps==0 || o.maxSteps>300000 {
        return Err("Tensor traces need a field, seeded points and bounded step settings");
    }
    if !domain(o.bounds) {return Err(domainIssue());}
    var used:Map<u32,List<String>>=Map.empty();
    var rows:Buffer<Root>=Buffer.empty();
    var ok:Bool=true;
    for seed0 in seeds {
        let i=rows.len();
        let id=seed0.id.fold(fn(x)=>x,fn(u)=>streetId(i));
        let key=m.unsigned(records.hashText(id,None));
        let bucket=used.get_or(key,[]);
        let duplicate=foldl(bucket,false,fn(x)=>fn(found)=>found || x==id);
        ok=ok && !duplicate && id!="" && hull.valid(seed0.point) && (seed0.family=="major" || seed0.family=="minor");
        rows=rows.push(Root{id:id,point:seed0.point,family:seed0.family});
        used=used.set(key,bucket.concat([id]));
    }
    if !ok {return Err("Street seeds need unique IDs, XZ points, and a valid tensor family");}
    return Ok(rows.freeze());
}

// Orient each unoriented axis against the preceding direction. The
// midpoint selects the new heading and each half has its own visited cells.
record Draft {root:Root,points:List<p.UV>,}
record Run {
    root:Root,index:u32,phase:String,at:p.UV,point:p.UV,initial:p.UV,prior:p.UV,back:Bool,travelled:f64,step:f64,
    current:Buffer<p.UV>,forward:List<p.UV>,visited:Map<u64,List<f64>>,streets:Buffer<Draft>,steps:u32,issue:String,
}
fn start(root:Root,index:u32,streets:Buffer<Draft>,steps:u32)->Run {
    let zero=p.uv(0f64,0f64);
    return Run{root:root,index:index,phase:"seed",at:root.point,point:root.point,initial:zero,prior:zero,back:false,
        travelled:0f64,step:0f64,current:Buffer.empty(),forward:[],visited:Map.empty(),streets:streets,steps:steps,issue:""};
}
fn first(roots0:List<Root>)->Run {
    let fallback=Root{id:"",point:p.uv(0f64,0f64),family:"major"};
    return start(roots0.at_or(0,fallback),0,Buffer.empty(),0);
}
fn next(roots0:List<Root>,s:Run)->Run {
    if s.index+1==length(roots0) {return Run{..s,phase:"done"};}
    return start(roots0.at_or(s.index+1,s.root),s.index+1,s.streets,s.steps);
}
fn finishWalk(roots0:List<Root>,s:Run)->Run {
    let rows=s.current.freeze();
    if !s.back {
        return Run{..s,phase:"first",point:s.root.point,at:s.root.point,back:true,prior:opposite(s.initial),
            travelled:0f64,current:Buffer.empty(),forward:rows,visited:Map.empty()};
    }
    let points=plan.reverse(rows).concat([s.root.point]).concat(s.forward);
    let streets=if length(points)>1 {s.streets.push(Draft{root:s.root,points:points})} else {s.streets};
    return next(roots0,Run{..s,current:Buffer.empty(),streets:streets});
}
fn accept(roots0:List<Root>,o:Options,s:Run)->Run {
    let x=floor(s.at.x/(o.step*0.4f64));
    let z=floor(s.at.y/(o.step*0.4f64));
    let key=if x==0f64 {0} else {f64_bits(x)};
    let bucket=s.visited.get_or(key,[]);
    if foldl(bucket,false,fn(y)=>fn(found)=>found || y==z) {return finishWalk(roots0,s);}
    let cells=s.visited.set(key,bucket.concat([z]));
    let row=Run{..s,point:s.at,phase:"first",visited:cells,current:s.current.push(s.at),travelled:s.travelled+s.step};
    if row.travelled>=o.length || row.current.len()>=2047 {return finishWalk(roots0,row);}
    return row;
}
fn observe(roots0:List<Root>,o:Options,mask:Bool,axis:p.UV,s:Run)->Run {
    let permitted=inside(o.bounds,s.at) && mask;
    if s.phase=="seed" && !permitted {return next(roots0,s);}
    if s.phase=="first" && s.steps>=o.maxSteps {return Run{..s,issue:"Tensor traces exceed their step budget"};}
    if (s.phase=="mid" || s.phase=="end") && !permitted {return finishWalk(roots0,s);}
    if s.phase=="end" {return accept(roots0,o,s);}
    if !good(axis) {return Run{..s,issue:"Street tensor directions must be finite nonzero vectors"};}
    let direction0=aligned(axis,s.prior);
    if s.phase=="seed" {return Run{..s,phase:"first",initial:direction0,prior:direction0};}
    if s.phase=="first" {
        let d=js.min(o.step,o.length-s.travelled);
        return Run{..s,phase:"mid",step:d,steps:s.steps+1,prior:direction0,at:move(s.point,direction0,d/2f64)};
    }
    return Run{..s,phase:"end",prior:direction0,at:move(s.point,direction0,s.step)};
}
record Drafts {streets:List<Draft>,steps:u32,issue:String,}
fn drafts(s:Run)->Drafts {return Drafts{streets:s.streets.freeze(),steps:s.steps,issue:s.issue};}
record Input {rows:List<Root>,issue:String,limit0:u32,}
fn prepare(seeds:List<Seed>,o:Options)->Input {
    let result=roots(seeds,o);
    let rows=result.fold(fn(x)=>x,fn(err)=>[]);
    let issue=result.fold(fn(x)=>"",fn(err)=>err);
    return Input{rows:rows,issue:issue,limit0:if issue=="" {length(rows)+3*o.maxSteps+1} else {0}};
}
fn trace(input:Input,o:Options,vector:fn(p.UV,String)->p.UV,mask:fn(f64,f64)->Bool)->Drafts {
    let state=Run{..first(input.rows),issue:input.issue};
    return drafts(repeat_until(input.limit0,state,fn(s)=>s.phase=="done" || s.issue!="",
        fn(i)=>fn(s)=>observe(input.rows,o,mask(s.at.x,s.at.y),vector(s.at,s.root.family),s)));
}
fn world(pt:p.UV,y:f64)->v.Point {return v.point(pt.x,y,pt.y);}
fn realize(d:Draft,points:List<v.Point>)->Result<Street,String> {
    if !foldl(points,true,fn(pt)=>fn(ok)=>ok && is_finite(pt.y)) {return Err("Street height must be finite");}
    let path=route.polyline(points,route.upward());
    if path.error!=0 {return Err("Route segments need distinct points and finite length");}
    return Ok(Street{id:d.root.id,family:d.root.family,route:path});
}
fn result(d:Drafts,rows:List<Result<Street,String>>)->Result<ResultSet,String> {
    if d.issue!="" {return Err(d.issue);}
    var streets:Buffer<Street>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            error=row.fold(fn(street)=>"",fn(err)=>err);
            let empty=Street{id:"",family:"",route:route.invalid(1)};
            streets=streets.push(row.fold(fn(street)=>street,fn(err)=>empty));
        }
    }
    if error!="" {return Err(error);}
    return Ok(ResultSet{streets:streets.freeze(),steps:d.steps});
}
pub fn followSampled(seeds:List<Seed>,o:Options,vector:fn(p.UV,String)->p.UV,height:fn(f64,f64)->f64,
        mask:fn(f64,f64)->Bool)->Result<ResultSet,String> {
    let d=trace(prepare(seeds,o),o,vector,mask);
    return result(d,d.streets.map(fn(s)=>realize(s,s.points.map(fn(q)=>world(q,height(q.x,q.y))))));
}
pub fn followTensor(field:Field,seeds:List<Seed>,o:Options,height:fn(f64,f64)->f64,mask:fn(f64,f64)->Bool)->Result<ResultSet,String> {
    return followSampled(seeds,o,fn(pt,family)=>direction(field,pt,family),height,mask);
}
