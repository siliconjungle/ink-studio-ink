module Studio.RenderSpatialGrade;
import "portlens_pacing.ink" as lens;
import "portlens_render.ink" as render;
import "rig.ink" as r;
import "std:json" as json;

// rendering/spatial-grade.js. Names are in Object.keys(channels) order.
// Each cell occupies four byte lanes, x advancing fastest.
record Bounds {min:r.Point,max:r.Point,size:r.Point,}
record Grade {bounds:Bounds,names:List<String>,bytes:List<u32>,}
record Mask {kind:String,field:String,path:List<String>,space:String,invert:Bool,range:Bool,interpolation:String,}
pub fn mask(name:String)->Mask {
    let m=lens.mask();
    return Mask{kind:m.kind,field:m.field,path:[name],space:m.space,invert:false,range:false,interpolation:m.interpolation};
}
pub fn channel(grade:Option<Grade>,m:Mask)->f64 {
    let q=render.Query{kind:m.kind,field:m.field,count:f64_from_u32(length(m.path)),space:m.space,
        invert:m.invert,range:m.range,interpolation:m.interpolation};
    return grade.fold(fn(g)=>render.channel(g.names,m.path.at_or(0,""),q),fn(u)=> -1f64);
}
fn axis(lo:f64,hi:f64,n:f64)->Bool {
    return is_finite(lo) && is_finite(hi) && hi>lo && n>=1f64 && n<=64f64 && floor(n)==n;
}
fn valid(b:Bounds,names:List<String>)->Bool {
    if length(names)<1 || length(names)>4 {return false;}
    var unique:Bool=true;
    for name in names {unique=unique && length(names.filter(fn(v)=>v==name))==1;}
    return unique && axis(b.min.x,b.max.x,b.size.x) && axis(b.min.y,b.max.y,b.size.y) && axis(b.min.z,b.max.z,b.size.z);
}
fn index(v:f64)->u32 {return u32_from_f64(v).fold(fn(i)=>i,fn(u)=>0);}
record Location {point:r.Point,lane:u32,offset:u32,}
fn location(b:Bounds,step:r.Point,lanes:f64,i:u32)->Location {
    let k=floor(f64_from_u32(i)/lanes);
    let lane=index(f64_from_u32(i)-k*lanes);
    let row=floor(k/b.size.x);
    let z=floor(row/b.size.y);
    let y=row-z*b.size.y;
    let x=k-row*b.size.x;
    let point=r.point(b.min.x+(x+0.5f64)*step.x,b.min.y+(y+0.5f64)*step.y,b.min.z+(z+0.5f64)*step.z);
    return Location{point:point,lane:lane,offset:4*index(k)+lane};
}
// No valid byte can equal 256. Stop at the first bad sample without
// building a parallel list of positions or evaluating later callbacks.
fn store(bytes:Buffer<u32>,at:Location,names:List<String>,sampler:fn(String,r.Point)->f64)->Buffer<u32> {
    let v=sampler(names.at_or(at.lane,""),at.point);
    if !is_finite(v) {return bytes.set(0,256);}
    return bytes.set(at.offset,index(render.quantize(v)));
}
pub fn bake(b:Bounds,names:List<String>,sampler:fn(String,r.Point)->f64)->Result<Grade,String> {
    if !valid(b,names) {return Err("Expected a bounded grade volume and one to four named samplers");}
    let step=render.spacing(b.min,b.max,b.size);
    let cells=index(b.size.x*b.size.y*b.size.z);
    let empty:Buffer<u32>=buffer_fill(4*cells,0);
    let out:Buffer<u32>=repeat_until(cells*length(names),empty,fn(bytes)=>bytes.at_or(0,0)==256,
        fn(i)=>fn(bytes)=>store(bytes,location(b,step,f64_from_u32(length(names)),i),names,sampler));
    if out.at_or(0,0)==256 {return Err("Non-finite spatial grade sample");}
    return Ok(Grade{bounds:b,names:names,bytes:out.freeze()});
}

record Value {name:String,amount:f64,}
record Reply {status:String,value:List<Value>,}
record Cached {point:r.Point,reply:Reply,}
record Context {grade:Option<Grade>,invSpan:r.Point,last:Option<Cached>,}
record Query {name:String,point:r.Point,args:json.Json,}
record Probe {next:Context,reply:Reply,}
fn inverse(b:Bounds)->r.Point {
    return r.point(render.reciprocal(b.min.x,b.max.x),render.reciprocal(b.min.y,b.max.y),render.reciprocal(b.min.z,b.max.z));
}
pub fn context(grade:Option<Grade>)->Context {
    return Context{grade:grade,invSpan:grade.fold(fn(g)=>inverse(g.bounds),fn(u)=>r.zero()),last:None};
}
fn lane(bytes:List<u32>,corners:List<render.Corner>,i:u32)->f64 {
    return render.value(corners,corners.map(fn(t)=>f64_from_u32(bytes.at_or(index(t.index)+i,0))));
}
fn sample(g:Grade,p:r.Point,inv:r.Point)->Reply {
    let lo=g.bounds.min;
    let uv=r.point(render.normalized(p.x,lo.x,inv.x),render.normalized(p.y,lo.y,inv.y),render.normalized(p.z,lo.z,inv.z));
    let taps=render.corners(uv,g.bounds.size);
    let values=g.names.map_indexed(fn(i)=>fn(name)=>Value{name:name,amount:lane(g.bytes,taps,i)});
    return Reply{status:"ok",value:values};
}
fn local(c:Context,g:Grade,p:r.Point)->Probe {
    let hit=c.last.fold(fn(v)=>v.point.x==p.x && v.point.y==p.y && v.point.z==p.z,fn(u)=>false);
    if hit {return Probe{next:c,reply:c.last.fold(fn(v)=>v.reply,fn(u)=>absent())};}
    let result=sample(g,p,c.invSpan);
    return Probe{next:Context{..c,last:Some(Cached{point:p,reply:result})},reply:result};
}
fn absent()->Reply {return Reply{status:"absent",value:[]};}
// Keep the caller's other surface effects outside the context. Only query
// dispatch is intercepted. Pass next to subsequent probes for cache reuse.
pub fn probeWith(c:Context,q:Query,prior:fn(Query)->Option<Reply>)->Probe {
    if q.name==lens.mask().field && c.grade.fold(fn(g)=>true,fn(u)=>false) {
        return c.grade.fold(fn(g)=>local(c,g,q.point),fn(u)=>Probe{next:c,reply:absent()});
    }
    return Probe{next:c,reply:prior(q).fold(fn(v)=>v,fn(u)=>absent())};
}
pub fn probe(c:Context,name:String,p:r.Point)->Probe {
    return probeWith(c,Query{name:name,point:p,args:json.null()},fn(q)=>None);
}
