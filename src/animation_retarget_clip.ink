module Studio.AnimationRetargetClip;
import "animation_retarget_profile.ink" as profile;
import "animation_retarget.ink" as rt;
import "animation_motion_layers.ink" as motion;
import "animation_clip.ink" as clip;
import "animation_timing.ink" as timing;
import "animation_events.ink" as events;
import "animation_playback.ink" as play;
import "animation_skin.ink" as skin;
import "rig.ink" as r;

record Link {role:u32,source:u32,dest:u32,pair:rt.Pair,}
record Skipped {part:u32,channel:String,reason:String,}
record Plan {
    source:motion.Source,travel:String,alignment:rt.Alignment,links:List<Link>,status:String,
    from:profile.Rig,to:profile.Rig,skipped:List<Skipped>,conflicts:List<u32>,
}
fn mapped(links:List<Link>,part:u32)->Bool {return foldl(links,false,fn(a)=>fn(hit)=>hit || a.source==part);}
fn supported(ch:String)->Bool {return ch=="pos" || ch=="rot" || ch=="turn" || ch=="scale" || ch=="show";}
fn incomplete(a:profile.Rig)->Bool {return foldl(a.missing,false,fn(v)=>fn(b)=>b || v.required || v.unknown);}
fn skip(links:List<Link>,i:u32,ch:String)->Skipped {
    let reason=if !mapped(links,i) {"unmapped-part"} else {if !supported(ch) {"unsupported-channel"} else {""}};
    return Skipped{part:i,channel:ch,reason:reason};
}
fn assemble(source:motion.Source,travel:String,a:profile.Rig,b:profile.Rig,x:rt.Alignment)->Plan {
    var pairs:Buffer<Link>=Buffer.empty();
    var conflicts:Buffer<u32>=Buffer.empty();
    var root:Bool=false;
    var i:u32=0;
    for q in x.matches {
        if q.driven {
            pairs=pairs.push(Link{role:i,source:a.parts.at_or(i,0),dest:b.parts.at_or(i,0),pair:q.pair});
            root=root || q.pair.root;
        }
        if q.conflict {conflicts=conflicts.push(i);}
        i=i+1;
    }
    let links=pairs.freeze();
    let tracks=source.clip.tracks.map(fn(t)=>skip(links,t.part,t.channel));
    let programs=source.programs.map(fn(t)=>skip(links,t.part,t.channel));
    let skipped=tracks.concat(programs).filter(fn(t)=>t.reason!="");
    let status=rt.status(root,incomplete(a) || incomplete(b),length(skipped),conflicts.len());
    return Plan{source:source,travel:travel,alignment:x,links:links,status:status,from:a,to:b,skipped:skipped,conflicts:conflicts.freeze()};
}
pub fn create(source:motion.Source,p:profile.Profile,from:profile.Spec,to:profile.Spec,travel:String)->Result<Plan,String> {
    if !(travel=="scaled" || travel=="in-place" || travel=="unscaled") || !is_finite(source.clip.duration) || source.clip.duration<=0f64 {
        return Err("Expected a valid travel mode and clip");
    }
    if (from.unit==None)!=(to.unit==None) {return Err("Supply a unit for both retarget rigs");}
    let a=profile.readRig(p,from)?;
    let b=profile.readRig(p,to)?;
    let units=rt.Ratio{source:from.unit.fold(fn(x)=>x,fn(u)=>0f64),target:to.unit.fold(fn(x)=>x,fn(u)=>0f64)};
    let x=rt.align(a.rest,b.rest,p.chains,units,p.root);
    if !is_finite(x.scale) || x.scale<=0f64 {return Err("Invalid retarget rig scale");}
    return Ok(assemble(source,travel,a,b,x));
}
fn channel(a:Link,v:List<clip.Value>,prev:List<clip.Value>)->rt.Channel {
    let pos=clip.get(v,a.source,"pos",[]);
    let rot=clip.get(v,a.source,"rot",[]);
    let turn=clip.get(v,a.source,"turn",[]);
    let scale=clip.get(v,a.source,"scale",[]);
    let near=clip.get(prev,a.dest,"rot",[]);
    return rt.Channel{pair:a.pair,position:motion.xyz(pos,0),moved:length(pos)>0,rotation:motion.xyz(rot,0),
        rotated:length(rot)>0,turn:motion.turn(turn),turned:length(turn)>0,scale:motion.xyz(scale,0),
        scaled:length(scale)==3,near:motion.xyz(near,0),prior:length(near)>0};
}
fn output(a:Link,q:rt.Channel,p:rt.Pose,values:List<clip.Value>)->List<clip.Value> {
    var out:Buffer<clip.Value>=Buffer.empty();
    if q.moved {out=out.push(clip.Value{part:a.dest,channel:"pos",v:clip.vector(p.position)});}
    if q.turned || q.rotated {out=out.push(clip.Value{part:a.dest,channel:"rot",v:clip.vector(p.rotation)});}
    let scale=if q.scaled {clip.vector(p.scale)} else {clip.get(values,a.source,"scale",[])};
    if length(scale)>0 {out=out.push(clip.Value{part:a.dest,channel:"scale",v:scale});}
    let show=clip.get(values,a.source,"show",[]);
    if length(show)>0 {out=out.push(clip.Value{part:a.dest,channel:"show",v:show});}
    return out.freeze();
}
pub fn convert(plan:Plan,values:List<clip.Value>,prior:List<clip.Value>)->Result<List<clip.Value>,String> {
    var ok:Bool=true;
    for v in values {
        if supported(v.channel) && mapped(plan.links,v.part) {
            ok=ok && motion.valid(v) && (v.channel!="turn" || rt.valid_turn(motion.turn(v.v)));
        }
    }
    if !ok {return Err("Invalid retarget channel or orientation");}
    let channels=plan.links.map(fn(a)=>channel(a,values,prior));
    let poses=rt.pose(channels,plan.alignment.matrix,plan.alignment.up,plan.travel);
    let empty=rt.Pose{position:r.zero(),rotation:r.zero(),scale:r.zero()};
    var result:Buffer<clip.Value>=Buffer.empty();
    var i:u32=0;
    for a in plan.links {
        let q=channels.at_or(i,channel(a,[],[]));
        for v in output(a,q,poses.at_or(i,empty),values) {result=result.push(v);}
        i=i+1;
    }
    return Ok(result.freeze());
}
fn at(plan:Plan,time:f64,prior:List<clip.Value>)->Result<List<clip.Value>,String> {
    if !is_finite(time) {return Err("Invalid retarget time");}
    let v=motion.sample(plan.source,rt.time(time,plan.source.clip.duration),true)?;
    return convert(plan,v,prior);
}
pub fn sample(plan:Plan,time:f64)->Result<List<clip.Value>,String> {return at(plan,time,[]);}

record Moment {time:f64,jump:Bool,}
record Frame {moment:Moment,values:List<clip.Value>,}
record Bake {clip:clip.Clip,frames:u32,}
fn edges(track:clip.Track,duration:f64)->Result<List<Moment>,String> {
    var prior:timing.Key=timing.key(-1f64,[]);
    var ok:Bool=true;
    var first:Bool=true;
    var rows:Buffer<Moment>=Buffer.empty();
    for k in track.keys {
        if k.at>=0f64 && k.at<=duration && ok {
            rows=rows.push(Moment{time:k.at,jump:false});
            if !first {
                let rotation=track.channel=="rot" && length(prior.value)==3 && length(k.value)==3;
                let edge=rt.edge(prior.at,k.at,prior.curve=="step",rotation,motion.xyz(prior.value,0),motion.xyz(k.value,0));
                ok=edge.valid;
                for t in edge.times {rows=rows.push(Moment{time:t,jump:edge.jump});}
            }
        }
        first=false;
        prior=k;
    }
    if !ok {return Err("Retarget rotation exceeds sample budget");}
    return Ok(rows.freeze());
}
fn unique(rows:List<Moment>)->List<Moment> {
    let order=events.order(rows.map(fn(v)=>v.time));
    var last:Moment=Moment{time:-1f64,jump:false};
    var out:Buffer<Moment>=Buffer.empty();
    for i in order {
        let v=rows.at_or(i,last);
        if v.time!=last.time {
            if last.time>=0f64 {out=out.push(last);}
            last=v;
        } else {last=Moment{..v,jump:last.jump || v.jump};}
    }
    return out.push(last).freeze();
}
fn schedule(p:Plan,fps:f64)->Result<List<Moment>,String> {
    let duration=p.source.clip.duration;
    let base=rt.clock(duration,fps);
    if !base.valid {return Err("Invalid retarget bake rate or duration");}
    var rows:List<Moment>=base.times.map(fn(t)=>Moment{time:t,jump:false});
    var ok:Bool=true;
    for t in p.source.clip.tracks {
        if mapped(p.links,t.part) && supported(t.channel) && ok {
            let edge=edges(t,duration);
            rows=unique(rows.concat(edge.fold(fn(a)=>a,fn(e)=>[])));
            ok=edge.fold(fn(a)=>true,fn(e)=>false) && length(rows)<=8192;
        }
    }
    if !ok || !rt.key_budget(f64_from_u32(length(rows)),f64_from_u32(length(p.links))) {return Err("Retarget bake exceeds budget");}
    return Ok(rows);
}
fn keys(frames:List<Frame>,v:clip.Value)->clip.Track {
    var rows:Buffer<timing.Key>=Buffer.empty();
    var same:Bool=true;
    for f in frames {
        let item=clip.get(f.values,v.part,v.channel,[]);
        if length(item)>0 {
            let curve=if f.moment.jump || v.channel=="show" {"step"} else {"linear"};
            rows=rows.push(timing.Key{at:f.moment.time,value:item,curve:curve,bezier:[]});
            same=same && item==v.v;
        }
    }
    let all=rows.freeze();
    return clip.Track{part:v.part,channel:v.channel,keys:if same {all.take(1)} else {all}};
}
pub fn bake(p:Plan,fps:f64)->Result<Bake,String> {
    let times=schedule(p,fps)?;
    var frames:Buffer<Frame>=Buffer.empty();
    var prior:List<clip.Value>=[];
    var names:List<clip.Value>=[];
    var ok:Bool=true;
    for t in times {
        if ok {
            let q=at(p,t.time,prior);
            ok=q.fold(fn(x)=>true,fn(e)=>false);
            let values=q.fold(fn(x)=>x,fn(e)=>[]);
            for v in values {
                if length(clip.get(names,v.part,v.channel,[]))==0 {names=names.concat([v]);}
                if v.channel=="rot" {prior=clip.put(prior,v);}
            }
            frames=frames.push(Frame{moment:t,values:values});
        }
    }
    if !ok {return Err("Invalid retarget pose during bake");}
    let all=frames.freeze();
    let c=p.source.clip;
    let tracks=names.map(fn(v)=>keys(all,v));
    let baked=clip.Clip{..clip.clip(c.id,c.duration,c.loop,tracks),fps:fps,cues:c.cues,events:c.events};
    return Ok(Bake{clip:baked,frames:length(all)});
}

// D.inspectPoses reads transformed rest points before visual-only skin
// corrections. Both solves are immutable and leave the live palettes alone.
record Marker {role:u32,point:r.Point,}
record Landmarks {time:f64,source:List<Marker>,dest:List<Marker>,}
fn measure(rig:profile.Rig,parts:List<play.Part>,values:List<clip.Value>)->Result<List<Marker>,String> {
    let locals=parts.map_indexed(fn(i)=>fn(p)=>play.local(p,values,i));
    let resolved=play.resolve(locals)?;
    let bodies=locals.map(fn(a)=>a.body);
    let fallback=play.fallbackBody();
    var markers:Buffer<Marker>=Buffer.empty();
    var i:u32=0;
    var ok:Bool=true;
    for role in rig.rest.roles {
        if role.present {
            let j=rig.parts.at_or(i,length(parts));
            ok=ok && j<length(parts);
            let q=play.shape(bodies.at_or(j,fallback),role.point);
            markers=markers.push(Marker{role:i,point:r.place(resolved.frames.at_or(j,skin.identity()),q)});
        }
        i=i+1;
    }
    if !ok {return Err("Puppet is missing a retarget part");}
    return Ok(markers.freeze());
}
pub fn landmarks(plan:Plan,time:f64,from:List<play.Part>,to:List<play.Part>)->Result<Landmarks,String> {
    if !is_finite(time) {return Err("Invalid retarget time");}
    let t=rt.time(time,plan.source.clip.duration);
    let a=motion.sample(plan.source,t,true)?;
    let b=convert(plan,a,[])?;
    let source=measure(plan.from,from,a)?;
    let dest=measure(plan.to,to,b)?;
    return Ok(Landmarks{time:t,source:source,dest:dest});
}
