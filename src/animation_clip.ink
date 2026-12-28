module Studio.AnimationClip;

import "rig.ink" as r;
import "animation_acts.ink" as acts;
import "animation_timing.ink" as timing;
import "animation_events.ink" as events;
import "animation_presentation.ink" as presentation;
import "animation_pose.ink" as pose;
import "animation_states.ink" as states;

// Numeric tracks use the declaration index of a puppet part. Scalar
// values have one component. Cue order is independent of event time.
record Track {part:u32,channel:String,keys:List<timing.Key>,}
record Value {part:u32,channel:String,v:List<f64>,}
record Cue {at:f64,id:String,}
record Follow {part:u32,source:u32,lagFrames:f64,strength:f64,limit:f64,weight:f64,}
record Driver {part:u32,channel:String,axis:u32,absolute:Bool,from:f64,to:f64,linear:Bool,}
record Source {tracks:List<Track>,duration:f64,loop:Bool,parts:List<u32>,speed:f64,offset:f64,repeat:Bool,}
record Layer {
    values:List<Value>,source:Option<Source>,driver:Option<Driver>,solo:Bool,enabled:Bool,corrective:Bool,
    start:f64,stop:Option<f64>,fade:f64,weight:List<timing.Key>,
}
record Clip {
    id:String,duration:f64,loop:Bool,fps:f64,tracks:List<Track>,cues:List<Cue>,events:List<Cue>,
    follow:List<Follow>,layers:List<Layer>,timeline:presentation.Timeline,
}
record Play {age:f64,time:f64,values:List<Value>,passed:List<String>,events:events.Window,}
pub fn clip(id:String,duration:f64,loop:Bool,tracks:List<Track>)->Clip {
    return Clip{id:id,duration:if duration==0f64 {1f64} else {duration},loop:loop,tracks:tracks,fps:30f64,
        cues:[],events:[],follow:[],layers:[],timeline:presentation.Timeline{items:[],points:[]}};
}
pub fn retime(c:Clip,intervals:List<presentation.Interval>)->Clip {
    var points:Buffer<f64>=Buffer.empty();
    for v in intervals {points=points.push(v.start).push(v.end);}
    let times=points.freeze();
    let sorted=events.order(times).map(fn(i)=>times.at_or(i,0f64));
    return Clip{..c,timeline:presentation.Timeline{items:intervals,points:sorted}};
}
fn duration(kind:String)->f64 {
    if kind=="attack" {return 0.62f64;}
    if kind=="hurt" || kind=="defeat" {return 0.55f64;}
    if kind=="victory" {return 0.9f64;}
    if kind=="dodge" {return 0.5f64;}
    if kind=="heart-hurt" {return 0.68f64;}
    if kind=="heart-recover" {return 0.42f64;}
    if kind=="press" {return 0.28f64;}
    if kind=="denied" {return 0.3f64;}
    return 0.6f64;
}
fn vector(p:r.Point)->List<f64> {return [p.x,p.y,p.z];}
record Options {part:u32,direction:f64,dur:f64,unit:f64,along:r.Point,keep:Bool,gain:f64,}
pub fn defaults()->Options {
    return Options{part:0,direction:1f64,dur:0f64,unit:1f64/180f64,along:r.point(1f64,0f64,0f64),keep:true,gain:1f64};
}
pub fn action(kind:String,o:Options)->Clip {
    let dur=if o.dur==0f64 {duration(kind)} else {o.dur};
    let rows=acts.tracks(kind,o.direction,dur,o.unit,o.along,o.keep,o.gain);
    let p=Track{part:o.part,channel:"pos",keys:rows.map(fn(v)=>timing.key(v.at,vector(v.pos)))};
    let s=Track{part:o.part,channel:if o.keep {"stretch"} else {"scale"},
        keys:rows.map(fn(v)=>timing.key(v.at,if o.keep {[v.stretch]} else {vector(v.scale)}))};
    let rot=Track{part:o.part,channel:"rot",keys:rows.map(fn(v)=>timing.key(v.at,vector(v.rot)))};
    return clip(kind,dur,false,[p,s,rot]);
}
// KIT.acts.clip adds authored tracks via Object.assign. Replacing a
// generated channel retains its original position, including when the
// replacement has no keys. New parts append in declaration order.
fn assign(tracks:List<Track>,extra:Track)->List<Track> {
    var found:Bool=false;
    var out:Buffer<Track>=Buffer.empty();
    for tr in tracks {
        if tr.part==extra.part && tr.channel==extra.channel {
            found=true;
            out=out.push(extra);
        } else {out=out.push(tr);}
    }
    if !found {out=out.push(extra);}
    return out.freeze();
}
record Parent {part:u32,parent:u32,}
record Tool {motion:Follow,inherit:Bool,}
record Extras {
    more:List<Track>,cues:List<Cue>,intervals:List<presentation.Interval>,
    layers:List<Layer>,parents:List<Parent>,tools:List<Tool>,
}
pub fn extras()->Extras {return Extras{more:[],cues:[],intervals:[],layers:[],parents:[],tools:[]};}
// A missing explicit source uses the part's parent. Index zero is a valid
// source, and a missing parent must not accidentally bind to it.
pub fn preset(part:u32,sourcePart:Option<u32>,name:String)->Tool {
    let lag=choose(name=="subtle",2f64,choose(name=="loose",5f64,3f64));
    let strength=choose(name=="subtle",0.35f64,choose(name=="loose",0.9f64,0.65f64));
    let motion=Follow{part:part,source:sourcePart.fold(fn(id)=>id,fn(unit)=>0),
        lagFrames:lag,strength:strength,limit:45f64,weight:1f64};
    return Tool{motion:motion,inherit:sourcePart==None};
}
fn resolveTools(options:Extras)->List<Follow> {
    var out:Buffer<Follow>=Buffer.empty();
    for tool in options.tools {
        let f=tool.motion;
        if tool.inherit {
            for p in options.parents {
                if p.part==f.part {out=out.push(Follow{..f,source:p.parent});}
            }
        } else {out=out.push(f);}
    }
    return out.freeze();
}
pub fn actionWith(kind:String,o:Options,options:Extras)->Clip {
    let body=action(kind,o);
    var tracks:List<Track>=body.tracks;
    for tr in options.more {tracks=assign(tracks,tr);}
    let built=Clip{..body,tracks:tracks,cues:options.cues,layers:options.layers,follow:resolveTools(options)};
    return retime(built,options.intervals);
}
pub fn spin(part:u32,duration:f64,bob:f64)->Clip {
    let dur=if duration==0f64 {8f64} else {duration};
    let idle=acts.spin(dur,bob);
    let rot=idle.rotations.map(fn(v)=>timing.Key{at:v.at,value:vector(v.value),curve:"linear",bezier:[]});
    let pos=idle.positions.map(fn(v)=>timing.key(v.at,vector(v.value)));
    return clip("spin",dur,true,[Track{part:part,channel:"rot",keys:rot},Track{part:part,channel:"pos",keys:pos}]);
}
pub fn get(values:List<Value>,part:u32,ch:String,fallback:List<f64>)->List<f64> {
    var result:List<f64>=fallback;
    for v in values {if v.part==part && v.channel==ch {result=v.v;}}
    return result;
}
pub fn put(values:List<Value>,v:Value)->List<Value> {
    var out:Buffer<Value>=Buffer.empty();
    var found:Bool=false;
    for row in values {
        if row.part==v.part && row.channel==v.channel {found=true;out=out.push(v);}
        else {out=out.push(row);}
    }
    if !found {out=out.push(v);}
    return out.freeze();
}
fn rest(v:Value)->List<f64> {
    let neutral=if timing.multiplies(v.channel) {1f64} else {0f64};
    return v.v.map(fn(x)=>neutral);
}
pub fn add(a:List<Value>,more:List<Value>,w:f64)->List<Value> {
    var out:List<Value>=a;
    for v in more {
        let old=get(out,v.part,v.channel,rest(v));
        out=put(out,Value{..v,v:pose.add(old,v.v,timing.multiplies(v.channel),w)});
    }
    return out;
}
pub fn blend(a:List<Value>,b:List<Value>,w:f64)->List<Value> {
    var keys:List<Value>=a;
    for v in b {keys=put(keys,v);}
    let channels=keys.map(fn(v)=>states.Channel{mode:"linear",from:get(a,v.part,v.channel,rest(v)),to:get(b,v.part,v.channel,rest(v))});
    let values=states.blend(channels,w);
    return keys.map_indexed(fn(i)=>fn(v)=>Value{..v,v:values.at_or(i,[])});
}
pub fn time(c:Clip,t:f64)->f64 {return timing.wrap(presentation.elapsed(c.timeline,t),c.duration,c.loop);}
fn read(tracks:List<Track>,t:f64)->List<Value> {
    var out:List<Value>=[];
    for tr in tracks {
        if length(tr.keys)>0 {
            let v=timing.keys(tr.keys,t,[]);
            out=put(out,Value{part:tr.part,channel:tr.channel,v:v});
        }
    }
    return out;
}
fn follow(base:List<Value>,past:List<Value>,values:List<Value>,f:Follow)->List<Value> {
    let zero=[0f64,0f64,0f64];
    let now=get(base,f.source,"rot",zero);
    let old=get(past,f.source,"rot",zero);
    let rot=get(values,f.part,"rot",zero);
    let v=pose.follow(rot,now,old,f.limit,f.weight,f.strength);
    return put(values,Value{part:f.part,channel:"rot",v:v});
}
// KIT.anim.clip.sample(time, pose) overwrites keyed channels only. The
// destination can already contain other channels and follower rotations,
// but the two source poses used to measure motion must be plain keys.
pub fn sampleInto(c:Clip,t:f64,initial:List<Value>,sourceTime:Bool,plainOnly:Bool)->List<Value> {
    let at=if sourceTime || plainOnly {timing.wrap(t,c.duration,c.loop && !sourceTime)} else {time(c,t)};
    let base=read(c.tracks,at);
    var merged:List<Value>=initial;
    if length(initial)==0 {merged=base;} else {
        for v in base {merged=put(merged,v);}
    }
    if plainOnly {return merged;}
    var values:List<Value>=layers(c,merged,at,"base");
    for f in c.follow {
        if f.weight!=0f64 {
            let past=read(c.tracks,timing.wrap(at-f.lagFrames/c.fps,c.duration,c.loop));
            values=follow(base,past,values,f);
        }
    }
    return layers(c,values,at,"corrective");
}
pub fn sampleAt(c:Clip,t:f64,sourceTime:Bool,plainOnly:Bool)->List<Value> {
    return sampleInto(c,t,[],sourceTime,plainOnly);
}
pub fn sample(c:Clip,t:f64)->List<Value> {return sampleAt(c,t,false,false);}
pub fn passed(c:Clip,start:f64,end:f64)->List<String> {
    var names:Buffer<String>=Buffer.empty();
    for q in c.cues {if pose.passed(q.at,start,end,c.loop) {names=names.push(q.id);}}
    for q in c.events {if pose.passed(q.at,start,end,c.loop) {names=names.push(q.id);}}
    return names.freeze();
}
pub fn ghosts(c:Clip,t:f64,spacing:f64)->List<f64> {
    if spacing>0f64 || length(c.tracks)==0 {
        return pose.ghost_spacing(t,c.duration,if spacing>0f64 {spacing} else {0.15f64});
    }
    var keys:Buffer<f64>=Buffer.empty();
    for tr in c.tracks {for key in tr.keys {keys=keys.push(key.at);}}
    return pose.ghost_keys(keys.freeze(),t);
}
pub fn named(c:Clip)->List<events.Named> {return c.events.map(fn(v)=>events.named(v.id,v.at));}
pub fn legacy(c:Clip)->List<events.Legacy> {
    return c.cues.map(fn(v)=>events.Legacy{time:v.at,name:v.id,enabled:true,typed:false});
}
pub fn playback(c:Clip,mode:String,speed:f64)->Result<events.Playback,String> {
    return events.playback(named(c),legacy(c),c.duration,c.loop,mode,speed);
}
// Emission indices address the prepared rows, including eligible legacy
// cues before named events. Preserve their order at simultaneous times.
pub fn eventsBetween(c:Clip,start:f64,end:f64,speed:f64)->events.Window {
    if length(c.cues)==0&&length(c.events)==0 {return events.Window{cycles:false,overflow:false,events:[]};}
    return playback(c,"clip",speed).fold(fn(p)=>events.between(p.lane,start,end),
        fn(err)=>events.Window{cycles:false,overflow:true,events:[]});
}
pub fn play(c:Clip,start:f64,end:f64)->Play {
    let at=time(c,end);
    return Play{age:end,time:at,values:sampleAt(c,at,true,false),passed:passed(c,time(c,start),at),
        events:eventsBetween(c,start,end,1f64)};
}

// Source layers sample only the original keys. All drivers in the
// corrective pass read the same snapshot taken after follow-through.
pub fn layer(values:List<Value>)->Layer {
    return Layer{values:values,source:None,driver:None,enabled:true,solo:false,corrective:false,
        start:0f64,stop:None,fade:0f64,weight:[]};
}
pub fn source(c:Clip,parts:List<u32>)->Source {
    return Source{tracks:c.tracks,duration:c.duration,loop:c.loop,parts:parts,speed:1f64,offset:0f64,repeat:true};
}
fn sourcePose(s:Source,t:f64,start:f64)->List<Value> {
    let age=pose.layer_time(t,start,s.speed,s.offset,s.duration,s.repeat);
    let values=read(s.tracks,timing.wrap(age,s.duration,s.loop));
    if length(s.parts)==0 {return values;}
    return values.filter(fn(v)=>foldl(s.parts,false,fn(i)=>fn(found)=>found || i==v.part));
}
pub fn driver(d:Driver,base:List<Value>)->f64 {
    let neutral=if timing.multiplies(d.channel) {1f64} else {0f64};
    let v=get(base,d.part,d.channel,[]).at_or(d.axis,neutral);
    if !is_finite(v) {return 0f64;}
    return pose.driver(v,d.absolute,d.from,d.to,d.linear);
}
pub fn influence(a:Layer,t:f64,dur:f64)->f64 {
    if !a.enabled {return 0f64;}
    let strength=timing.keys(a.weight,t,[1f64]).at_or(0,1f64);
    let stop=a.stop.fold(fn(v)=>v,fn(unit)=>dur);
    return pose.influence(a.start,stop,dur,a.fade,t,strength);
}
fn applyLayer(a:Layer,base:List<Value>,values:List<Value>,t:f64,dur:f64)->List<Value> {
    let w=influence(a,t,dur)*a.driver.fold(fn(d)=>driver(d,base),fn(unit)=>1f64);
    if w==0f64 || is_nan(w) {return values;}
    let more=a.source.fold(fn(s)=>sourcePose(s,t,a.start),fn(unit)=>a.values);
    return add(values,more,w);
}
pub fn layers(c:Clip,base:List<Value>,t:f64,phase:String)->List<Value> {
    if length(c.layers)==0 {return base;}
    let flags=c.layers.map(fn(a)=>pose.Layer{enabled:a.enabled,solo:a.solo,driver:a.driver!=None,
        corrective:a.corrective || a.driver!=None});
    let plan=pose.pass(flags,phase);
    var values:List<Value>=base;
    for i in plan.order {values=applyLayer(c.layers.at_or(i,layer([])),base,values,t,c.duration);}
    return values;
}

// A.blend replaces all channels on participating parts, leaving other
// parts in the caller's destination intact. Rotations are linear here.
// Shortest-path rotation belongs to timed graph crossfades.
pub fn blendInto(a:List<Value>,b:List<Value>,w:f64,out:List<Value>)->List<Value> {
    let rows=blend(a,b,w);
    let kept=out.filter(fn(v)=>foldl(rows,true,fn(row)=>fn(ok)=>ok&&row.part!=v.part));
    return kept.concat(rows);
}

record Shot {source:Clip,cues:List<presentation.Authored>,}
pub fn shot(c:Clip,cues:List<presentation.Authored>)->Shot {
    return Shot{source:retime(c,c.timeline.items.concat(presentation.intervals(cues))),cues:cues};
}
pub fn present(s:Shot,time:f64)->presentation.State {return presentation.state(s.cues,time,s.source.timeline);}
