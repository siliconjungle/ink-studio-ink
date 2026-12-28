module Studio.LiveSurfaceStage;
import "geometry_live_surface.ink" as live;
import "rig.ink" as r;

// Slate render/inkling.js select, capture, upload, refresh and draw.
// The caller supplies a stable site ID, resident slot order, and a lazy
// sculpt callback. One stage is shared by all cameras and reflection passes.
record Pose {origin:r.Point,yaw:f64,height:f64,biting:Bool,flying:Bool,}
record Scene {site:u32,revision:u32,visible:Bool,actors:List<Pose>,}
record Skin {
    tape:List<live.Brush>,eyes:List<f32>,glances:List<f32>,
    teeth:live.Packet,strokes:live.Packet,
}
record Snapshot {pose:Pose,eyes:List<f32>,glances:List<f32>,teeth:live.Packet,strokes:live.Packet,}
record Resident {snapshot:Snapshot,body:live.Packet,}
record Stage {
    stream:live.Stream,site:u32,revision:Option<u32>,
    pending:List<Snapshot>,front:List<Resident>,
}
// A new upload replaces the slot. Zero written means clear without a
// buffer write. Draw packets address that store by slot and ink mode.
record Draw {slot:u32,mode:u32,written:u32,origin:r.Point,yaw:f64,height:f64,eyes:List<f32>,glances:List<f32>,}
record Frame {next:Stage,uploads:List<Resident>,draws:List<Draw>,}

pub fn idle()->Pose {
    return Pose{origin:r.zero(),yaw:0f64,height:0f64,biting:false,flying:false};
}
pub fn flight(origin:r.Point,yaw:f64,s:f64,c:f64,shift:f64)->Pose {
    let p=r.add(origin,r.point(s*shift,0f64,c*shift));
    return Pose{..idle(),origin:p,yaw:yaw,flying:true};
}
pub fn emptySkin()->Skin {
    return Skin{tape:[],eyes:[],glances:[],teeth:live.emptyPacket(),strokes:live.emptyPacket()};
}
pub fn stage(stream:live.Stream)->Stage {
    return Stage{stream:stream,site:0,revision:None,pending:[],front:[]};
}
pub fn finish(s:Stage,result:Result<List<live.Packet>,String>)->Stage {
    return Stage{..s,stream:live.complete(s.stream,result)};
}
fn active(scene:Scene)->Bool {
    let lead=scene.actors.at_or(0,idle());
    if lead.biting||lead.flying {return true;}
    var up:Bool=false;
    for p in scene.actors {up=up||p.height>0.052f64;}
    return up;
}
fn capture(p:Pose,i:u32,sculpt:fn(u32)->Skin)->Skin {
    if p.height<=0.052f64&&!p.biting&&!p.flying {return emptySkin();}
    return sculpt(i);
}
// write() transfers only the live prefixes of capacity-sized buffers.
// Mesher packets are already compact, so leave their lists shared.
fn written(p:live.Packet)->live.Packet {
    if p.written==0 {return live.emptyPacket();}
    if length(p.vertices)==6*p.count&&length(p.indices)==p.written {return p;}
    return live.Packet{..p,vertices:p.vertices.take(6*p.count),indices:p.indices.take(p.written)};
}
fn snapshot(p:Pose,i:u32,a:Skin)->Snapshot {
    return Snapshot{pose:p,eyes:a.eyes,glances:a.glances,
        teeth:if i==0 {written(a.teeth)} else {live.emptyPacket()},
        strokes:if i==0 {written(a.strokes)} else {live.emptyPacket()}};
}
fn publish(poses:List<Snapshot>,packets:List<live.Packet>)->List<Resident> {
    return poses.map_indexed(fn(i)=>fn(p)=>Resident{snapshot:p,body:written(packets.at_or(i,live.emptyPacket()))});
}
fn commands(front:List<Resident>,scene:Scene)->List<Draw> {
    var out:Buffer<Draw>=Buffer.empty();
    var i:u32=0;
    for a in front {
        let actor=scene.actors.at_or(i,idle());
        let old=a.snapshot.pose;
        let ended=(old.biting&&!actor.biting)||(old.flying&&!actor.flying);
        let ordinary=a.body.written>0&&actor.height>0.052f64&&!actor.biting&&!actor.flying;
        if scene.visible&&!ended&&(old.biting||old.flying||ordinary) {
            // Walking follows the live transform. A projectile must instead
            // carry the exact launch transform that generated its surface.
            let base=if old.flying {old} else {actor};
            let body=Draw{slot:i,mode:1,written:a.body.written,origin:base.origin,yaw:base.yaw,
                height:if old.biting||old.flying {1f64} else {actor.height},eyes:a.snapshot.eyes,glances:a.snapshot.glances};
            if !old.biting&&a.body.written>0 {out=out.push(body);}
            if a.snapshot.teeth.written>0 {out=out.push(Draw{..body,mode:3,written:a.snapshot.teeth.written});}
            if a.snapshot.strokes.written>0 {out=out.push(Draw{..body,mode:4,written:a.snapshot.strokes.written});}
        }
        i=i+1;
    }
    return out.freeze();
}
fn frame(s:Stage,scene:Scene,uploads:List<Resident>)->Frame {
    return Frame{next:s,uploads:uploads,draws:commands(s.front,scene)};
}
fn direct(s:Stage,scene:Scene,poses:List<Snapshot>,packets:List<live.Packet>)->Frame {
    let front=publish(poses,packets);
    return frame(Stage{..s,revision:Some(scene.revision),pending:[],front:front},scene,front);
}
pub fn present(previous:Stage,scene:Scene,sculpt:fn(u32)->Skin)->Result<Frame,String> {
    // Keep the worker alive across select, but invalidate even a ready
    // response from the previous visit (including A -> B -> A).
    let s=if previous.site==scene.site {previous} else {Stage{..stage(previous.stream),site:scene.site}};
    if length(scene.actors)>length(s.stream.grids) {return Err("Live surface slot budget exhausted");}
    let same=s.revision.fold(fn(n)=>n==scene.revision,fn(unit)=>false);
    if !scene.visible||same||!active(scene)||s.stream.busy {return Ok(frame(s,scene,[]));}
    let skins=scene.actors.map_indexed(fn(i)=>fn(p)=>capture(p,i,sculpt));
    let poses=scene.actors.map_indexed(fn(i)=>fn(p)=>snapshot(p,i,skins.at_or(i,emptySkin())));
    let tapes=skins.map(fn(a)=>a.tape);
    if !s.stream.active {
        return live.batch(s.stream.grids,tapes).fold(
            fn(packets)=>Ok(direct(s,scene,poses,packets)),fn(e)=>Err(e));
    }
    let uploads=if s.stream.ready {publish(s.pending,s.stream.packets)} else {[]};
    let front=if length(uploads)>0 {uploads} else {s.front};
    let next=Stage{..s,revision:Some(scene.revision),pending:poses,front:front,stream:live.submit(s.stream,tapes)};
    return Ok(frame(next,scene,uploads));
}
