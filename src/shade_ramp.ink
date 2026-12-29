module Studio.ShadeRamp;

import "std:json" as j;
import "pixel_values.ink" as v;
import "portauthor_document.ink" as doc;
import "portcolor_core.ink" as color;
import "portcolor_pigment.ink" as grid;
import "shade_spectrum.ink" as spectrum;
import "shade_paint.ink" as paint;
import "shade_mixture.ink" as mixture;
import "shade_book.ink" as books;

// A gradient samples coefficients. Its preview and a baked ramp cache
// display RGB. Restoring either snapshot never runs the RGB fit.
record Stop {at:f64,paint:paint.Paint,}
record Curve {positions:List<f64>,paints:List<paint.Paint>,interpolation:String,observer:spectrum.Observer,}
record Gradient {curve:Curve,rgb:List<List<f64>>,hex:List<u32>,}
record Ramp {rgb:List<List<f64>>,hex:List<u32>,}
record Snapshot {format:String,version:u32,rgb:List<List<f64>>,}
enum Source {Document(j.Json),Prepared(Gradient),}

fn settings(count:u32,mode:String,steps:u32)->Bool {
    return count>=2 && count<=64 && steps>=2 && steps<=4096 && (mode=="step" || mode=="linear" || mode=="smooth");
}
fn positions(values:List<f64>)->Result<List<f64>,String> {
    var previous:f64= -1f64;
    var increasing:Bool=true;
    for value in values {
        increasing=increasing && color.unit(value) && value>previous;
        previous=value;
    }
    if !increasing {return Err("Paint: gradient stops must strictly increase");}
    if values.at_or(0,1f64)!=0f64 || previous!=1f64 {return Err("Paint: gradient must cover 0–1");}
    return Ok(values);
}
fn exact(c:Curve,index:u32)->Result<paint.Paint,String> {
    var value:Result<paint.Paint,String>=Err("Paint: invalid gradient settings");
    for item in c.paints.drop(index).take(1) {value=Ok(item);}
    return value;
}
record Interval {lo:u32,hi:u32,weight:f64,}
fn interval(positions:List<f64>,mode:String,t:f64)->Interval {
    let high=color.segment(positions,t,length(positions));
    let b=positions.at_or(high,1f64);
    if high==0 || t==b {return Interval{lo:high,hi:high,weight:1f64};}
    let a=positions.at_or(high-1,0f64);
    let w=color.weight(mode,(t-a)/(b-a));
    if w==0f64 {return Interval{lo:high-1,hi:high-1,weight:w};}
    if w==1f64 {return Interval{lo:high,hi:high,weight:w};}
    return Interval{lo:high-1,hi:high,weight:w};
}
fn evaluate(c:Curve,t:f64)->Result<paint.Paint,String> {
    let part=interval(c.positions,c.interpolation,t);
    if part.lo==part.hi {return exact(c,part.lo);}
    return paint.mixture(c.observer,c.paints.drop(part.lo).take(2),[1f64-part.weight,part.weight],"Mixture");
}
pub fn sample(g:Gradient,t:f64)->Result<paint.Paint,String> {
    if !is_finite(t) {return Err("Paint: gradient coordinate must be finite");}
    return evaluate(g.curve,color.sat(t));
}
fn cache(rgb:List<List<f64>>)->Ramp {
    return Ramp{rgb:rgb,hex:rgb.map(fn(x)=>spectrum.hex(x))};
}
fn bake(c:Curve,steps:u32)->Result<Ramp,String> {
    let stops=c.paints.map(fn(p)=>p.rgb);
    var colors:Buffer<List<f64>>=Buffer.empty();
    var issue:String="";
    var i:u32=0;
    var active:u32=0;
    var rows:List<mixture.Band>=[];
    while i<steps && issue=="" limit 4096 {
        let t=grid.parameter(f64_from_u32(i),f64_from_u32(steps));
        let part=interval(c.positions,c.interpolation,t);
        if part.lo==part.hi {
            colors=colors.push(stops.at_or(part.lo,[]));
        } else {
            // Coordinates increase monotonically. Keep only the two
            // neighboring pigments until the next interval begins.
            if part.hi!=active {
                rows=mixture.bands(c.observer,c.paints.drop(part.lo).take(2));
                active=part.hi;
            }
            let item=mixture.project(rows,[1f64-part.weight,part.weight]);
            colors=colors.push(item.fold(fn(rgb)=>rgb,fn(e)=>[]));
            issue=item.fold(fn(rgb)=>"",fn(e)=>e);
        }
        i=i+1;
    }
    if issue!="" {return Err(issue);}
    return Ok(cache(colors.freeze()));
}
fn preview(curve:Curve,steps:u32)->Result<Gradient,String> {
    let ramp=bake(curve,steps)?;
    return Ok(Gradient{curve:curve,rgb:ramp.rgb,hex:ramp.hex});
}
pub fn fromStops(stops:List<Stop>,mode:String,steps:u32)->Result<Gradient,String> {
    if !settings(length(stops),mode,steps) {return Err("Paint: invalid gradient settings");}
    let times=positions(stops.map(fn(stop)=>stop.at))?;
    let curve=Curve{positions:times,paints:stops.map(fn(stop)=>stop.paint),interpolation:mode,observer:spectrum.observer()};
    return preview(curve,steps);
}
record Definition {times:List<f64>,entries:List<j.Json>,mode:String,steps:u32,}
fn validate(raw:j.Json)->Result<Definition,String> {
    let fields=v.fields(raw);
    if !doc.object(raw) || !v.only(fields,["stops","interpolation","steps"]) {return Err("Paint: invalid paint gradient");}
    let items=v.items(v.get(fields,"stops"));
    let mode=if v.has(fields,"interpolation") {v.text(v.get(fields,"interpolation"))} else {"linear"};
    let steps=if v.has(fields,"steps") {v.word(v.get(fields,"steps"),4096)} else {17};
    if !settings(length(items),mode,steps) {return Err("Paint: invalid gradient settings");}
    if length(items.filter(fn(row)=>!v.only(v.fields(row),["at","paint"])))>0 {
        return Err("Paint: gradient stops must strictly increase");
    }
    let times=positions(items.map(fn(row)=>v.number(doc.get(row,"at"))))?;
    return Ok(Definition{times:times,entries:items.map(fn(row)=>doc.get(row,"paint")),mode:mode,steps:steps});
}
fn gradientDocument(raw:j.Json)->Result<Gradient,String> {
    let def=validate(raw)?;
    let group=paint.resolveAll(paint.batch(),def.entries)?;
    let curve=Curve{positions:def.times,paints:group.paints,interpolation:def.mode,observer:group.batch.observer};
    return preview(curve,def.steps);
}
pub fn gradient(input:Source)->Result<Gradient,String> {
    return match input {Source.Document(raw)=>gradientDocument(raw),Source.Prepared(g)=>Ok(g),};
}
fn stopDocument(t:f64,p:paint.Paint)->j.Json {
    return j.object([doc.member("at",j.number(doc.token(t))),doc.member("paint",books.document(paint.snapshot(p)))]);
}
pub fn gradientSnapshot(g:Gradient)->j.Json {
    let stops=g.curve.paints.map_indexed(fn(i)=>fn(p)=>stopDocument(g.curve.positions.at_or(i,0f64),p));
    return j.object([doc.member("steps",j.number(doc.token(f64_from_u32(length(g.rgb))))),
        doc.member("interpolation",j.text(g.curve.interpolation)),doc.member("stops",j.array(stops))]);
}
pub fn bakeRamp(input:Source,options:j.Json)->Result<Ramp,String> {
    if !doc.object(options) || !v.only(v.fields(options),["steps"]) {return Err("Paint: invalid ramp settings");}
    let count=if doc.has(options,"steps") {v.word(doc.get(options,"steps"),4096)} else {256};
    if count<2 || count>4096 {return Err("Paint: ramp size must be 2–4096");}
    let source=gradient(input)?;
    if length(source.rgb)==count {return Ok(Ramp{rgb:source.rgb,hex:source.hex});}
    return bake(source.curve,count);
}
pub fn snapshot(ramp:Ramp)->Snapshot {
    return Snapshot{format:"ink-studio/paint-ramp",version:1,rgb:ramp.rgb};
}
fn valid(rgb:List<f64>)->Bool {
    return length(rgb)==3 && length(rgb.filter(fn(x)=>!color.unit(x)))==0;
}
pub fn restoreRamp(data:Snapshot)->Result<Ramp,String> {
    if data.format!="ink-studio/paint-ramp" || data.version!=1 {return Err("Paint: invalid paint ramp format");}
    if length(data.rgb)<2 || length(data.rgb)>4096 || length(data.rgb.filter(fn(rgb)=>!valid(rgb)))>0 {
        return Err("Paint: invalid paint ramp data");
    }
    return Ok(cache(data.rgb));
}
pub fn restoreDocument(definition:j.Json)->Result<Ramp,String> {
    if !v.only(v.fields(definition),["format","version","rgb"]) {return Err("Paint: invalid paint ramp format");}
    let rows=v.items(doc.get(definition,"rgb")).map(fn(row)=>v.items(row).map(fn(x)=>v.number(x)));
    return restoreRamp(Snapshot{format:doc.text(definition,"format"),version:v.word(doc.get(definition,"version"),1),rgb:rows});
}
// Ink lists are persistent. Keep any trailing components supplied by the
// caller, matching the three writes performed by the ramp sampler.
pub fn sampleInto(ramp:Ramp,t:f64,out:List<f64>)->Result<List<f64>,String> {
    if !is_finite(t) {return Err("Paint: ramp coordinate must be finite");}
    if length(out)<3 {return Err("Paint: output needs three components");}
    let range=grid.ramp_at(t,f64_from_u32(length(ramp.rgb)));
    let a=ramp.rgb.at_or(v.as_word(range.at_or(0,0f64)),[]);
    let b=ramp.rgb.at_or(v.as_word(range.at_or(1,0f64)),[]);
    return Ok(grid.blend(a,b,range.at_or(2,0f64)).concat(out.drop(3)));
}
pub fn sampleRamp(ramp:Ramp,t:f64)->Result<List<f64>,String> {return sampleInto(ramp,t,[0f64,0f64,0f64]);}

// Native Float32Array destinations round after each RGB write and leave
// all noncolor lanes alone. Require an existing three-lane allocation.
pub fn sampleF32(ramp:Ramp,t:f64,out:List<f32>)->Result<List<f32>,String> {
    if !is_finite(t) {return Err("Paint: ramp coordinate must be finite");}
    if length(out)<3 {return Err("Paint: output needs three components");}
    let rgb=sampleRamp(ramp,t)?;
    return Ok(rgb.map(fn(value)=>f32_from_f64(value)).concat(out.drop(3)));
}
