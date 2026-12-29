module Studio.ShadePaint;

import "std:json" as j;
import "pixel_values.ink" as v;
import "pixel_labels.ink" as labels;
import "surface_palette.ink" as palette;
import "portauthor_document.ink" as doc;
import "portauthor_records.ink" as records;
import "portcolor_core.ink" as color;
import "portcolor_pigment.ink" as grid;
import "js_math.ink" as math;
import "shade_spectrum.ink" as spectrum;

// A solved swatch can be reused without another RGB fit. Snapshots store the
// two independent coefficients so a later mix preserves tinting strength.
record Diagnostics {
    source:String,observer:String,gamutMapped:Bool,requestedRGB:Option<List<f64>>,maxRGBError:Option<f64>,
}
record Paint {
    name:String,rgb:List<f64>,hex:u32,reflectance:List<f64>,absorption:List<f64>,scattering:List<f64>,diagnostics:Diagnostics,
}
record Snapshot {name:String,absorption:List<f64>,scattering:List<f64>,}
enum Source {Document(j.Json),Solved(Paint),Coefficients(Snapshot),}
record Component {paint:Paint,weight:f64,}
// Keep the original FIFO of up to 256 RGB fits explicit in Ink. A batch
// belongs to a caller, so two independent books never mutate one another.
record Fit {rgb:List<f64>,samples:List<f64>,}
record Batch {observer:spectrum.Observer,fits:List<Fit>,}
record Resolved {paint:Paint,batch:Batch,}
record Solution {absorption:List<f64>,source:String,requested:List<f64>,batch:Batch,}
pub fn batch()->Batch {return Batch{observer:spectrum.observer(),fits:[]};}

fn units(lead:u32)->u32 {
    if lead>=240 {return 2;}
    return if lead<128 || lead>=192 {1} else {0};
}
fn named(name:String)->Bool {
    if !records.named(name) || string_byte_len(name)>384 {return false;}
    let zero:u32=0;
    let size=repeat_until(string_byte_len(name),zero,fn(n)=>n>128,fn(i)=>fn(n)=>n+units(labels.byte(name,i)));
    return size<=128;
}
pub fn presets()->List<String> {
    return ["white","black","blue","yellow","red","magenta","cyan","green","ochre"];
}
fn neutral(name:String,value:String,scattering:String)->j.Json {
    return j.object([doc.member("name",j.text(name)),doc.member("reflectance",j.number(value)),
        doc.member("scattering",j.number(scattering))]);
}
fn pigment(name:String,hex:String)->j.Json {
    return j.object([doc.member("name",j.text(name)),doc.member("color",j.text(hex))]);
}
fn definition(key:String)->Result<j.Json,String> {
    if key=="white" {return Ok(neutral("Titanium-style white","0.96","4"));}
    if key=="black" {return Ok(neutral("Carbon-style black","0.004","0.08"));}
    if key=="blue" {return Ok(pigment("Blue","#2d55a6"));}
    if key=="yellow" {return Ok(pigment("Lemon yellow","#f2d02e"));}
    if key=="red" {return Ok(pigment("Warm red","#ce4935"));}
    if key=="magenta" {return Ok(pigment("Magenta","#ae3c86"));}
    if key=="cyan" {return Ok(pigment("Cyan","#218d9e"));}
    if key=="green" {return Ok(pigment("Green","#34845a"));}
    if key=="ochre" {return Ok(pigment("Ochre","#bc8b3f"));}
    return Err("Paint: unknown preset");
}
fn document(input:j.Json)->Result<j.Json,String> {
    if j.as_text(input).fold(fn(s)=>true,fn(e)=>false) || j.as_number(input).fold(fn(s)=>true,fn(e)=>false)
        || j.elements(input).fold(fn(xs)=>true,fn(e)=>false) {
        return Ok(j.object([doc.member("color",input)]));
    }
    let fields=v.fields(input);
    if !doc.object(input) || !v.only(fields,["name","preset","color","reflectance","absorption","scattering","wavelengths","strength"]) {
        return Err("Paint: invalid swatch definition");
    }
    if !v.has(fields,"preset") {return Ok(input);}
    let base=definition(doc.text(input,"preset"))?;
    return Ok(doc.overlay(base,fields.filter(fn(field)=>field.key!="preset")));
}
fn parseColor(value:j.Json)->Result<List<f64>,String> {
    let literal=palette.literal(v.text(value));
    let packed=literal.fold(fn(word)=>word,fn(e)=>v.word(value,16777215));
    if packed<=16777215 {return Ok(color.unpack(packed));}
    let channels=v.items(value).map(fn(c)=>v.number(c));
    if length(channels)==3 && length(channels.filter(fn(c)=>!color.unit(c)))==0 {return Ok(channels);}
    return Err("Palette ramp anchors need normalized RGB or six-digit hex colors");
}
fn wavelengths(raw:j.Json)->Result<List<f64>,String> {
    if raw==j.null() || raw==j.boolean(false) || raw==j.text("") || v.number(raw)==0f64 {return Ok([]);}
    let list=v.items(raw).map(fn(item)=>v.number(item));
    let size=length(list);
    let starts=list.at_or(0,0f64);
    var valid:Bool=size>=2 && size<=512 && starts<=380f64;
    var previous:f64=starts;
    for value in list.drop(1) {
        valid=valid && is_finite(value) && value>previous;
        previous=value;
    }
    if !valid || !is_finite(starts) || previous<730f64 {return Err("Paint: wavelengths must increase and cover 380–730 nm");}
    return Ok(list);
}
fn resample(values:List<f64>,waves:List<f64>)->List<f64> {
    if length(waves)==0 {return values;}
    var output:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for w in spectrum.wavelengths() {
        while i+1<length(waves) && waves.at_or(i+1,w)<w limit 512 {i=i+1;}
        let x=waves.at_or(i,0f64);
        let y=waves.at_or(i+1,x);
        let a=values.at_or(i,0f64);
        let b=values.at_or(i+1,a);
        output=output.push(if x==y {a} else {a+(b-a)*(w-x)/(y-x)});
    }
    return output.freeze();
}
fn values(input:j.Json,waves:List<f64>,label:String)->Result<List<f64>,String> {
    let count=if length(waves)==0 {36} else {length(waves)};
    let scalar=v.number(input);
    let samples=if is_finite(scalar) {buffer_fill(count,scalar).freeze()} else {v.items(input).map(fn(item)=>v.number(item))};
    if length(samples)!=count || length(samples.filter(fn(x)=>!is_finite(x) || x<0f64 || (label=="reflectance" && x>1f64)))>0 {
        return Err(string_concat("Paint: invalid ",string_concat(label," spectrum")));
    }
    return Ok(resample(samples,waves));
}
fn fromReflectance(samples:List<f64>,scattering:List<f64>)->List<f64> {
    return samples.map_indexed(fn(i)=>fn(x)=>spectrum.absorption(x,scattering.at_or(i,0f64)));
}
fn estimate(state:Batch,requested:List<f64>,scattering:List<f64>)->Solution {
    let known=state.fits.filter(fn(entry)=>entry.rgb==requested);
    let cached=known.at_or(0,Fit{rgb:[],samples:[]});
    let samples=if length(known)>0 {cached.samples} else {spectrum.fit(state.observer,requested)};
    let head=if length(state.fits)>=256 {state.fits.drop(1)} else {state.fits};
    let next=if length(known)>0 {state} else {Batch{..state,fits:head.concat([Fit{rgb:requested,samples:samples}])}};
    return Solution{absorption:fromReflectance(samples,scattering),source:"estimated-rgb",requested:requested,batch:next};
}
fn coefficients(state:Batch,input:j.Json,waves:List<f64>,strength:f64,scattering:List<f64>)->Result<Solution,String> {
    if doc.has(input,"absorption") {
        let raw=values(doc.get(input,"absorption"),waves,"absorption")?;
        return Ok(Solution{absorption:raw.map(fn(x)=>x*strength),source:"spectral-coefficients",requested:[],batch:state});
    }
    if doc.has(input,"color") {
        if length(waves)>0 {return Err("Paint: RGB estimates use the native wavelength grid");}
        let requested=parseColor(doc.get(input,"color"))?;
        return Ok(estimate(state,requested,scattering));
    }
    let samples=values(doc.get(input,"reflectance"),waves,"reflectance")?;
    return Ok(Solution{absorption:fromReflectance(samples,scattering),source:"spectral-reflectance",requested:[],batch:state});
}
fn extinction(k:f64,s:f64)->Bool {
    return is_finite(k) && is_finite(s) && k>=0f64 && s>=0f64 && k+s>0f64;
}
fn valid(a:List<f64>,s:List<f64>)->Bool {
    var ok:Bool=length(a)==36 && length(s)==36;
    var i:u32=0;
    for k in a {
        let v0=s.at_or(i,0f64);
        ok=ok && extinction(k,v0);
        i=i+1;
    }
    return ok;
}
fn reflectance(a:List<f64>,s:List<f64>)->List<f64> {
    return a.map_indexed(fn(i)=>fn(k)=>spectrum.reflect(k,s.at_or(i,0f64)));
}
fn finish(o:spectrum.Observer,data:Snapshot,source:String,requested:List<f64>)->Result<Paint,String> {
    if !valid(data.absorption,data.scattering) {
        return Err(if source=="mixture" {"Paint: mixture coefficients must be finite and have positive extinction"}
            else {"Paint: each wavelength needs positive finite absorption or scattering"});
    }
    let reflect=reflectance(data.absorption,data.scattering);
    let display=spectrum.display(o,reflect);
    let diagnostic=Diagnostics{source:source,observer:"analytic-cie1931/white-balanced-6504K",gamutMapped:display.gamutMapped,
        requestedRGB:if length(requested)>0 {Some(requested)} else {None},
        maxRGBError:if length(requested)>0 {Some(spectrum.maxError(display.rgb,requested))} else {None}};
    return Ok(Paint{name:data.name,rgb:display.rgb,hex:display.hex,reflectance:reflect,absorption:data.absorption,
        scattering:data.scattering,diagnostics:diagnostic});
}
record Pigment {data:Snapshot,source:String,requested:List<f64>,batch:Batch,}
record Definition {input:j.Json,waves:List<f64>,strength:f64,name:String,scattering:List<f64>,}
fn validate(raw:j.Json)->Result<Definition,String> {
    let input=document(raw)?;
    let name=if doc.has(input,"name") {doc.text(input,"name")} else {"Paint"};
    let strength=if doc.has(input,"strength") {v.number(doc.get(input,"strength"))} else {1f64};
    if !named(name) || !is_finite(strength) || strength<=0f64 || strength>1e6f64 {return Err("Paint: invalid paint name or strength");}
    let waves=wavelengths(doc.get(input,"wavelengths"))?;
    let sources=["color","reflectance","absorption"];
    if length(sources.filter(fn(key)=>doc.has(input,key)))!=1 {
        return Err("Paint: a swatch needs exactly one color, reflectance or absorption source");
    }
    let s=doc.get(input,"scattering");
    let scattering=values(if s==j.null() {j.number("1")} else {s},waves,"scattering")?;
    let scaled=scattering.map(fn(x)=>x*strength);
    return Ok(Definition{input:input,waves:waves,strength:strength,name:name,scattering:scaled});
}
fn prepare(state:Batch,raw:j.Json)->Result<Pigment,String> {
    let def=validate(raw)?;
    let a=coefficients(state,def.input,def.waves,def.strength,def.scattering)?;
    let data=Snapshot{name:def.name,absorption:a.absorption,scattering:def.scattering};
    return Ok(Pigment{data:data,source:a.source,requested:a.requested,batch:a.batch});
}
pub fn resolve(state:Batch,raw:j.Json)->Result<Resolved,String> {
    let pigment=prepare(state,raw)?;
    let compiled=finish(state.observer,pigment.data,pigment.source,pigment.requested)?;
    return Ok(Resolved{paint:compiled,batch:pigment.batch});
}
fn solve(o:spectrum.Observer,raw:j.Json)->Result<Paint,String> {
    let solved=resolve(Batch{observer:o,fits:[]},raw)?;
    return Ok(solved.paint);
}
pub fn snapshot(p:Paint)->Snapshot {return Snapshot{name:p.name,absorption:p.absorption,scattering:p.scattering};}
fn restore(o:spectrum.Observer,data:Snapshot)->Result<Paint,String> {
    if !named(data.name) {return Err("Paint: invalid paint name or strength");}
    return finish(o,data,"spectral-coefficients",[]);
}
pub fn swatch(input:Source)->Result<Paint,String> {
    return match input {
        Source.Solved(p)=>Ok(p),
        Source.Document(value)=>solve(spectrum.observer(),value),
        Source.Coefficients(data)=>restore(spectrum.observer(),data),
    };
}
fn preparePreset(o:spectrum.Observer,name:String,options:j.Json)->Result<Paint,String> {
    if !doc.object(options) || !v.only(v.fields(options),["name","strength","scattering"]) {
        return Err("Paint: invalid preset options");
    }
    let base=definition(name)?;
    return solve(o,doc.overlay(base,v.fields(options)));
}
pub fn preset(name:String,options:j.Json)->Result<Paint,String> {
    return preparePreset(spectrum.observer(),name,options);
}

fn peakWeight(weights:List<f64>)->Result<f64,String> {
    if length(weights)==0 || length(weights)>64 || length(weights.filter(fn(x)=>!is_finite(x) || x<0f64))>0 {
        return Err("Paint: weights must be finite and nonnegative");
    }
    let peak=foldl(weights,0f64,fn(w)=>fn(top)=>math.max(w,top));
    if peak==0f64 {return Err("Paint: a mixture needs positive total weight");}
    return Ok(peak);
}
// Divide by the peak first so 1e300 and 1e-300 amounts stay usable.
fn normalized(weights:List<f64>)->Result<List<f64>,String> {
    let peak=peakWeight(weights)?;
    let scaled=weights.map(fn(w)=>w/peak);
    let total=foldl(scaled,0f64,fn(w)=>fn(sum)=>sum+w);
    return Ok(scaled.map(fn(w)=>w/total));
}
pub fn coordinates(weights:List<f64>)->Result<List<f64>,String> {
    let checked=peakWeight(weights)?;
    return Ok(grid.coordinates(weights));
}
pub fn component(paint:Paint,weight:f64)->Component {return Component{paint:paint,weight:weight};}
// Visit each solved paint once. Reading the full paint record inside
// the wavelength loop would repeatedly copy all three spectra. Each band
// still accumulates weights in the recipe's original order.
fn accumulate(totals:Buffer<f64>,samples:List<f64>,weight:f64)->Buffer<f64> {
    var out:Buffer<f64>=totals;
    var i:u32=0;
    for value in samples.take(36) {
        let next=out.at_or(i,0f64)+value*weight;
        out=out.set(i,next);
        i=i+1;
    }
    return out;
}
fn combine(paints:List<Paint>,weights:List<f64>,name:String)->Snapshot {
    var absorption:Buffer<f64>=buffer_fill(36,0f64);
    var scattering:Buffer<f64>=buffer_fill(36,0f64);
    var i:u32=0;
    for p in paints {
        let w=weights.at_or(i,0f64);
        absorption=accumulate(absorption,p.absorption,w);
        scattering=accumulate(scattering,p.scattering,w);
        i=i+1;
    }
    return Snapshot{name:name,absorption:absorption.freeze(),scattering:scattering.freeze()};
}
fn mixture(o:spectrum.Observer,paints:List<Paint>,weights:List<f64>,name:String)->Result<Paint,String> {
    if length(paints)==0 || length(paints)>64 || length(weights)!=length(paints) {return Err("Paint: mix needs 1–64 paints");}
    let mass=normalized(weights)?;
    if !named(name) {return Err("Paint: invalid mixture name");}
    return finish(o,combine(paints,mass,name),"mixture",[]);
}
fn mixEntries(o:spectrum.Observer,entries:List<Component>,name:String)->Result<Paint,String> {
    return mixture(o,entries.map(fn(e)=>e.paint),entries.map(fn(e)=>e.weight),name);
}
pub fn mix(entries:List<Component>,name:Option<String>)->Result<Paint,String> {
    return mixEntries(spectrum.observer(),entries,name.fold(fn(key)=>key,fn(e)=>"Mixture"));
}
fn adjust(paint:Paint,t:f64,other:Option<Paint>,key:String)->Result<Paint,String> {
    if !color.unit(t) {return Err("Paint: tint/shade amount must be 0–1");}
    let o=spectrum.observer();
    let chosen:Result<Paint,String>=match other {Some(p)=>Ok(p),None=>preparePreset(o,key,j.object([])),};
    let neutralPaint=chosen?;
    return mixture(o,[paint,neutralPaint],[1f64-t,t],"Mixture");
}
pub fn tint(paint:Paint,t:f64,white:Option<Paint>)->Result<Paint,String> {return adjust(paint,t,white,"white");}
pub fn shade(paint:Paint,t:f64,black:Option<Paint>)->Result<Paint,String> {return adjust(paint,t,black,"black");}

record Swatches {paints:List<Paint>,batch:Batch,}
fn append(current:Result<Swatches,String>,raw:j.Json)->Result<Swatches,String> {
    let group=current?;
    let next=resolve(group.batch,raw)?;
    return Ok(Swatches{paints:group.paints.concat([next.paint]),batch:next.batch});
}
pub fn resolveAll(state:Batch,items:List<j.Json>)->Result<Swatches,String> {
    var group:Result<Swatches,String>=Ok(Swatches{paints:[],batch:state});
    for raw in items {group=append(group,raw);}
    return group;
}
