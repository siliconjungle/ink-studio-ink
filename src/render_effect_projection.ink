module Studio.RenderEffectProjection;

import "std:json" as j;
import "pixel_values.ink" as v;
import "rig.ink" as r;
import "geometry_math.ink" as math;
import "surface_look.ink" as look;
import "splats_effects.ink" as fx;
import "render_mask_mapping.ink" as mapping;
import "render_stage_masks.ink" as mask;
import "render_mask_raster.ink" as art;
import "render_effect_indexed.ink" as indexed;
import "render_effect_patterns.ink" as pattern;
import "render_effect_ramp.ink" as ramp;
import "render_effect_surface.ink" as surface;
import "render_effect_registry.ink" as reg;

// splat-effects.js coordinates + layer. Field samples are in unscaled
// mapped space (or XYZ for a volume), before scroll and distortion.
record Channels {source:String,cover:String,reveal:String,contour:String,band:String,u:String,v:String,}
record Layout {
    space:Bool,projection:mask.Projection,scroll:fx.UV,range:fx.UV,warp:f64,scale:f64,width:f64,
}
record Program {
    channels:Channels,layout:Layout,tint:r.Point,colors:List<r.Point>,paint:pattern.Pattern,
    settings:j.Json,ink:Bool,blend:String,
}
record Pixel {rgb:r.Point,amount:f64,coverage:f64,glint:f64,}
record Sample {incident:surface.Incident,footprint:f64,base:r.Point,}
record Event {
    name:String,settings:j.Json,sample:Sample,time:f64,u:f64,v:f64,x:f64,y:f64,
    field:List<reg.Value>,initial:Pixel,
}
fn channel(m:List<j.Member>,key:String)->Result<String,String> {
    let name=v.text(v.get(m,key));
    if v.has(m,key) && name=="" {return Err("Expected a named projected field or channel");}
    return Ok(name);
}
fn unpack(m:List<j.Member>)->Result<Channels,String> {
    let source=channel(m,"field")?;
    let cover=channel(m,"maskChannel")?;
    let reveal=channel(m,"revealChannel")?;
    let contour=channel(m,"contourChannel")?;
    let band=channel(m,"bandChannel")?;
    let warp=v.items(v.get(m,"warpChannels"));
    let u=v.text(warp.at_or(0,j.null()));
    let vv=v.text(warp.at_or(1,j.null()));
    if v.has(m,"warpChannels") && (length(warp)!=2 || u=="" || vv=="") {
        return Err("Projected warp requires a pair of field channels");
    }
    return Ok(Channels{source:source,cover:cover,reveal:reveal,contour:contour,band:band,u:u,v:vv});
}
fn names(a:Channels)->List<String> {
    return [a.cover,a.reveal,a.contour,a.band,a.u,a.v].filter(fn(s)=>s!="");
}
fn channels(m:List<j.Member>,name:String,c:reg.Registry)->Result<Channels,String> {
    let a=unpack(m)?;
    if !reg.available(c,a.source,names(a)) {return Err("Unknown projected field or channel");}
    if name=="contour" && a.contour=="" {return Err("Contours need a contourChannel");}
    if name=="bands" {
        if a.band=="" || v.has(m,"colors") {return Err("Field bands need bandChannel and their own colors");}
    } else {
        if a.band!="" || v.has(m,"bands") {return Err("Only field bands accept bandChannel or bands");}
    }
    return Ok(a);
}
fn span(m:List<j.Member>)->fx.UV {
    if !v.has(m,"range") {return mask.uv(0f64,1f64);}
    return art.pair(m,"range",0f64);
}
fn layout(m:List<j.Member>)->Result<Layout,String> {
    let space=art.option(m,"space","rest");
    let projection=mapping.projection(j.lookup(m,"projection"))?;
    let scroll=art.pair(m,"scroll",0f64);
    let range=span(m);
    let warp=look.value(m,"warp",1f64);
    let scale=look.value(m,"scale",1f64);
    let width=look.value(m,"width",0.16f64);
    if (space!="rest" && space!="world") || !mask.validUV(scroll) || !mask.validUV(range) || range.u>=range.v ||
        !is_finite(warp) || !is_finite(scale) || scale<=0f64 || !is_finite(width) || width<=0f64 {
        return Err("Invalid projected space, scale, range, width or scroll");
    }
    return Ok(Layout{space:space=="world",projection:projection,scroll:scroll,range:range,warp:warp,scale:scale,width:width});
}
fn gradients(m:List<j.Member>,p:look.Palette)->Result<List<r.Point>,String> {
    let items=v.items(v.get(m,"colors"));
    if v.has(m,"colors") && length(items)<2 {return Err("Expected at least two projected colors");}
    return indexed.swatches(items,p);
}
pub fn prepare(m:List<j.Member>,p:look.Palette,c:reg.Registry)->Result<Program,String> {
    let name=art.option(m,"pattern","solid");
    let blend=art.option(m,"blend","mix");
    if blend!="mix" && blend!="add" && blend!="multiply" {return Err("Unknown projected color blend");}
    if !art.booleanFlag(m,"ink") {return Err("Expected a boolean ink setting");}
    let input=channels(m,name,c)?;
    let map=layout(m)?;
    let paint=pattern.prepare(name,m,p,c)?;
    let color=j.lookup(m,"color").fold(fn(q)=>q,fn(u)=>j.text("#ffffff"));
    let tint=ramp.pigment(p,color)?;
    let rows=gradients(m,p)?;
    return Ok(Program{channels:input,layout:map,tint:tint,colors:rows,paint:paint,settings:j.object(m),
        ink:v.flag(m,"ink",false),blend:blend});
}
fn distorted(raw:f64,drift:f64,time:f64,delta:f64,q:Layout)->f64 {
    return (raw+drift*time+delta*q.warp)/q.scale;
}
fn amount(s:String,values:List<reg.Value>,q:Layout)->f64 {
    if s=="" {return 1f64;}
    return fx.coverage(reg.at(values,s),q.range.u,q.range.v,0,false);
}
fn tint(a:Program,values:List<reg.Value>)->r.Point {
    let n=length(a.colors);
    if n<2 {return a.tint;}
    let c=a.channels;
    let key=if c.contour!="" {c.contour} else {if c.cover!="" {c.cover} else {c.reveal}};
    let t=r.sat(reg.at(values,key))*f64_from_u32(n-1);
    let i=math.unsigned(r.min(f64_from_u32(n-2),floor(t)));
    return math.lerp(a.colors.at_or(i,a.tint),a.colors.at_or(i+1,a.tint),t-f64_from_u32(i));
}
fn shader(p:pattern.Mode)->String {
    return match p {
        pattern.Mode.Plain=>"",pattern.Mode.Motif(a)=>"",pattern.Mode.Stepped(b)=>"",
        pattern.Mode.Rgba(t)=>"",pattern.Mode.Slots(a)=>"",pattern.Mode.Shader(name)=>name,
    };
}
fn begin(a:Program,s:Sample,uv:fx.UV,values:List<reg.Value>)->Event {
    let c=a.channels;
    let m=a.layout;
    let t=s.incident.time;
    let x=distorted(uv.u,m.scroll.u,t,reg.at(values,c.u),m);
    let y=distorted(uv.v,m.scroll.v,t,reg.at(values,c.v),m);
    let initial=Pixel{rgb:tint(a,values),amount:1f64,coverage:amount(c.reveal,values,m),glint:0f64};
    return Event{name:shader(a.paint.mode),settings:a.settings,sample:s,time:t,u:uv.u,v:uv.v,x:x,y:y,field:values,initial:initial};
}
fn motif(a:Program,i:Event,key:String)->Pixel {
    let m=a.layout;
    let level=reg.at(i.field,a.channels.contour)/m.scale;
    let gap=pattern.distance(key,i.x,i.y,level);
    let edge=0.5f64*m.width;
    let feather=r.max(0.002f64,0.5f64*i.sample.footprint/m.scale);
    let weight=fx.coverage(gap,edge,edge+feather,0,true);
    return Pixel{..i.initial,amount:weight};
}
fn apply(p:Pixel,paint:pattern.Paint)->Pixel {return Pixel{..p,rgb:paint.rgb,amount:paint.amount};}
fn evaluate(a:Program,i:Event,answer:Result<Pixel,String>)->Result<Pixel,String> {
    return match a.paint.mode {
        pattern.Mode.Plain=>Ok(i.initial),
        pattern.Mode.Motif(key)=>Ok(motif(a,i,key)),
        pattern.Mode.Stepped(b)=>Ok(apply(i.initial,pattern.stepped(b,reg.at(i.field,a.channels.band)))),
        pattern.Mode.Rgba(t)=>Ok(apply(i.initial,pattern.raster(t,i.x,i.y,i.time))),
        pattern.Mode.Slots(p)=>Ok(apply(i.initial,pattern.slots(p,i.x,i.y,i.time))),
        pattern.Mode.Shader(name)=>answer,
    };
}
fn checked(a:Program,values:List<reg.Value>,hit:Pixel)->Result<Pixel,String> {
    if !mask.finite(hit.rgb) || !is_finite(hit.amount) || !is_finite(hit.coverage) || !is_finite(hit.glint) {
        return Err("Projected shader output must be finite");
    }
    let weight=r.sat(hit.amount)*amount(a.channels.cover,values,a.layout);
    return Ok(Pixel{..hit,amount:weight,glint:if a.ink {r.max(hit.glint,weight)} else {hit.glint}});
}
pub fn unbound(i:Event)->Result<Pixel,String> {return Err("Expected a registered projected shader");}
record Site {uv:fx.UV,field:reg.Plan,}
pub fn request(a:Program,s:Sample,f:reg.Frame)->Result<Site,String> {
    if s.incident.time!=f.time {return Err("Projected sample and capture must use the same time");}
    let point=if a.layout.space {s.incident.sample.position} else {s.incident.local};
    let uv=mask.project(a.layout.projection,point);
    if !mask.validUV(uv) {return Ok(Site{uv:uv,field:reg.Plan{answers:[],requests:[]}});}
    let name=shader(a.paint.mode);
    if name!="" && !reg.registered(f.next,name) {return Err("Projected shader missing from capture");}
    let field=reg.plan(f,a.channels.source,point,uv)?;
    return Ok(Site{uv:uv,field:field});
}
pub fn event(a:Program,s:Sample,site:Site,answers:List<Result<f64,String>>)->Result<Event,String> {
    let values=reg.answer(site.field,answers)?;
    let e=begin(a,s,site.uv,values);
    if !mask.validUV(site.uv) {return Ok(Event{..e,name:""});}
    return Ok(e);
}
pub fn resolve(a:Program,i:Event,answer:Result<Pixel,String>)->Result<Pixel,String> {
    if !is_finite(i.u) || !is_finite(i.v) {
        return Ok(Pixel{rgb:a.tint,amount:0f64,coverage:if a.channels.reveal!="" {0f64} else {1f64},glint:0f64});
    }
    let hit=evaluate(a,i,answer)?;
    return checked(a,i.field,hit);
}
pub fn sample(a:Program,s:Sample,f:reg.Frame)->Result<Pixel,String> {
    let site=request(a,s,f)?;
    if length(site.field.requests)>0 {return Err("Expected a sampler for the supplied surface field");}
    let i=event(a,s,site,[])?;
    return resolve(a,i,unbound(i));
}
