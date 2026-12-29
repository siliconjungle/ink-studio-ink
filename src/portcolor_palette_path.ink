module Studio.PalettePath;
import "portcolor_palette.ink" as k;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as names;
import "portcolor_core.ink" as core;
import "js_math.ink" as m;

// Anchors are sRGB. Absolute channel curves use OKLCh and keep unwrapped
// hue in degrees. The discrete preview never feeds back into the sampler.
record Stop {at:Option<f64>,color:List<f64>,}
pub fn stop(at:f64,color:List<f64>)->Stop {return Stop{at:Some(at),color:color};}
record Curve {at:List<f64>,values:List<f64>,interpolation:String,}
enum Channel {Constant(f64),Curve(Curve),}
pub fn constant(x:f64)->Channel {return Channel.Constant(x);}
pub fn curve(at:List<f64>,values:List<f64>,mode:String)->Channel {
    return Channel.Curve(Curve{at:at,values:values,interpolation:mode});
}
record Channels {lightness:Option<Channel>,chroma:Option<Channel>,hue:Option<Channel>,}
pub fn channels()->Channels {return Channels{lightness:None,chroma:None,hue:None};}
record Options {steps:u32,pivot:f64,strength:f64,hueStrength:f64,}
pub fn defaults()->Options {return Options{steps:7,pivot:0.5f64,strength:1f64,hueStrength:1f64};}
record Transfer {anchor:List<f64>,options:Options,}
// A chain of transfers is a nested reference path written from the
// innermost source outwards. This keeps snapshots finite and editable.
record Definition {
    colors:Option<List<Stop>>,curves:Channels,steps:u32,interpolation:String,hue:String,transfers:List<Transfer>,
}
pub fn absolute(curves:Channels)->Definition {
    return Definition{colors:None,curves:curves,steps:7,interpolation:"linear",hue:"short",transfers:[]};
}
pub fn anchors(stops:List<Stop>)->Definition {return Definition{..absolute(channels()),colors:Some(stops)};}
pub fn colors(rgb:List<List<f64>>)->Definition {return anchors(rgb.map(fn(color)=>Stop{at:None,color:color}));}
pub fn words(palette:List<u32>)->Definition {return colors(c.palette(palette));}
pub fn reference(source:Definition,anchor:List<f64>,options:Options)->Definition {
    return Definition{..source,transfers:source.transfers.concat([Transfer{anchor:anchor,options:options}])};
}
pub fn validMode(mode:String)->Bool {return names.has(["linear","smooth","step"],mode);}
pub fn validHue(hue:String)->Bool {return names.has(["short","long","increasing","decreasing"],hue);}
fn validSteps(n:u32)->Bool {return n>=2 && n<=4096;}
fn validValue(x:f64,hue:Bool)->Bool {return if hue {m.abs(x)<=36000f64} else {core.unit(x)};}
fn spans(at:List<f64>,n:u32)->Bool {
    return n>=2 && c.increasing(at,n) && at.at_or(0,1f64)==0f64 && at.at_or(n-1,0f64)==1f64;
}
fn validCurve(s:Curve,hue:Bool)->Bool {
    return length(s.values)<=256 && spans(s.at,length(s.values)) && (validMode(s.interpolation) || s.interpolation=="bezier") &&
        foldl(s.values,true,fn(x)=>fn(ok)=>ok && validValue(x,hue));
}
fn validChannel(channel:Option<Channel>,hue:Bool)->Bool {
    return channel.fold(fn(value)=>match value {
        Channel.Constant(x)=>validValue(x,hue),
        Channel.Curve(s)=>validCurve(s,hue),
    },fn(e)=>true);
}
fn validTransfer(t:Transfer)->Bool {
    let opts=t.options;
    return c.valid(t.anchor) && validSteps(opts.steps) && core.unit(opts.pivot) &&
        core.unit(opts.strength) && core.unit(opts.hueStrength);
}
pub fn point(rgb:List<f64>)->List<f64> {
    let lab=c.lab(rgb);
    return k.lch(lab.at_or(0,0f64),lab.at_or(1,0f64),lab.at_or(2,0f64));
}
pub fn encode(lch:List<f64>)->List<f64> {
    return c.gamut(k.lab(lch.at_or(0,0f64),lch.at_or(1,0f64),lch.at_or(2,0f64)));
}
fn borrow(points:List<List<f64>>,i:u32)->f64 {
    var distance:u32=length(points);
    var hue:f64=0f64;
    var j:u32=0;
    for value in points {
        let gap=if j<i {i-j} else {j-i};
        if value.at_or(1,0f64)>=1e-6f64 && gap<distance {distance=gap;hue=value.at_or(2,0f64);}
        j=j+1;
    }
    return hue;
}
fn unwrap(points:List<List<f64>>,mode:String)->List<List<f64>> {
    var out:Buffer<List<f64>>=Buffer.empty();
    var prior:f64=0f64;
    var i:u32=0;
    for value in points {
        let chroma=value.at_or(1,0f64);
        let hue=if chroma<1e-6f64 {borrow(points,i)} else {value.at_or(2,0f64)};
        prior=if i==0 {hue} else {k.next_hue(prior,hue,mode,1f64)};
        out=out.push([value.at_or(0,0f64),chroma,prior]);
        i=i+1;
    }
    return out.freeze();
}
record Shift {target:List<f64>,origin:List<f64>,base:List<f64>,options:Options,}
record Profile {
    at:List<f64>,colors:List<List<f64>>,points:List<List<f64>>,curves:Channels,interpolation:String,
    shifts:List<Shift>,steps:u32,
}
fn initial(def:Definition)->Result<Profile,String> {
    if !validSteps(def.steps) || !validMode(def.interpolation) || !validHue(def.hue) {
        return Err("Invalid path settings");
    }
    let curves=def.curves;
    if !validChannel(curves.lightness,false) || !validChannel(curves.chroma,false) || !validChannel(curves.hue,true) {
        return Err("Invalid absolute channel or curve");
    }
    let stops=def.colors.fold(fn(rows)=>rows,fn(e)=>[]);
    let n=length(stops);
    if def.colors==None {
        if curves.lightness==None || curves.chroma==None || curves.hue==None {
            return Err("A path without colors needs all three channels");
        }
    } else {
        if n<2 || n>64 {return Err("Use 2 to 64 path anchors");}
    }
    let at=stops.map_indexed(fn(i)=>fn(row)=>row.at.fold(fn(t)=>t,fn(e)=>f64_from_u32(i)/f64_from_u32(n-1)));
    let rgb=stops.map(fn(s)=>s.color);
    if n>0 && (!spans(at,n) || !c.checked(rgb)) {return Err("Anchors need normalized RGB and increasing positions from zero to one");}
    let points=unwrap(rgb.map(fn(color)=>point(color)),def.hue);
    return Ok(Profile{at:at,colors:rgb,points:points,curves:curves,interpolation:def.interpolation,shifts:[],steps:def.steps});
}
fn curveValue(s:Curve,t:f64)->f64 {
    let high=core.segment(s.at,t,length(s.at));
    let end=s.at.at_or(high,1f64);
    let b=s.values.at_or(high,0f64);
    if high==0 || t>=end {return b;}
    let start=s.at.at_or(high-1,0f64);
    let a=s.values.at_or(high-1,0f64);
    let x=(t-start)/(end-start);
    if s.interpolation=="bezier" {
        return core.bezier(x,1f64/3f64,2f64/3f64,a,core.mix(a,b,1f64/3f64),core.mix(a,b,2f64/3f64),b);
    }
    return core.mix(a,b,core.weight(s.interpolation,x));
}
fn channel(choice:Option<Channel>,t:f64,fallback:f64)->f64 {
    return choice.fold(fn(value)=>match value {
        Channel.Constant(x)=>x,
        Channel.Curve(s)=>curveValue(s,t),
    },fn(e)=>fallback);
}
pub fn weight(start:f64,end:f64,t:f64,mode:String)->f64 {
    if start==end {return 0f64;}
    if t==end {return 1f64;}
    return core.weight(mode,(t-start)/(end-start));
}
fn atPoint(p:Profile,t:f64)->List<f64> {
    if length(p.at)==0 {return [0.5f64,0.1f64,0f64];}
    let high=core.segment(p.at,t,length(p.at));
    let low=if high==0 {0} else {high-1};
    let a=p.points.at_or(low,[]);
    let b=p.points.at_or(high,[]);
    let w=weight(p.at.at_or(low,0f64),p.at.at_or(high,0f64),t,p.interpolation);
    return a.map_indexed(fn(i)=>fn(x)=>core.blend(x,b.at_or(i,0f64),w));
}
fn shift(s:Shift,value:List<f64>)->List<f64> {
    let a=s.origin;
    let b=s.base;
    return k.transfer(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64),b.at_or(0,0f64),b.at_or(1,0f64),b.at_or(2,0f64),
        value.at_or(0,0f64),value.at_or(1,0f64),value.at_or(2,0f64),s.options.strength,s.options.hueStrength);
}
fn requested(p:Profile,time:f64)->List<f64> {
    let t=core.sat(time);
    let base=atPoint(p,t);
    let value=[channel(p.curves.lightness,t,base.at_or(0,0f64)),channel(p.curves.chroma,t,base.at_or(1,0f64)),
        channel(p.curves.hue,t,base.at_or(2,0f64))];
    return foldl(p.shifts,value,fn(s)=>fn(prior)=>shift(s,prior));
}
fn append(p:Profile,t:Transfer)->Profile {
    let delta=Shift{target:t.anchor,origin:point(t.anchor),base:requested(p,t.options.pivot),options:t.options};
    return Profile{..p,shifts:p.shifts.concat([delta]),steps:t.options.steps};
}
// Recipes can compile continuous paths without allocating a second preview.
pub fn prepare(def:Definition)->Result<Profile,String> {
    let root=initial(def)?;
    if !foldl(def.transfers,true,fn(t)=>fn(ok)=>ok && validTransfer(t)) {return Err("Invalid reference transfer settings");}
    return Ok(foldl(def.transfers,root,fn(t)=>fn(p)=>append(p,t)));
}
fn exact(p:Profile,t:f64)->Option<List<f64>> {
    let count=length(p.shifts);
    if count!=0 {
        let last=p.shifts.at_or(count-1,Shift{target:[],origin:[],base:[],options:defaults()});
        if t==last.options.pivot {return Some(last.target);}
    } else {
        if length(p.at)>0 && p.curves==channels() {
            let x=core.sat(t);
            let i=core.segment(p.at,x,length(p.at));
            if p.at.at_or(i, -1f64)==x {return Some(p.colors.at_or(i,[]));}
        }
    }
    return None;
}
fn sampled(p:Profile,t:f64)->List<f64> {
    return exact(p,t).fold(fn(rgb)=>rgb,fn(e)=>encode(requested(p,t)));
}
// Step curves and constant channels often hold one point for many
// samples. Reuse its mapped RGB without collapsing exact authored stops.
fn preview(p:Profile)->List<List<f64>> {
    var prior:List<f64>=[];
    var mapped:List<f64>=[];
    var out:Buffer<List<f64>>=Buffer.empty();
    for i in c.series(p.steps) {
        let t=f64_from_u32(i)/f64_from_u32(p.steps-1);
        let pin=exact(p,t);
        if pin!=None {out=out.push(pin.fold(fn(rgb)=>rgb,fn(e)=>[]));}
        else {
            let next=requested(p,t);
            if next!=prior {mapped=encode(next);prior=next;}
            out=out.push(mapped);
        }
    }
    return out.freeze();
}
record Inspection {requested:List<f64>,mapped:List<f64>,rgb:List<f64>,hex:u32,gamutMapped:Bool,}
pub fn describe(p:Profile,t:f64)->Result<Inspection,String> {
    if !is_finite(t) {return Err("Path coordinate must be finite");}
    let desired=requested(p,t);
    let rgb=exact(p,t).fold(fn(value)=>value,fn(e)=>encode(desired));
    let actual=point(rgb);
    return Ok(Inspection{requested:desired,mapped:actual,rgb:rgb,hex:c.packed(rgb),
        gamutMapped:m.abs(actual.at_or(1,0f64)-desired.at_or(1,0f64))>1e-6f64});
}
record Path {rgb:List<List<f64>>,hex:List<u32>,profile:Profile,definition:Definition,}
pub fn path(def:Definition)->Result<Path,String> {
    let p=prepare(def)?;
    let rgb=preview(p);
    return Ok(Path{rgb:rgb,hex:rgb.map(fn(value)=>c.packed(value)),profile:p,definition:def});
}
pub fn transfer(source:Definition,anchor:List<f64>,options:Options)->Result<Path,String> {
    return path(reference(source,anchor,options));
}
pub fn sample(value:Path,t:f64)->Result<List<f64>,String> {
    if !is_finite(t) {return Err("Path coordinate must be finite");}
    return Ok(sampled(value.profile,t));
}
pub fn lch(value:Path,t:f64)->Result<List<f64>,String> {
    if !is_finite(t) {return Err("Path coordinate must be finite");}
    return Ok(requested(value.profile,t));
}
pub fn inspect(value:Path,t:f64)->Result<Inspection,String> {return describe(value.profile,t);}
pub fn snapshot(value:Path)->Definition {return value.definition;}
