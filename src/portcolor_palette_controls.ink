module Studio.PaletteControls;
import "portcolor_palette_colors.ink" as c;
import "portcolor_palette_roles.ink" as roles;
import "portcolor_core.ink" as core;
import "js_math.ink" as math;

// Store only the controls the author supplied. A key may animate a base
// control but cannot introduce one that was left at its implicit default.
record Control {name:String,values:List<f64>,colors:List<List<f64>>,names:List<String>,}
pub fn numbers(name:String,values:List<f64>)->Control {
    return Control{name:name,values:values,colors:[],names:[]};
}
pub fn scalar(name:String,x:f64)->Control {return numbers(name,[x]);}
pub fn pair(name:String,x:f64,y:f64)->Control {return numbers(name,[x,y]);}
pub fn swatches(name:String,colors:List<List<f64>>)->Control {
    return Control{name:name,values:[],colors:colors,names:[]};
}
pub fn color(name:String,rgb:List<f64>)->Control {return swatches(name,[rgb]);}
pub fn palette(words:List<u32>)->Control {return swatches("palette",c.palette(words));}
// Named resolver inputs retain their labels for string-based protection.
pub fn resolve(name:String,values:List<String>,resolver:fn(String)->List<f64>)->Control {
    return Control{name:name,values:[],names:values,colors:values.map(fn(value)=>resolver(value))};
}
pub fn hex(name:String,values:List<String>)->Control {
    return resolve(name,values,fn(value)=>c.parse(value).fold(fn(rgb)=>rgb,fn(e)=>[]));
}
record Slice {origin:List<f64>,along:List<f64>,across:List<f64>,}
record Edge {width:f64,color:List<f64>,}
record Key {time:f64,controls:List<Control>,}
pub fn key(time:f64,controls:List<Control>)->Key {return Key{time:time,controls:controls};}
enum Protection {Index(u32),Name(String),}
pub fn index(i:u32)->Protection {return Protection.Index(i);}
pub fn named(name:String)->Protection {return Protection.Name(name);}
record Animation {keys:List<Key>,playback:String,interpolation:String,protect:List<Protection>,}
pub fn animation(keys:List<Key>)->Animation {
    return Animation{keys:keys,playback:"clamp",interpolation:"smooth",protect:[]};
}
record Definition {
    kind:String,controls:List<Control>,radial:Option<String>,space:Option<String>,view:Option<String>,
    slice:Option<Slice>,edge:Option<Edge>,route:Option<String>,steps:Option<List<u32>>,
    metric:Option<String>,animation:Option<Animation>,
}
pub fn definition(kind:String,controls:List<Control>)->Definition {
    return Definition{kind:kind,controls:controls,radial:None,space:None,view:None,slice:None,edge:None,route:None,
        steps:None,metric:None,animation:None};
}
pub fn get(values:List<Control>,name:String)->Control {
    return values.filter(fn(v)=>v.name==name).at_or(0,numbers("",[]));
}
pub fn has(values:List<Control>,name:String)->Bool {return get(values,name).name!="";}
pub fn number(values:List<Control>,name:String,fallback:f64)->f64 {
    return get(values,name).values.at_or(0,fallback);
}
pub fn endpoints(values:List<Control>,name:String,lo:f64,hi:f64)->List<f64> {
    let entry=get(values,name);
    return if entry.name=="" {[lo,hi]} else {entry.values};
}
pub fn stop(values:List<Control>,name:String,fallback:List<f64>)->List<f64> {
    return get(values,name).colors.at_or(0,fallback);
}
fn allowed(kind:String)->List<String> {
    if kind=="hueBrightness" {return ["palette","hue","brightness","saturation"];}
    if kind=="polar" {return ["palette","rotation","range","brightness","saturation"];}
    if kind=="coverage" {return ["palette","ramp","displayRange"];}
    if kind=="complementary" {return ["palette","color","shadow","opposite","shade","neutralLightness"];}
    if kind=="desaturation" {return ["palette","color","shadow","shade","neutralLightness"];}
    if kind=="spectrum" {return ["palette","hue","saturation","brightness"];}
    if kind=="primary" {return ["palette","shadow","accent","highlight","accentAt"];}
    if kind=="grayscale" {return ["palette","range"];}
    return [];
}
fn options(d:Definition)->Bool {
    let chroma=d.kind=="complementary" || d.kind=="desaturation";
    if d.radial!=None && d.kind!="polar" {return false;}
    if (d.space!=None || d.slice!=None || d.view!=None || d.edge!=None) && d.kind!="coverage" {return false;}
    if d.route!=None && d.kind!="complementary" {return false;}
    if d.metric!=None && d.kind!="grayscale" {return false;}
    return d.steps==None || chroma || d.kind=="spectrum" || d.kind=="primary";
}
fn isList(name:String)->Bool {return name=="palette" || name=="ramp";}
fn isStop(name:String)->Bool {
    return name=="color" || name=="shadow" || name=="opposite" || name=="accent" || name=="highlight";
}
fn shape(kind:String,v:Control)->Bool {
    let name=v.name;
    if isList(name) || isStop(name) {
        let count=length(v.colors);
        return length(v.values)==0 && (length(v.names)==0 || length(v.names)==count) &&
            (if isList(name) {count>=1 && count<=48} else {count==1}) && c.checked(v.colors);
    }
    let pair=name=="range" || name=="hue" || name=="shade" || name=="displayRange" ||
        (name=="brightness" && kind=="hueBrightness");
    return length(v.colors)==0 && length(v.names)==0 && length(v.values)==if pair {2} else {1} &&
        foldl(v.values,true,fn(x)=>fn(ok)=>ok && is_finite(x));
}
fn defined(d:Definition,values:List<Control>,changed:List<String>)->Bool {
    let names=allowed(d.kind);
    // Nearest coverage never reads the diagnostic ramp. If a key animates
    // it, validate every effective row, including any fallback to the base.
    let unused=d.kind=="coverage" && d.view.fold(fn(v)=>v=="nearest",fn(n)=>true) && !roles.has(changed,"ramp");
    return length(names)>0 && roles.unique(values.map(fn(v)=>v.name)) &&
        foldl(values,true,fn(v)=>fn(ok)=>ok && roles.has(names,v.name) &&
            ((unused && v.name=="ramp") || shape(d.kind,v)));
}
fn known(lock:Protection,base:List<Control>,colors:Control)->Bool {
    return match lock {
        Protection.Index(i)=>i<length(colors.colors),
        Protection.Name(name)=>roles.has(colors.names,name) || (isStop(name) && has(base,name)),
    };
}
fn locked(locks:List<Protection>,v:Control,i:u32)->Bool {
    if v.name!="palette" {return isStop(v.name) && length(locks.filter(fn(lock)=>lock==named(v.name)))>0;}
    let byIndex=length(locks.filter(fn(lock)=>lock==index(i)))>0;
    return byIndex || (i<length(v.names) && length(locks.filter(fn(lock)=>lock==named(v.names.at_or(i,""))))>0);
}
fn patched(base:Control,values:List<Control>,locks:List<Protection>)->Control {
    let change=get(values,base.name);
    if change.name=="" {return base;}
    if isStop(base.name) && locked(locks,base,0) {return base;}
    if base.name!="palette" || length(locks)==0 {return change;}
    let colors=change.colors.map_indexed(fn(i)=>fn(row)=>if locked(locks,base,i) {base.colors.at_or(i,[])} else {row});
    return Control{..change,colors:colors};
}
fn patch(d:Definition,k:Key,locks:List<Protection>,changed:List<String>)->Result<Key,String> {
    if !roles.unique(k.controls.map(fn(v)=>v.name)) ||
        !foldl(k.controls,true,fn(v)=>fn(ok)=>ok && has(d.controls,v.name)) {
        return Err("Palette field keys must animate controls supplied in the base definition");
    }
    let lists=k.controls.filter(fn(v)=>isList(v.name));
    if !foldl(lists,true,fn(v)=>fn(ok)=>ok && length(v.colors)==length(get(d.controls,v.name).colors)) {
        return Err("Animated palette lists must keep their slot count");
    }
    if !foldl(lists,true,fn(v)=>fn(ok)=>ok && shape(d.kind,v)) {return Err("Invalid animated palette list");}
    let values=d.controls.map(fn(v)=>patched(v,k.controls,locks));
    if !defined(d,values,changed) {return Err("Invalid animated palette control");}
    return Ok(key(k.time,values));
}
fn append(prior:Result<List<Key>,String>,d:Definition,k:Key,locks:List<Protection>,changed:List<String>)->Result<List<Key>,String> {
    let keys=prior?;
    let time=k.time;
    if !is_finite(time) || time>1e9f64 || (if length(keys)==0 {time!=0f64} else {
        time<=keys.at_or(length(keys)-1,key(0f64,[])).time
    }) {return Err("Palette field animation keys must increase from time zero");}
    let row=patch(d,k,locks,changed)?;
    return Ok(keys.concat([row]));
}
fn matches(a:Control,b:Control)->Bool {
    if a.name=="hue" || a.name=="rotation" {
        let start=a.values.at_or(0,0f64);
        let end=b.values.at_or(0,0f64);
        let turns=core.turns(start,end);
        if a.name=="rotation" {return math.abs((end-start)-turns)<1e-9f64;}
        let errors=a.values.map_indexed(fn(i)=>fn(v)=>math.abs(v+turns-b.values.at_or(i,0f64)));
        return foldl(errors,true,fn(x)=>fn(ok)=>ok && x<1e-9f64);
    }
    return a.values==b.values && a.colors==b.colors;
}
fn closes(a:Key,b:Key,changed:List<String>)->Bool {
    return foldl(changed,true,fn(name)=>fn(ok)=>ok && matches(get(a.controls,name),get(b.controls,name)));
}
record Timeline {
    base:Definition,keys:List<Key>,times:List<f64>,duration:f64,playback:String,interpolation:String,
    reference:List<List<f64>>,
}
fn animate(d:Definition,a:Animation)->Result<Timeline,String> {
    let mode=a.playback;
    let easing=a.interpolation;
    if length(a.keys)<2 || length(a.keys)>128 || (mode!="clamp" && mode!="loop" && mode!="pingpong") ||
        (easing!="step" && easing!="linear" && easing!="smooth") {return Err("Invalid palette field animation settings");}
    let palette=get(d.controls,"palette");
    if !foldl(a.protect,true,fn(lock)=>fn(ok)=>ok && known(lock,d.controls,palette)) {
        return Err("Unknown protected palette slot or stop");
    }
    let changed=d.controls.map(fn(v)=>v.name).filter(fn(name)=>
        foldl(a.keys,false,fn(k)=>fn(found)=>found || has(k.controls,name)));
    let start:Result<List<Key>,String>=Ok([]);
    let keys=foldl(a.keys,start,fn(k)=>fn(out)=>append(out,d,k,a.protect,changed))?;
    let first=keys.at_or(0,key(0f64,[]));
    let last=keys.at_or(length(keys)-1,first);
    if mode=="loop" && !closes(first,last,changed) {return Err("Palette field loop endpoints must match or differ by whole hue turns");}
    return Ok(Timeline{base:d,keys:keys,times:keys.map(fn(k)=>k.time),duration:last.time,playback:mode,interpolation:easing,
        reference:if roles.has(changed,"palette") {palette.colors} else {[]}});
}
pub fn prepare(d:Definition)->Result<Timeline,String> {
    if !options(d) || !defined(d,d.controls,[]) {return Err("Invalid palette field swatch or control");}
    let base=Definition{..d,animation:None};
    let still=Timeline{base:base,keys:[],times:[],duration:0f64,playback:"clamp",interpolation:"linear",reference:[]};
    return d.animation.fold(fn(a)=>animate(base,a),fn(n)=>Ok(still));
}
fn mix(a:List<f64>,b:List<f64>,t:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>if x==b.at_or(i,0f64) {x} else {core.mix(x,b.at_or(i,0f64),t)});
}
fn between(a:Control,b:Control,t:f64)->Control {
    let colors=a.colors.map_indexed(fn(i)=>fn(rgb)=>mix(rgb,b.colors.at_or(i,[]),t));
    return Control{..a,values:mix(a.values,b.values,t),colors:colors};
}
pub fn at(track:Timeline,seconds:f64)->Result<Definition,String> {
    if !is_finite(seconds) {return Err("Palette field time must be finite");}
    if length(track.keys)==0 {return Ok(track.base);}
    let t=core.playback(seconds,track.duration,track.playback);
    let hi=core.segment(track.times,t,length(track.keys));
    let b=track.keys.at_or(hi,key(0f64,[]));
    if hi==0 || t==b.time {return Ok(Definition{..track.base,controls:b.controls});}
    let a=track.keys.at_or(hi-1,b);
    let weight=core.weight(track.interpolation,(t-a.time)/(b.time-a.time));
    if weight==0f64 {return Ok(Definition{..track.base,controls:a.controls});}
    let values=a.controls.map_indexed(fn(i)=>fn(v)=>between(v,b.controls.at_or(i,v),weight));
    return Ok(Definition{..track.base,controls:values});
}
pub fn size(w:u32,h:u32)->Bool {return w>0 && h>0 && w<=quot_or(1048576,h,0);}
pub fn flatten(colors:List<List<f64>>)->List<f64> {
    return foldl(colors,[],fn(rgb)=>fn(out)=>out.concat(rgb));
}
pub fn nearest(colors:List<f64>,rgb:List<f64>)->u32 {
    return core.nearest(rgb.at_or(0,0f64),rgb.at_or(1,0f64),rgb.at_or(2,0f64),colors,quot_or(length(colors),3,0));
}
pub fn mixLab(a:List<f64>,b:List<f64>,t:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(v)=>core.blend(v,b.at_or(i,0f64),t));
}
