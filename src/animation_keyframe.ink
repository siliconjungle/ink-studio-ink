module StudioAnimationKeyframe;
import "portgraph_timeline.ink" as g;
import "animation_events.ink" as events;
import "js_math.ink" as m;

// Values follow schema order. Numeric channels have one component.
// Preserve sorted authored keys separately from continuous radians.
record Channel {name:String,mode:String,}
record Key {time:f64,values:List<List<f64>>,ease:String,handles:Option<List<f64>>,}
record Column {channel:Channel,values:List<List<f64>>,}
record Track {keys:List<Key>,times:List<f64>,duration:f64,columns:List<Column>,}
pub fn key(time:f64,values:List<List<f64>>)->Key {return Key{time:time,values:values,ease:"smooth",handles:None};}
fn finite(v:List<f64>)->Bool {return foldl(v,true,fn(x)=>fn(ok)=>ok&&is_finite(x));}
pub fn orientation(v:List<f64>)->Bool {return length(v)==9&&finite(v)&&g.graph_orientation(v);}
fn valid(v:List<f64>,mode:String,size:u32)->Bool {
    if length(v)==0||!finite(v) {return false;}
    if mode=="orientation" {return orientation(v);}
    if mode=="quaternion" {
        let norm=g.graph_magnitude(v);
        return length(v)==4&&norm>1e-12f64&&is_finite(norm);
    }
    if mode=="vector" {return length(v)==size;}
    return length(v)==1&&(mode!="positive"||v.at_or(0,0f64)>0f64);
}
fn bezier(h:List<f64>)->Bool {
    if length(h)!=4||!finite(h) {return false;}
    let x=h.at_or(0,0f64);
    let y=h.at_or(2,0f64);
    return x>=0f64&&x<=1f64&&y>=0f64&&y<=1f64&&m.abs(h.at_or(1,0f64))<=16f64&&m.abs(h.at_or(3,0f64))<=16f64;
}
fn validKey(k:Key,schema:List<Channel>,first:Key)->Bool {
    if !is_finite(k.time)||k.time<0f64||length(k.values)!=length(schema) {return false;}
    var ok:Bool=k.handles.fold(fn(h)=>bezier(h),fn(unit)=>g.graph_easeName(k.ease));
    var i:u32=0;
    for c in schema {
        ok=ok&&valid(k.values.at_or(i,[]),c.mode,length(first.values.at_or(i,[])));
        i=i+1;
    }
    return ok;
}
fn normalize(k:Key,schema:List<Channel>)->Key {
    let blank=Channel{name:"",mode:""};
    return Key{..k,values:k.values.map_indexed(fn(i)=>fn(v)=>if schema.at_or(i,blank).mode=="quaternion" {g.graph_unit(v)} else {v})};
}
fn column(k:List<Key>,i:u32,c:Channel)->Column {
    let values=k.map(fn(v)=>v.values.at_or(i,[]));
    if c.mode!="radians" {return Column{channel:c,values:values};}
    let angles=g.graph_unwrap(values.map(fn(row)=>row.at_or(0,0f64)));
    return Column{channel:c,values:angles.map(fn(a)=>[a])};
}
pub fn create(schema:List<Channel>,input:List<Key>)->Result<Track,String> {
    var ok:Bool=length(schema)>0;
    var names:List<String>=[];
    for c in schema {
        ok=ok&&c.name!=""&&g.graph_mode(c.mode)&&foldl(names,true,fn(s)=>fn(b)=>b&&s!=c.name);
        names=names.concat([c.name]);
    }
    let first=input.at_or(0,key(0f64,[]));
    let sorted=events.order(input.map(fn(k)=>k.time)).map(fn(i)=>input.at_or(i,first));
    var last:f64=0f64;
    var rows:Buffer<Key>=Buffer.empty();
    for k in sorted {
        ok=ok&&(rows.len()==0||k.time>last)&&validKey(k,schema,first);
        if ok {rows=rows.push(normalize(k,schema));}
        last=k.time;
    }
    if !ok {return Err("Invalid schema, value, easing or duplicate key time");}
    let keys=rows.freeze();
    return Ok(Track{keys:keys,times:keys.map(fn(k)=>k.time),duration:last,columns:schema.map_indexed(fn(i)=>fn(c)=>column(keys,i,c))});
}
fn sampleColumn(c:Column,span:g.Interval,u:f64)->List<f64> {
    let a=c.values.at_or(span.a,[]);
    let b=c.values.at_or(span.b,[]);
    let mode=c.channel.mode;
    if mode=="orientation" {return g.graph_pose(a,b,u);}
    if mode=="quaternion" {return g.graph_slerp(a,b,u);}
    if mode=="vector" {return g.graph_mix(a,b,u);}
    return [g.graph_scalarValue(a.at_or(0,0f64),b.at_or(0,0f64),u,mode=="positive")];
}
pub fn sample(t:Track,time:f64)->Result<Option<List<List<f64>>>,String> {
    if !is_finite(time) {return Err("Sample time must be finite");}
    if length(t.keys)==0 {return Ok(None);}
    let span=g.graph_interval(t.times,time);
    let k=t.keys.at_or(span.a,key(0f64,[]));
    let p=span.progress;
    let u=if p==0f64||p==1f64 {p} else {k.handles.fold(fn(h)=>g.graph_cubic(h,p),fn(unit)=>g.graph_ease(p,k.ease))};
    return Ok(Some(t.columns.map(fn(c)=>sampleColumn(c,span,u))));
}
