module Studio.RenderDrivenMask;

import "std:json" as json;
import "render_field_query.ink" as query;
import "render_spatial_grade.ink" as spatial;
import "render_stage_masks.ink" as masks;
import "render_stage_material.ink" as mat;
import "render_stage_settings.ink" as settings;
import "surface_look.ink" as read;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "render_effect_context.ink" as bank;
import "render_mask_mapping.ink" as mapping;

// Resolved mask settings are validated once per rule, never at a
// splat. Axis masks use rest space by default. Queries use world space.
record Options {world:Bool,lo:f64,hi:f64,mode:u32,invert:Bool,}
record Bound {surface:Option<mat.Mask>,screen:Option<spatial.Mask>,}
fn mode(name:String)->u32 {
    if name=="smooth" {return 0;}
    if name=="step" {return 1;}
    return choose(name=="linear",2,3);
}
fn options(m:List<json.Member>,isQuery:Bool)->Result<Options,String> {
    let space=settings.option(m,"space",if isQuery {"world"} else {"rest"});
    let invert=json.lookup(m,"invert").fold(fn(x)=>x,fn(unit)=>json.boolean(false));
    let k=mode(settings.option(m,"interpolation","smooth"));
    let range=json.lookup(m,"range").fold(fn(x)=>v.items(x),fn(unit)=>[json.number("0"),json.number("1")]);
    if length(range)!=2 || (space!="world" && space!="rest") || k>2 ||
        (invert!=json.boolean(true) && invert!=json.boolean(false)) {return Err("Invalid resolved mask settings");}
    let lo=v.number(range.at_or(0,json.null()));
    let hi=v.number(range.at_or(1,json.null()));
    if !(hi>lo) || !is_finite(hi-lo) {return Err("Invalid resolved mask range");}
    return Ok(Options{world:space=="world",lo:lo,hi:hi,mode:k,invert:invert==json.boolean(true)});
}
fn direction(raw:json.Json)->r.Point {
    let axis=v.text(raw);
    if axis=="x" {return r.point(1f64,0f64,0f64);}
    if axis=="y" {return r.point(0f64,1f64,0f64);}
    if axis=="z" {return r.point(0f64,0f64,1f64);}
    return read.vector(raw);
}
fn axisMask(m:List<json.Member>,o:Options)->Result<Bound,String> {
    let axis=direction(json.lookup(m,"axis").fold(fn(raw)=>raw,fn(unit)=>json.text("y")));
    let origin=json.lookup(m,"origin").fold(fn(raw)=>read.vector(raw),fn(unit)=>r.zero());
    let base=mat.axis(axis,origin,o.lo,o.hi,o.mode,o.invert)?;
    return Ok(Bound{surface:Some(mat.Mask{..base,world:o.world}),screen:None});
}
fn property(raw:json.Json)->String {
    let n=v.number(raw);
    if n==0f64 {return "0";}
    if n>=0f64 && n<=9007199254740991f64 && floor(n)==n {
        return json.as_number(query.scalar(n)).fold(fn(token)=>token,fn(e)=>"");
    }
    return v.text(raw);
}
fn request(m:List<json.Member>)->Result<query.Query,String> {
    let field=settings.option(m,"field","");
    let raw=json.lookup(m,"path").fold(fn(path)=>path,fn(unit)=>json.array([]));
    let path=json.elements(raw).map_err(fn(e)=>"Expected an array of keys or indices")?;
    let fallback:Option<f64>=json.lookup(m,"fallback").fold(fn(x)=>Some(v.number(x)),fn(unit)=>None);
    let q=query.Query{field:field,path:path.map(fn(key)=>property(key)),args:json.lookup(m,"args"),fallback:fallback};
    if !query.valid(q) {return Err("Invalid query mask");}
    return Ok(q);
}
fn source(q:query.Query,grade:Option<spatial.Grade>)->Result<masks.Source,String> {
    if grade!=None && q.field=="spatial-grade" && length(q.path)==1 && q.args==None {
        return masks.query(grade,q.path.at_or(0,""),q.fallback);
    }
    return masks.queried(q);
}
fn queried(m:List<json.Member>,o:Options,grade:Option<spatial.Grade>)->Result<Bound,String> {
    let q=request(m)?;
    let resolved=source(q,grade)?;
    let mask=mat.projected(resolved,o.world,o.lo,o.hi,o.mode,o.invert)?;
    let screen=spatial.Mask{kind:"query",field:q.field,path:q.path,space:if o.world {"world"} else {"rest"},
        invert:o.invert,range:v.has(m,"range"),interpolation:settings.option(m,"interpolation","smooth")};
    return Ok(Bound{surface:Some(mask),screen:Some(screen)});
}
record Binding {mask:Bound,context:bank.Context,}
record Named {name:String,channel:String,projection:masks.Projection,opts:Options,}
enum Request {Local(Bound),Projected(Named),}
// Validate shape, projection and interpolation before sampling a field.
// A named source is acquired only after its whole request is well formed.
fn mapped(source:masks.Source,o:Options)->Result<Bound,String> {
    let item=mat.projected(source,o.world,o.lo,o.hi,o.mode,o.invert)?;
    return Ok(Bound{surface:Some(item),screen:None});
}
fn requestFor(raw:Option<json.Json>,grade:Option<spatial.Grade>)->Result<Request,String> {
    if raw==None || raw==Some(json.boolean(false)) {
        return Ok(Request.Local(Bound{surface:None,screen:None}));
    }
    let m=raw.fold(fn(doc)=>v.fields(doc),fn(unit)=>[]);
    let kind=settings.option(m,"type","");
    let o=options(m,kind=="query")?;
    if kind=="axis" || kind=="query" {
        let value=if kind=="axis" {axisMask(m,o)} else {queried(m,o,grade)};
        let direct=value?;
        return Ok(Request.Local(direct));
    }
    let projection=mapping.projection(json.lookup(m,"projection"))?;
    if kind=="field" {
        let name=v.text(v.get(m,"field"));
        let channel=v.text(v.get(m,"channel"));
        return Ok(Request.Projected(Named{name:name,channel:channel,projection:projection,opts:o}));
    }
    let image=mapping.prepare(kind,m,projection)?;
    let imageMask=mapped(image,o)?;
    return Ok(Request.Local(imageMask));
}
fn finish(bound:bank.Bound,spec:Named)->Result<Binding,String> {
    let direct=mapped(masks.boundField(bound,spec.projection),spec.opts)?;
    return Ok(Binding{mask:direct,context:bound.next});
}
pub fn prepareIn(raw:Option<json.Json>,context:bank.Context)->Result<Binding,String> {
    let job=requestFor(raw,context.grade)?;
    // Surface uploads sample undeformed centers at zero. Keep the
    // snapshot in the returned context for other rules and cameras.
    return match job {
        Request.Local(value)=>Ok(Binding{mask:value,context:context}),
        Request.Projected(spec)=>bank.bind(context,spec.name,spec.channel,0f64).fold(
            fn(bound)=>finish(bound,spec),fn(e)=>Err(e)),
    };
}
pub fn prepare(raw:Option<json.Json>,grade:Option<spatial.Grade>)->Result<Bound,String> {
    let bound=prepareIn(raw,bank.Context{entries:[],grade:grade})?;
    return Ok(bound.mask);
}
