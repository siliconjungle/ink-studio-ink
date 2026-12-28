module StudioAnimationBlocking;
import "animation_clip.ink" as clip;
import "animation_timing.ink" as timing;
import "animation_raised.ink" as raised;
import "animation_events.ink" as events;

// Missing keys, scalar channels and vectors stay distinct until the
// channel width is known. Uniform scales can mix with XYZ scales.
record Value {kind:u32,values:List<f64>,}
record Channel {valid:Bool,vector:Bool,values:List<List<f64>>,}
record Mixed {valid:Bool,vector:Bool,values:List<f64>,}
record Marker {time:f64,pose:Bool,}
record Segment {id:u32,left:u32,right:u32,}
record Plan {valid:Bool,markers:List<Segment>,}
record Range {lo:u32,hi:u32,}

pub fn valid(channel:String,width:u32,vector:Bool)->Bool {
    if channel=="turn" {return vector&&width==9;}
    if channel=="pos"||channel=="rot" {return vector&&width==3;}
    if channel=="scale" {return !vector||width==3;}
    return width>0;
}
fn mirrored(channel:String,v:f64,i:u32)->f64 {
    if channel=="twist" {return -v;}
    if channel=="pos"&&i==0 {return -v;}
    if channel=="rot"&&i!=0 {return -v;}
    if channel=="turn"&&(i==1||i==2||i==3||i==6) {return -v;}
    return v;
}
pub fn mirror(channel:String,values:List<f64>)->List<f64> {
    return values.map_indexed(fn(i)=>fn(x)=>mirrored(channel,x,i));
}
fn neutral(channel:String,width:u32)->List<f64> {
    if channel=="turn" {return [1f64,0f64,0f64,0f64,1f64,0f64,0f64,0f64,1f64];}
    let fallback=if raised.multiplies(channel)||channel=="show" {1f64} else {0f64};
    return buffer_fill(width,fallback).freeze();
}
fn promote(input:Value,rest:List<f64>)->List<f64> {
    if input.kind==0 {return rest;}
    if input.kind==1&&length(rest)>1 {return buffer_fill(length(rest),input.values.at_or(0,0f64)).freeze();}
    return input.values;
}
fn channel_values(name:String,values:List<Value>)->Channel {
    var width:u32=0;
    var scalar:Bool=false;
    var consistent:Bool=true;
    for item in values {
        if item.kind==2 {
            if width!=0&&width!=length(item.values) {consistent=false;}
            width=length(item.values);
        }
        if item.kind==1 {scalar=true;}
    }
    let vector=width>0;
    let rest=neutral(name,if vector {width} else {1});
    let ok=consistent&&(!vector||!scalar||name=="scale");
    return Channel{valid:ok,vector:vector,values:values.map(fn(v)=>promote(v,rest))};
}
fn delta(angle:Bool,x:f64,y:f64)->f64 {
    return if angle {raised.short_angle(x,y)} else {y-x};
}
fn lerp(a:List<f64>,b:List<f64>,angle:Bool,w:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+delta(angle,x,b.at_or(i,0f64))*w);
}
pub fn between(name:String,from:Value,to:Value,weight:f64)->Mixed {
    let c=channel_values(name,[from,to]);
    let out=lerp(c.values.at_or(0,[]),c.values.at_or(1,[]),name=="rot",weight);
    return Mixed{valid:c.valid,vector:c.vector,values:out};
}
pub fn track(name:String,values:List<Value>)->Channel {
    let channel=channel_values(name,values);
    if name!="rot"||!channel.valid {return channel;}
    var out:Buffer<List<f64>>=Buffer.empty();
    var last:List<f64>=[];
    for row in channel.values {
        let next=if length(last)==0 {row} else {lerp(last,row,true,1f64)};
        out=out.push(next);
        last=next;
    }
    return Channel{..channel,values:out.freeze()};
}
fn following(sorted:List<Marker>)->List<u32> {
    let n=length(sorted);
    var right:u32=n;
    var neighbors:Buffer<u32>=buffer_fill(n,n);
    var k:u32=n;
    for entry in sorted {
        k=k-1;
        if sorted.at_or(k,Marker{time:0f64,pose:false}).pose {right=k;}
        neighbors=neighbors.set(k,right);
    }
    return neighbors.freeze();
}
pub fn plan(markers:List<Marker>)->Plan {
    let ids=events.order(markers.map(fn(row)=>row.time));
    let fallback=Marker{time:0f64,pose:false};
    let sorted=ids.map(fn(i)=>markers.at_or(i,fallback));
    let neighbors=following(sorted);
    let n=length(markers);
    var left:u32=n;
    var ok:Bool=true;
    var earlier:f64=-1f64;
    var out:Buffer<Segment>=Buffer.empty();
    for row in sorted {
        let i=out.len();
        if row.pose {left=i;}
        let next=neighbors.at_or(i,n);
        if left==n||next==n||earlier==row.time {ok=false;}
        earlier=row.time;
        out=out.push(Segment{id:ids.at_or(i,n),left:left,right:next});
    }
    return Plan{valid:ok,markers:out.freeze()};
}
pub fn times(raw:List<f64>)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    var last:f64=0f64;
    for id in events.order(raw) {
        let x=raw.at_or(id,0f64);
        if values.len()==0||x!=last {values=values.push(x);}
        last=x;
    }
    return values.freeze();
}
fn narrow(times:List<f64>,t:f64,s:Range)->Range {
    let mid=s.lo+quot_or(s.hi-s.lo,2,0);
    return if times.at_or(mid,0f64)<=t {Range{..s,lo:mid+1}} else {Range{..s,hi:mid}};
}
pub fn held(times:List<f64>,t:f64)->f64 {
    let bounds=Range{lo:0,hi:length(times)};
    let found=repeat_until(32,bounds,fn(s)=>s.lo>=s.hi,fn(i)=>fn(s)=>narrow(times,t,s));
    return if found.lo==0 {0f64} else {times.at_or(found.lo-1,0f64)};
}

// Resolve the story poses once. Each intervening key uses its own bias
// between those same poses, regardless of other breakdowns in the span.
record Asset {id:String,name:String,values:List<clip.Value>,}
record Landmark {time:f64,pose:Option<String>,bias:Option<f64>,name:Option<String>,ease:String,}
record Frame {key:Landmark,label:String,values:List<clip.Value>,}
record Story {motion:clip.Clip,stepped:clip.Clip,markers:List<Landmark>,}
record Hold {source:clip.Clip,stops:List<f64>,}
pub fn storyPose(time:f64,id:String)->Landmark {
    return Landmark{time:time,pose:Some(id),bias:None,name:None,ease:"smooth"};
}
pub fn breakdown(time:f64,bias:f64)->Landmark {
    return Landmark{..storyPose(time,""),pose:None,bias:Some(bias)};
}
fn acceptable(v:clip.Value)->Bool {
    let n=length(v.v);
    return events.identifier(v.channel)&&valid(v.channel,n,n!=1)&&foldl(v.v,true,fn(x)=>fn(ok)=>ok&&is_finite(x));
}
fn resolve(shelf:List<Asset>,key:Landmark)->Frame {
    let found=shelf.filter(fn(v)=>key.pose==Some(v.id));
    let asset=found.at_or(0,Asset{id:"",name:"Breakdown",values:[]});
    let label=key.name.fold(fn(s)=>s,fn(unit)=>asset.name);
    let good=key.bias.fold(fn(w)=>key.pose==None&&w>=0f64&&w<=1f64,
        fn(unit)=>length(found)==1&&events.identifier(asset.id)&&events.nonblank(asset.name));
    let ok=good&&events.nonblank(label)&&events.easing(key.ease)&&is_finite(key.time)&&key.time>=0f64&&
        foldl(asset.values,true,fn(v)=>fn(b)=>b&&acceptable(v));
    return Frame{key:Landmark{..key,name:Some(label)},label:if ok {label} else {""},values:asset.values};
}
fn compileTrack(frames:List<Frame>,segments:List<Segment>,v:clip.Value)->clip.Track {
    let fallback=Frame{key:storyPose(0f64,""),label:"",values:[]};
    let raw=frames.map(fn(f)=>valueOf(f.values,v));
    let blank=Value{kind:0,values:[]};
    var values:Buffer<Value>=Buffer.empty();
    var ok:Bool=true;
    for span in segments {
        let a=raw.at_or(span.left,blank);
        let b=raw.at_or(span.right,blank);
        let w=frames.at_or(values.len(),fallback).key.bias.fold(fn(x)=>x,fn(unit)=>0f64);
        let mix=between(v.channel,a,b,w);
        ok=ok&&mix.valid;
        let kind:u32=if mix.vector {2} else {1};
        let missing=a.kind==0&&b.kind==0;
        values=values.push(if span.left==span.right||missing {a} else {Value{kind:kind,values:mix.values}});
    }
    let channel=track(v.channel,values.freeze());
    let keys=frames.map_indexed(fn(i)=>fn(f)=>timing.Key{at:f.key.time,value:channel.values.at_or(i,[]),curve:f.key.ease,bezier:[]});
    return clip.Track{part:v.part,channel:v.channel,keys:if ok&&channel.valid {keys} else {[]}};
}
fn stepTrack(t:clip.Track)->clip.Track {
    return clip.Track{..t,keys:t.keys.map(fn(k)=>timing.Key{..k,curve:"step"})};
}
pub fn create(shelf:List<Asset>,keys:List<Landmark>,duration:Option<f64>,fps:f64)->Result<Story,String> {
    if length(keys)==0||!is_finite(fps)||fps<=0f64 {return Err("Invalid blocking keys or rate");}
    let p=plan(keys.map(fn(k)=>Marker{time:k.time,pose:k.pose!=None}));
    if !p.valid {return Err("Duplicate time or unbounded breakdown");}
    let frames=p.markers.map(fn(s)=>resolve(shelf,keys.at_or(s.id,storyPose(0f64,""))));
    var channels:List<clip.Value>=[];
    var end:f64=0f64;
    var ok:Bool=true;
    for f in frames {
        end=f.key.time;
        ok=ok&&f.label!="";
        for v in f.values {channels=clip.put(channels,v);}
    }
    let last=end;
    let dur=duration.fold(fn(x)=>x,fn(unit)=>if last>0f64 {last} else {1f64});
    if !ok||!is_finite(dur)||dur<=0f64||dur<end {return Err("Invalid pose, landmark or duration");}
    let tracks=channels.map(fn(v)=>compileTrack(frames,p.markers,v));
    if !foldl(tracks,true,fn(t)=>fn(b)=>b&&length(t.keys)>0) {return Err("Inconsistent channel widths");}
    let motion=clip.Clip{..clip.clip("",dur,false,tracks),fps:fps};
    return Ok(Story{motion:motion,stepped:clip.Clip{..motion,tracks:tracks.map(fn(t)=>stepTrack(t))},markers:frames.map(fn(f)=>f.key)});
}
pub fn heldClip(c:clip.Clip)->Hold {
    var raw:Buffer<f64>=Buffer.empty();
    for t in c.tracks {for k in t.keys {raw=raw.push(k.at);}}
    return Hold{source:c,stops:times(raw.freeze())};
}
pub fn sample(h:Hold,time:f64,out:List<clip.Value>)->List<clip.Value> {
    return clip.sampleInto(h.source,held(h.stops,time),out,true,false);
}

// The same saved assets feed story landmarks and interactive pose edits.
record Pair {left:u32,right:u32,}
record Shelf {assets:List<Asset>,pairs:List<Pair>,}
fn contains(ids:List<u32>,id:u32)->Bool {return foldl(ids,false,fn(v)=>fn(b)=>b||id==v);}
fn validPose(values:List<clip.Value>)->Bool {
    return foldl(values,true,fn(v)=>fn(ok)=>ok&&acceptable(v));
}
fn validAsset(v:Asset)->Bool {return events.identifier(v.id)&&events.nonblank(v.name)&&validPose(v.values);}
pub fn shelf(assets:List<Asset>,pairs:List<Pair>)->Result<Shelf,String> {
    var ids:List<u32>=[];
    var ok:Bool=true;
    for p in pairs {
        ok=ok&&p.left!=p.right&&!contains(ids,p.left)&&!contains(ids,p.right);
        ids=ids.concat([p.left,p.right]);
    }
    for v in assets {ok=ok&&validAsset(v)&&length(assets.filter(fn(a)=>a.id==v.id))==1;}
    if !ok {return Err("Invalid saved pose or mirror pair");}
    return Ok(Shelf{assets:assets,pairs:pairs});
}
pub fn get(s:Shelf,id:String)->Result<Asset,String> {
    let found=s.assets.filter(fn(v)=>v.id==id);
    if length(found)==0 {return Err("Unknown saved pose");}
    return Ok(found.at_or(0,Asset{id:"",name:"",values:[]}));
}
pub fn save(s:Shelf,v:Asset)->Result<Shelf,String> {
    if !validAsset(v) {return Err("Invalid saved pose");}
    let present=foldl(s.assets,false,fn(a)=>fn(b)=>b||a.id==v.id);
    let rows=if present {s.assets.map(fn(a)=>if a.id==v.id {v} else {a})} else {s.assets.concat([v])};
    return Ok(Shelf{..s,assets:rows});
}
pub fn remove(s:Shelf,id:String)->Shelf {return Shelf{..s,assets:s.assets.filter(fn(v)=>v.id!=id)};}
fn opposite(pairs:List<Pair>,id:u32)->u32 {
    var result:u32=id;
    for p in pairs {
        if p.left==id {result=p.right;}
        if p.right==id {result=p.left;}
    }
    return result;
}
fn reflected(pairs:List<Pair>,v:clip.Value)->clip.Value {
    return clip.Value{..v,part:opposite(pairs,v.part),v:mirror(v.channel,v.v)};
}
fn valueOf(rows:List<clip.Value>,v:clip.Value)->Value {
    let data=clip.get(rows,v.part,v.channel,[]);
    return Value{kind:if length(data)==0 {0} else {if length(data)==1 {1} else {2}},values:data};
}
fn interpolate(base:List<clip.Value>,target:List<clip.Value>,weight:f64)->Result<List<clip.Value>,String> {
    if weight==1f64 {return Ok(target);}
    var keys:List<clip.Value>=base;
    for v in target {keys=clip.put(keys,v);}
    var out:Buffer<clip.Value>=Buffer.empty();
    var ok:Bool=true;
    for v in keys {
        let blended=between(v.channel,valueOf(base,v),valueOf(target,v),weight);
        ok=ok&&blended.valid;
        out=out.push(clip.Value{..v,v:blended.values});
    }
    if !ok {return Err("Inconsistent pose channels");}
    return Ok(out.freeze());
}
fn scoped(base:List<clip.Value>,target:List<clip.Value>,ids:List<u32>,weight:f64)->Result<List<clip.Value>,String> {
    let all=base.concat(target).map(fn(v)=>v.part);
    if length(ids)==0||!foldl(ids,true,fn(id)=>fn(ok)=>ok&&contains(all,id)) {return Err("Unknown pose part");}
    if weight==0f64 {return Ok(base);}
    let prior=base.filter(fn(v)=>contains(ids,v.part));
    let selected=target.filter(fn(v)=>contains(ids,v.part));
    let values=interpolate(prior,selected,weight)?;
    return Ok(base.filter(fn(v)=>!contains(ids,v.part)).concat(values));
}
pub fn apply(s:Shelf,id:String,base:List<clip.Value>,parts:Option<List<u32>>,weight:f64,flip:Bool)->Result<List<clip.Value>,String> {
    if !validPose(base)||!is_finite(weight)||weight<0f64||weight>1f64 {return Err("Invalid pose or influence");}
    let v=get(s,id)?;
    let target=if flip {v.values.map(fn(row)=>reflected(s.pairs,row))} else {v.values};
    return parts.fold(fn(ids)=>scoped(base,target,ids,weight),fn(unit)=>if weight==0f64 {Ok(base)} else {interpolate(base,target,weight)});
}
