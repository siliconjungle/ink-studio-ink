module Studio.AnimationPlayback;

import "animation_clip.ink" as clip;
import "animation_motion_layers.ink" as motion;
import "animation_curve_proxy.ink" as proxy;
import "animation_skin.ink" as skin;
import "animation_skin_groups.ink" as groups;
import "animation_skin_pose.ink" as live;
import "animation_skin_layers.ink" as layers;
import "animation_curve_binding.ink" as curves;
import "animation_spine_pose.ink" as packed;
import "animation_puppet.ink" as puppet;
import "animation_deform.ink" as deform;
import "deform_splats.ink" as d;
import "geometry_math.ink" as m;
import "rig.ink" as r;

record Part {skin:skin.Skin,group:groups.Part,form:deform.Body,}
record Body {form:deform.Body,channels:puppet.Channels,shapes:puppet.Shapes,}
record Local {part:groups.Part,body:Body,}
record Pose {palette:packed.Rig,rotations:List<r.Matrix>,}
record Curve {binding:curves.Binding,weights:List<curves.Influence>,autoClosed:Bool,active:List<Bool>,}
record Rig {
    parts:List<Part>,first:List<u32>,surface:curves.Surface,bindings:List<Curve>,proxies:List<proxy.Proxy>,editor:layers.Editor,time:f64,
}
record Frame {rig:Rig,draw:layers.Frame,play:clip.Play,pose:Pose,}
pub fn part(world:d.World,ids:List<u32>,o:skin.Options,parent:u32,pivot:Option<r.Point>,side:Option<r.Point>)->Result<Part,String> {
    if length(ids)==0 {return Err("A puppet part needs selected splats");}
    let s=skin.skin(world,ids,o)?;
    let axis=m.unit(o.axis);
    let positions=ids.map(fn(i)=>d.read(world.data,i*16));
    let profile=puppet.profile(puppet.blank(),positions,axis,f64_from_u32(length(ids)));
    let center=pivot.fold(fn(p)=>p,fn(unit)=>profile.center);
    let body=puppet.rest(profile,center,axis);
    return Ok(Part{skin:s,group:groups.part(s.layout,parent,center),form:deform.bodyRest(body.base,axis,side,body.height)});
}
pub fn create(world:d.World,parts:List<Part>,react:Bool)->Result<Rig,String> {
    let order=groups.ordered(parts.map(fn(a)=>a.group))?;
    if length(order)==0 {return Err("Expected puppet parts");}
    let g=skin.groups(parts.map(fn(a)=>a.skin),wrapping_shr(length(world.data),4))?;
    let state=live.bind(world,g.selection,skin.palette(g.count),react)?;
    let surface=curves.Surface{state:state,clips:[],stations:[],normals:[],timing:[],pattern:[],rest:[]};
    return Ok(Rig{parts:parts,first:g.first,surface:surface,bindings:[],proxies:[],editor:layers.empty(g.count),time:0f64});
}
fn scalar(values:List<clip.Value>,i:u32,name:String,fallback:f64)->f64 {
    return clip.get(values,i,name,[]).at_or(0,fallback);
}
fn vector(v:List<f64>,fallback:f64)->r.Point {
    return r.point(v.at_or(0,fallback),v.at_or(1,fallback),v.at_or(2,fallback));
}
fn joint(old:puppet.Joint,values:List<clip.Value>,i:u32)->puppet.Joint {
    let rot=clip.get(values,i,"rot",[]);
    let pos=clip.get(values,i,"pos",[]);
    let scale=clip.get(values,i,"scale",[]);
    let turn=clip.get(values,i,"turn",[]);
    let size=vector(scale,if length(scale)==1 {scale.at_or(0,1f64)} else {1f64});
    return puppet.Joint{..old,rot:vector(rot,0f64),pos:vector(pos,0f64),scale:size,
        turned:length(turn)==9,turn:if length(turn)==9 {motion.turn(turn)} else {r.identity()},
        rotate:length(rot)>0,moved:length(pos)>0,scaled:length(scale)>0};
}
fn channels(values:List<clip.Value>,i:u32)->puppet.Channels {
    let bend=clip.get(values,i,"bend",[]);
    return puppet.Channels{stretch:scalar(values,i,"stretch",1f64),waist:scalar(values,i,"waist",0f64),
        bx:bend.at_or(0,0f64),bz:bend.at_or(1,0f64),inflate:scalar(values,i,"inflate",0f64),
        taper:scalar(values,i,"taper",0f64),arc:scalar(values,i,"arc",0f64),twist:scalar(values,i,"twist",0f64),fold:0f64};
}
fn local(p:Part,values:List<clip.Value>,i:u32)->Local {
    let c=channels(values,i);
    let shape=puppet.channels(c,p.form.height);
    let a=groups.Part{..p.group,joint:joint(p.group.joint,values,i),shape:shape.body || shape.morph,
        visible:scalar(values,i,"show",1f64)!=0f64};
    return Local{part:a,body:Body{form:p.form,channels:c,shapes:shape}};
}
fn shape(p:Body,point:r.Point)->r.Point {
    let c=p.channels;
    let f=p.form;
    let q=if p.shapes.body {deform.body(f.axes,f.base,point,f.height,c.waist,c.stretch,c.bx,c.bz)} else {point};
    if p.shapes.morph {return deform.morph(f.axes,f.base,q,f.height,c.inflate,c.taper,c.arc,p.shapes.radians);}
    return q;
}
fn fallbackBody()->Body {
    let form=deform.bodyRest(r.zero(),r.point(0f64,1f64,0f64),None,1f64);
    let c=channels([],0);
    return Body{form:form,channels:c,shapes:puppet.channels(c,1f64)};
}
fn resolve(locals:List<Local>)->Result<groups.Pose,String> {
    let bodies=locals.map(fn(v)=>v.body);
    let fallback=fallbackBody();
    return groups.pose(locals.map(fn(v)=>v.part),fn(q)=>shape(bodies.at_or(q.part,fallback),q.point));
}
pub fn solve(parts:List<Part>,values:List<clip.Value>)->Result<Pose,String> {
    let locals=parts.map_indexed(fn(i)=>fn(p)=>local(p,values,i));
    let resolved=resolve(locals)?;
    let rotations=locals.map(fn(v)=>puppet.relative(v.part.joint).rotation);
    return Ok(Pose{palette:resolved.palette,rotations:rotations});
}
record Batch {surface:curves.Surface,bindings:List<Curve>,proxies:List<proxy.Proxy>,}
record Driven {pose:curves.ResultPose,points:List<r.Point>,}
fn drive(v:curves.Surface,a:Curve)->Result<Driven,String> {
    let k=curves.bones(a.binding.rest,a.weights,a.autoClosed,v.state.bones)?;
    let q=curves.pose(v,a.binding,k,a.active,false)?;
    return Ok(Driven{pose:q,points:k.points});
}
fn applyCurves(surface:curves.Surface,bindings:List<Curve>,proxies:List<proxy.Proxy>)->Result<Batch,String> {
    var v:curves.Surface=surface;
    var next:Buffer<Curve>=Buffer.empty();
    var paths:Buffer<List<r.Point>>=Buffer.empty();
    var error:String="";
    for a in bindings {
        let result=drive(v,a);
        if error=="" {error=result.fold(fn(q)=>"",fn(e)=>e);}
        let q=result.fold(fn(value)=>value.pose,fn(e)=>curves.ResultPose{surface:v,binding:a.binding});
        if length(proxies)>0 {paths=paths.push(result.fold(fn(value)=>value.points,fn(e)=>[]));}
        v=q.surface;
        next=next.push(Curve{..a,binding:q.binding});
    }
    if error!="" {return Err(error);}
    let updated=next.freeze();
    let coarse=proxy.pose(v,proxies,paths.freeze())?;
    return Ok(Batch{surface:coarse.surface,bindings:updated,proxies:coarse.proxies});
}
// Also accepts a palette from animation_spine_pose.drive. Curves read
// the post-flinch bones before correction slots are allocated for drawing.
pub fn frame(rig:Rig,play:clip.Play,pose:Pose,time:f64,dt:f64,owned:List<Bool>)->Result<Frame,String> {
    let s=rig.surface.state;
    let next=live.advance(s,live.clock(s,time,dt),dt,pose.palette,owned)?;
    let batch=applyCurves(curves.Surface{..rig.surface,state:next},rig.bindings,rig.proxies)?;
    let draw=layers.frame(rig.editor,batch.surface.state,pose.rotations)?;
    let current=Rig{..rig,surface:batch.surface,bindings:batch.bindings,proxies:batch.proxies,time:play.age};
    return Ok(Frame{rig:current,draw:draw,play:play,pose:pose});
}
pub fn update(rig:Rig,c:clip.Clip,time:f64,dt:f64,owned:List<Bool>)->Result<Frame,String> {
    let clock=live.clock(rig.surface.state,time,dt);
    let play=clip.play(c,rig.time,clock.time);
    let pose=solve(rig.parts,play.values)?;
    return frame(rig,play,pose,time,dt,owned);
}

// Replacing or clearing a stack dirties both the previous and new
// ranges. The retained world itself always contains the original tags.
pub fn setLayers(rig:Rig,assets:List<layers.Layer>,owned:List<Bool>)->Result<Rig,String> {
    let s=rig.surface.state;
    let next=layers.set(s,assets,owned)?;
    var rows:Buffer<u32>=buffer(s.rows);
    var ok:Bool=true;
    for a in rig.editor.targets {
        let id=a.rest.id;
        ok=ok && layers.editable(s,id,owned) && layers.rest(s.world.data,id)==a.rest;
        rows=rows.set(wrapping_shr(id,9),1);
    }
    if !ok {return Err("Restore detached splats before changing layers");}
    for a in next.targets {rows=rows.set(wrapping_shr(a.rest.id,9),1);}
    let state=live.Live{..s,rows:rows.freeze()};
    return Ok(Rig{..rig,editor:next,surface:curves.Surface{..rig.surface,state:state}});
}

// The puppet's hit-stop clock advances the shot and timed overrides
// together. Each override samples its own source time, bypassing cue retiming.
pub fn updateShot(rig:Rig,source:motion.Source,stack:motion.Stack,time:f64,dt:f64,owned:List<Bool>)->Result<Frame,String> {
    let age=live.clock(rig.surface.state,time,dt).time;
    let c=source.clip;
    let at=clip.time(c,age);
    let base=motion.sample(source,at,true)?;
    let values=motion.apply(stack,base,at)?;
    let play=clip.Play{age:age,time:at,values:values,passed:clip.passed(c,clip.time(c,rig.time),at),
        events:clip.eventsBetween(c,rig.time,age,1f64)};
    let pose=solve(rig.parts,values)?;
    return frame(rig,play,pose,time,dt,owned);
}
