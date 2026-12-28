module Studio.AnimationMotionLayers;
import "animation_clock.ink" as clocks;
import "animation_clip.ink" as clip;
import "animation_expression.ink" as expr;
import "animation_layers.ink" as mixer;
import "animation_timing.ink" as timing;
import "animation_events.ink" as events;
import "geometry_math.ink" as m;
import "rig.ink" as r;

// KIT.anim.clip program tracks. Key and expression tracks address
// distinct channels; a program replaces the same keyed channel.
record Track {part:u32,channel:String,program:expr.Program,}
record Source {clip:clip.Clip,programs:List<Track>,}
pub fn source(c:clip.Clip)->Source {return Source{clip:c,programs:[]};}
fn plain(s:Source,t:f64)->Result<List<clip.Value>,String> {
    var values:List<clip.Value>=clip.read(s.clip.tracks,t);
    var error:String="";
    for tr in s.programs {
        let result=expr.sample(tr.program,t,s.clip.duration);
        if error=="" {error=result.fold(fn(v)=>"",fn(e)=>e);}
        let value=result.fold(fn(v)=>v,fn(e)=>[]);
        values=clip.put(values,clip.Value{part:tr.part,channel:tr.channel,v:value});
    }
    if error!="" {return Err(error);}
    return Ok(values);
}
pub fn sample(s:Source,time:f64,sourceTime:Bool)->Result<List<clip.Value>,String> {
    let c=s.clip;
    if length(s.programs)==0 {return Ok(clip.sampleAt(c,time,sourceTime,false));}
    let t=if sourceTime {m.clamp(time,0f64,c.duration)} else {clip.time(c,time)};
    let base=plain(s,t)?;
    var values:List<clip.Value>=clip.layers(c,base,t,"base");
    var error:String="";
    for f in c.follow {
        if f.weight!=0f64 {
            let result=plain(s,timing.wrap(t-f.lagFrames/c.fps,c.duration,c.loop));
            if error=="" {error=result.fold(fn(v)=>"",fn(e)=>e);}
            values=clip.follow(base,result.fold(fn(v)=>v,fn(e)=>[]),values,f);
        }
    }
    if error!="" {return Err(error);}
    return Ok(clip.layers(c,values,t,"corrective"));
}
record Layer {
    id:String,source:Source,interval:mixer.Interval,enabled:Bool,parts:Option<List<u32>>,weight:List<timing.Key>,
    clock:Option<clocks.Spec>,compiled:Option<clocks.Clock>,
}
record Stack {duration:f64,layers:List<Layer>,}
record Status {id:String,order:u32,weight:f64,sourceTime:Option<f64>,}
pub fn layer(id:String,s:Source,duration:f64)->Layer {
    let interval=mixer.Interval{start:0f64,stop:duration,first:0f64,last:s.clip.duration,speed:1f64,auto:true,loop:false};
    return Layer{clock:None,compiled:None,id:id,source:s,interval:interval,enabled:true,parts:None,weight:[timing.key(0f64,[1f64])]};
}
fn normalize(a:Layer)->List<timing.Key> {
    if length(a.weight)==1 {return a.weight;}
    let order=events.order(a.weight.map(fn(k)=>k.at));
    return order.map(fn(i)=>a.weight.at_or(i,timing.key(0f64,[])));
}
fn easing(k:timing.Key)->Bool {
    let known=events.easing(k.curve);
    if length(k.bezier)==0 {return known;}
    return k.curve=="bezier" && length(k.bezier)==4 && foldl(k.bezier,true,fn(v)=>fn(ok)=>ok && v>=0f64 && v<=1f64);
}
fn validWeights(a:Layer)->Bool {
    let count=length(a.weight);
    var ok:Bool=count>0 && count<=512;
    var previous:f64= -1f64;
    for k in a.weight {
        let w=k.value.at_or(0,-1f64);
        let inside=k.at>=a.interval.start && k.at<=a.interval.stop && k.at>previous;
        ok=ok && easing(k) && (count==1 || inside) && length(k.value)==1 && w>=0f64 && w<=1f64;
        previous=k.at;
    }
    return ok;
}
pub fn create(duration:f64,layers:List<Layer>)->Result<Stack,String> {
    if !is_finite(duration) || duration<=0f64 || length(layers)>64 {return Err("Invalid motion layer duration or count");}
    var ids:List<String>=[];
    var rows:Buffer<Layer>=Buffer.empty();
    var ok:Bool=true;
    for a in layers {
        let row=Layer{..a,weight:normalize(a)};
        ok=ok && events.identifier(a.id) && foldl(ids,true,fn(id)=>fn(unique)=>unique && a.id!=id) &&
            is_finite(a.source.clip.duration) && mixer.valid(a.interval,duration,a.source.clip.duration) && validWeights(row);
        ids=buffer(ids).push(a.id).freeze();
        let program:Option<clocks.Clock>=if ok {a.clock.fold(fn(spec)=>clocks.fit(spec,a.interval).fold(fn(c)=>Some(c),fn(e)=>None),fn(unit)=>None)} else {None};
        ok=ok && (a.clock==None || program!=None);
        rows=rows.push(Layer{..row,compiled:program});
    }
    if !ok {return Err("Duplicate or invalid motion layer");}
    return Ok(Stack{duration:duration,layers:rows.freeze()});
}
pub fn edit(s:Stack,id:String,patch:Layer)->Result<Stack,String> {
    if !foldl(s.layers,false,fn(a)=>fn(found)=>found || a.id==id) {return Err("Unknown motion layer");}
    return create(s.duration,s.layers.map(fn(a)=>if a.id==id {Layer{..patch,id:id}} else {a}));
}
pub fn arrange(s:Stack,order:List<String>)->Result<Stack,String> {
    if length(order)!=length(s.layers) {return Err("Supply every motion layer once");}
    var rows:Buffer<Layer>=Buffer.empty();
    for id in order {for a in s.layers {if a.id==id {rows=rows.push(a);}}}
    if rows.len()!=length(order) {return Err("Unknown motion layer");}
    return create(s.duration,rows.freeze());
}
fn status(a:Layer,i:u32,t:f64,enabled:Bool)->Status {
    let active=mixer.active(a.interval,t,enabled && a.enabled);
    let w=if active {timing.keys(a.weight,t,[1f64]).at_or(0,0f64)} else {0f64};
    return Status{id:a.id,order:i,weight:r.sat(w),sourceTime:if active {Some(a.compiled.fold(fn(c)=>clocks.seconds(clocks.sample(c,clocks.read(t)).value),fn(unit)=>mixer.source_time(a.interval,t)))} else {None}};
}
pub fn at(s:Stack,time:f64,enabled:Bool)->Result<List<Status>,String> {
    if !is_finite(time) {return Err("Motion layer time must be finite");}
    return Ok(s.layers.map_indexed(fn(i)=>fn(a)=>status(a,i,time,enabled)));
}
fn xyz(a:List<f64>,i:u32)->r.Point {return r.point(a.at_or(i,0f64),a.at_or(i+1,0f64),a.at_or(i+2,0f64));}
pub fn turn(a:List<f64>)->r.Matrix {return r.axes(xyz(a,0),xyz(a,3),xyz(a,6));}
fn rotation(values:List<clip.Value>,id:u32)->mixer.Rotation {
    let rot=clip.get(values,id,"rot",[]);
    let matrix=clip.get(values,id,"turn",[]);
    return mixer.Rotation{angles:xyz(rot,0),useAngles:length(rot)>0,turn:turn(matrix),useTurn:length(matrix)>0,single:false};
}
fn valid(v:clip.Value)->Bool {
    let n=length(v.v);
    let ch=v.channel;
    let size:u32=if ch=="turn" {9} else {if ch=="show" {1} else {3}};
    return (n==size || (ch=="scale" && n==1)) && foldl(v.v,true,fn(x)=>fn(ok)=>ok && is_finite(x));
}
fn orient(dst:List<clip.Value>,src:List<clip.Value>,id:u32,w:f64)->Result<List<clip.Value>,String> {
    let a=rotation(dst,id);
    let b=rotation(src,id);
    let out=dst.filter(fn(v)=>v.part!=id || (v.channel!="rot" && v.channel!="turn"));
    if w==1f64 {
        var result:List<clip.Value>=out;
        for item in src {
            if item.part==id && (item.channel=="rot" || item.channel=="turn") {result=clip.put(result,item);}
        }
        return Ok(result);
    }
    let value=mixer.rotation(a,b,w);
    if !value.valid {return Err("Invalid orientation for motion blend");}
    return Ok(clip.put(out,clip.Value{part:id,channel:"rot",v:clip.vector(value.angles)}));
}
fn scale(v:List<f64>)->r.Point {
    let a=v.at_or(0,1f64);
    return r.point(a,v.at_or(1,a),v.at_or(2,a));
}
fn interpolate(old:List<f64>,v:clip.Value,w:f64)->List<f64> {
    if w==1f64 || v.channel=="show" {return v.v;}
    if v.channel=="pos" {return clip.vector(mixer.position(xyz(old,0),xyz(v.v,0),w));}
    if length(old)<=1 && length(v.v)==1 {return [mixer.scalar(old.at_or(0,1f64),v.v.at_or(0,1f64),w)];}
    return clip.vector(mixer.position(scale(old),scale(v.v),w));
}
fn include(mask:Option<List<u32>>,id:u32)->Bool {
    return mask.fold(fn(parts)=>foldl(parts,false,fn(i)=>fn(hit)=>hit || i==id),fn(unit)=>true);
}
fn supported(name:String,w:f64)->Bool {
    return name=="pos" || name=="scale" || name=="turn" || name=="rot" || (name=="show" && mixer.visible(w));
}
pub fn mix(dst:List<clip.Value>,src:List<clip.Value>,mask:Option<List<u32>>,w:f64)->Result<List<clip.Value>,String> {
    let rows=src.filter(fn(v)=>include(mask,v.part) && supported(v.channel,w));
    if !foldl(rows,true,fn(v)=>fn(ok)=>ok && valid(v)) {return Err("Invalid override channel");}
    var out:List<clip.Value>=dst;
    var ok:Bool=true;
    for v in rows {
        if v.channel=="rot" || v.channel=="turn" {
            if v.channel=="rot" || length(clip.get(rows,v.part,"rot",[]))==0 {
                let result=orient(out,rows,v.part,w);
                ok=ok && result.fold(fn(a)=>true,fn(e)=>false);
                out=result.fold(fn(a)=>a,fn(e)=>[]);
            }
        } else {
            let old=clip.get(dst,v.part,v.channel,[]);
            out=clip.put(out,clip.Value{..v,v:interpolate(old,v,w)});
        }
    }
    if !ok {return Err("Singular or mirrored orientation");}
    return Ok(out);
}
fn applyOne(dst:List<clip.Value>,a:Layer,t:f64)->Result<List<clip.Value>,String> {
    let info=status(a,0,t,true);
    if info.weight==0f64 {return Ok(dst);}
    let values=sample(a.source,info.sourceTime.fold(fn(v)=>v,fn(unit)=>0f64),true)?;
    return mix(dst,values,a.parts,info.weight);
}
pub fn apply(s:Stack,base:List<clip.Value>,time:f64)->Result<List<clip.Value>,String> {
    if !is_finite(time) {return Err("Motion layer time must be finite");}
    var result:Result<List<clip.Value>,String>=Ok(base);
    for a in s.layers {result=result.fold(fn(v)=>applyOne(v,a,time),fn(e)=>Err(e));}
    return result;
}

// An authored stack keeps source references and local masks separate from
// resolved native layers, so edits can clear a mask back to the rig scope.
record LibraryEntry {id:String,source:Source,}
record Spec {
    id:String,label:String,clipId:String,parts:Option<List<u32>>,start:f64,end:f64,first:f64,last:Option<f64>,
    speed:Option<f64>,loop:Bool,enabled:Bool,weight:f64,curve:Option<List<timing.Key>>,clock:Option<clocks.Spec>,
}
record Project {sources:List<LibraryEntry>,parts:Option<List<u32>>,layers:List<Spec>,native:Stack,}
pub fn spec(id:String,clipId:String,duration:f64)->Spec {
    return Spec{id:id,label:id,clipId:clipId,parts:None,start:0f64,end:duration,first:0f64,last:None,speed:None,
        loop:false,enabled:true,weight:1f64,curve:None,clock:None};
}
fn unique(ids:List<u32>)->List<u32> {
    var out:List<u32>=[];
    for id in ids {if !include(Some(out),id) {out=out.concat([id]);}}
    return out;
}
fn resolve(sources:List<LibraryEntry>,parts:Option<List<u32>>,s:Spec)->Result<Layer,String> {
    let found=sources.filter(fn(a)=>a.id==s.clipId);
    if length(found)!=1||!events.identifier(s.clipId)||!events.nonblank(s.label) {return Err("Invalid source or label");}
    let src=found.at_or(0,LibraryEntry{id:"",source:source(clip.clip("",1f64,false,[]))}).source;
    let mask:Option<List<u32>>=s.parts.fold(fn(ids)=>Some(unique(ids)),fn(unit)=>parts);
    if !mask.fold(fn(ids)=>foldl(ids,true,fn(i)=>fn(ok)=>ok&&include(parts,i)),fn(unit)=>true) {return Err("Part outside rig scope");}
    let last=s.last.fold(fn(v)=>v,fn(unit)=>src.clip.duration);
    let interval=mixer.Interval{start:s.start,stop:s.end,first:s.first,last:last,speed:s.speed.fold(fn(v)=>v,fn(unit)=>1f64),auto:s.speed==None,loop:s.loop};
    let weight=s.curve.fold(fn(v)=>v,fn(unit)=>[timing.key(s.start,[s.weight])]);
    if !foldl(weight,true,fn(k)=>fn(ok)=>ok&&k.at>=s.start&&k.at<=s.end) {return Err("Weight key outside layer interval");}
    return Ok(Layer{id:s.id,source:src,interval:interval,enabled:s.enabled,parts:mask,weight:weight,clock:s.clock,compiled:None});
}
pub fn project(duration:f64,sources:List<LibraryEntry>,specs:List<Spec>,parts:Option<List<u32>>)->Result<Project,String> {
    if length(specs)>64 {return Err("Too many motion layers");}
    let scope:Option<List<u32>>=parts.fold(fn(ids)=>Some(unique(ids)),fn(unit)=>None);
    var native:Buffer<Layer>=Buffer.empty();
    var error:String="";
    for s in specs {
        let item=resolve(sources,scope,s);
        if error=="" {error=item.fold(fn(v)=>"",fn(e)=>e);}
        let current=native;
        native=item.fold(fn(v)=>current.push(v),fn(e)=>current);
    }
    if error!="" {return Err(error);}
    let stack=create(duration,native.freeze())?;
    return Ok(Project{sources:sources,parts:scope,layers:specs,native:stack});
}
pub fn replace(p:Project,id:String,s:Spec)->Result<Project,String> {
    if !foldl(p.layers,false,fn(a)=>fn(hit)=>hit||a.id==id) {return Err("Unknown motion layer");}
    let next=p.layers.map(fn(a)=>if a.id==id {Spec{..s,id:id}} else {a});
    return project(p.native.duration,p.sources,next,p.parts);
}
pub fn reorder(p:Project,ids:List<String>)->Result<Project,String> {
    let stack=arrange(p.native,ids)?;
    let specs=ids.map(fn(id)=>p.layers.filter(fn(a)=>a.id==id).at_or(0,spec("","",0f64)));
    return Ok(Project{..p,layers:specs,native:stack});
}
