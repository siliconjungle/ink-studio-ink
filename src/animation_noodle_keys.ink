module Studio.AnimationNoodleKeys;
import "animation_noodle.ink" as n;
import "animation_timing.ink" as timing;
import "geometry_math.ink" as m;
import "js_number.ink" as js;
import "rig.ink" as r;

// Authored controls remain distinct from the transported ribbon. Only
// point edits invalidate the arc table. Volume is a construction option.
record Values {points:List<r.Point>,widths:List<f64>,twists:List<f64>,stretch:f64,thickness:f64,turn:f64,}
record Clip {rest:List<r.Point>,pose:Values,curve:n.Noodle,}
record Patch {points:Option<List<r.Point>>,widths:Option<List<f64>>,twists:Option<List<f64>>,
    stretch:Option<f64>,thickness:Option<f64>,turn:Option<f64>,}
pub fn empty()->Patch {return Patch{points:None,widths:None,twists:None,stretch:None,thickness:None,turn:None};}
pub fn resolve(v:Values,patch:Patch)->Values {
    return Values{points:patch.points.fold(fn(x)=>x,fn(u)=>v.points),widths:patch.widths.fold(fn(x)=>x,fn(u)=>v.widths),
        twists:patch.twists.fold(fn(x)=>x,fn(u)=>v.twists),stretch:patch.stretch.fold(fn(x)=>x,fn(u)=>v.stretch),
        thickness:patch.thickness.fold(fn(x)=>x,fn(u)=>v.thickness),turn:patch.turn.fold(fn(x)=>x,fn(u)=>v.turn)};
}
fn shape(v:Values,volume:Bool)->n.Shape {
    return n.Shape{widths:v.widths,twists:v.twists,stretch:v.stretch,thickness:v.thickness,turn:v.turn,volume:volume};
}
pub fn create(from:r.Point,to:r.Point,right:Option<r.Point>,handles:u32,samples:u32,volume:Bool,patch:Patch)->Result<Clip,String> {
    let count=if handles!=0 {handles} else {patch.points.fold(fn(v)=>length(v),fn(u)=>4)};
    if count<2 {return Err("Expected at least two handles");}
    let blank:Buffer<r.Point>=Buffer.empty();
    let points=repeat_until(count,blank,fn(v)=>false,fn(i)=>fn(v)=>v.push(m.lerp(from,to,f64_from_u32(i)/f64_from_u32(count-1))));
    let rest=points.freeze();
    let current=patch.points.fold(fn(v)=>v,fn(u)=>rest);
    let defaults=Values{points:current,widths:current.map(fn(v)=>1f64),twists:current.map(fn(v)=>0f64),
        stretch:1f64,thickness:1f64,turn:0f64};
    let pose=resolve(defaults,patch);
    let curve=n.noodle(from,to,right,pose.points,samples,shape(pose,volume))?;
    return Ok(Clip{rest:rest,pose:pose,curve:curve});
}
pub fn setPose(c:Clip,v:Values)->Result<Clip,String> {
    if length(v.points)<2 || length(v.widths)<2 || length(v.twists)<2 {return Err("Missing noodle controls");}
    let old=c.curve;
    let path=if c.pose.points==v.points {old.path} else {n.build(old.rest,v.points,length(old.path.knots)-1)};
    return Ok(Clip{..c,pose:v,curve:n.Noodle{..old,path:path,shape:shape(v,old.shape.volume)}});
}
pub fn set(c:Clip,patch:Patch)->Result<Clip,String> {return setPose(c,resolve(c.pose,patch));}

record Key {time:f64,value:Values,ease:String,}
record Playback {duration:f64,looping:Bool,lag:f64,spring:f64,}
record Window {a:Values,b:Values,u:f64,}
fn window(rest:Values,keys:List<Key>,time:f64,play:Playback)->Window {
    let first=Key{time:0f64,value:rest,ease:"smooth"};
    let end=if length(keys)==0 {1f64} else {keys.at_or(length(keys)-1,first).time};
    let d=choose(play.duration!=0f64,play.duration,end);
    let t=if play.looping && d>0f64 {js.remainder(js.remainder(time,d)+d,d)} else {m.clamp(time,0f64,d)};
    var a:Key=first;
    var b:Key=first;
    var found:Bool=false;
    for k in keys {
        if !found {
            if k.time>t {b=k;found=true;} else {a=k;}
        }
    }
    if !found || a.ease=="step" {return Window{a:a.value,b:a.value,u:0f64};}
    let ease=if a.ease=="" {"smooth"} else {a.ease};
    return Window{a:a.value,b:b.value,u:timing.ease((t-a.time)/(b.time-a.time),ease,[])};
}
fn handle(w:Window,i:u32)->n.Handle {
    return n.Handle{p:m.lerp(w.a.points.at_or(i,r.zero()),w.b.points.at_or(i,r.zero()),w.u),
        twist:r.mix(w.a.twists.at_or(i,0f64),w.b.twists.at_or(i,0f64),w.u),
        width:r.mix(w.a.widths.at_or(i,1f64),w.b.widths.at_or(i,1f64),w.u)};
}
fn delayed(rest:Values,keys:List<Key>,time:f64,play:Playback,now:Window,i:u32)->n.Handle {
    if i==0 || play.lag<=0f64 {return handle(now,i);}
    let delay=play.lag*f64_from_u32(i)/f64_from_u32(length(rest.points)-1);
    let a=handle(window(rest,keys,time-delay,play),i);
    let b=handle(window(rest,keys,time-delay*1.65f64,play),i);
    return n.lag(a,b,play.spring);
}
fn aligned(v:Values,count:u32)->Bool {
    return length(v.points)==count && length(v.widths)==count && length(v.twists)==count;
}
// Sample from absolute times, including the spring's second delayed
// read. Scrubbing and reverse playback require no previous-frame state.
pub fn noodleAt(c:Clip,keys:List<Key>,time:f64,play:Playback)->Result<Values,String> {
    let rest=Values{..c.pose,points:c.rest};
    let count=length(c.rest);
    var valid:Bool=aligned(rest,count);
    for k in keys {valid=valid && aligned(k.value,count);}
    if !valid {return Err("Expected one point, width and twist per handle");}
    let now=window(rest,keys,time,play);
    let values=c.rest.map_indexed(fn(i)=>fn(p)=>delayed(rest,keys,time,play,now,i));
    return Ok(Values{points:values.map(fn(v)=>v.p),widths:values.map(fn(v)=>v.width),twists:values.map(fn(v)=>v.twist),
        stretch:r.mix(now.a.stretch,now.b.stretch,now.u),thickness:r.mix(now.a.thickness,now.b.thickness,now.u),
        turn:r.mix(now.a.turn,now.b.turn,now.u)});
}
