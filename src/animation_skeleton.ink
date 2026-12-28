module Studio.AnimationSkeleton;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_spine_pose.ink" as packed;
import "animation_puppet.ink" as puppet;
import "animation_motion.ink" as motion;
import "animation_bones.ink" as bones;
import "animation_rig.ink" as rig;

// KIT.rig. Slot zero is unowned. The brush sidecar can end before
// the splats do. Matrices and membership also accept spine.drive/settle.
record Group {name:String,indices:List<u32>,}
record Skeleton {names:List<String>,binding:packed.Binding,palette:packed.Rig,}
record Stage {data:List<f32>,brush:List<f32>,rows:List<u32>,}
record Live {skeleton:Skeleton,stage:Stage,}
record Joint {part:u32,parent:u32,origin:r.Point,}
// A Pose is an absolute, already pivoted matrix. Channels are local
// rotation and displacement about the declared rest joint.
record Pose {part:u32,transform:r.Transform,}
record Channel {part:u32,axes:r.Matrix,translation:r.Point,}
record Hierarchy {joints:List<Joint>,order:List<u32>,}
record Limb {upper:Pose,lower:Pose,knee:r.Point,tip:r.Point,clamped:Bool,}

pub fn range(name:String,first:u32,count:u32)->Group {
    let start:Buffer<u32>=Buffer.empty();
    let ids=repeat_until(count,start,fn(b)=>false,fn(i)=>fn(b)=>b.push(first+i));
    return Group{name:name,indices:ids.freeze()};
}
fn find(names:List<String>,name:String)->u32 {
    var i:u32=0;
    var found:u32=0;
    for key in names {
        if i>0 && key==name {found=i;}
        i=i+1;
    }
    return found;
}
pub fn part(s:Skeleton,name:String)->u32 {return find(s.names,name);}
fn groupLists(ids:List<u32>,size:u32)->packed.Binding {
    var counts:Buffer<u32>=buffer_fill(size-1,0);
    for id in ids {
        if id>0 {
            let old=counts.at_or(id-1,0);
            counts=counts.set(id-1,old+1);
        }
    }
    let blank:Buffer<List<u32>>=buffer_fill(size,[]);
    return packed.Binding{ids:ids,lists:packed.regroup(1,ids,blank.freeze(),counts.freeze())};
}
fn identity()->r.Transform {return r.Transform{axes:r.identity(),offset:r.zero()};}
fn build(names:List<String>,ids:List<u32>,palette:packed.Rig)->Skeleton {
    var mats:Buffer<f32>=buffer(palette.matrices);
    var dirty:Buffer<u32>=buffer(palette.dirty);
    var i:u32=0;
    for name in names {
        if i>=length(palette.dirty) {
            mats=mats.push(1.0).push(0.0).push(0.0).push(0.0).push(1.0).push(0.0);
            mats=mats.push(0.0).push(0.0).push(1.0).push(0.0).push(0.0).push(0.0);
            dirty=dirty.push(0);
        }
        i=i+1;
    }
    return Skeleton{names:names,binding:groupLists(ids,i),palette:packed.Rig{matrices:mats.freeze(),dirty:dirty.freeze()}};
}
// Traverse the splats once after all assignments. Later groups win.
pub fn bind(count:u32,groups:List<Group>)->Result<Skeleton,String> {
    var names:List<String>=["still"];
    var owners:Buffer<u32>=buffer_fill(count,0);
    var invalid:Bool=false;
    for group in groups {
        var id:u32=find(names,group.name);
        if id==0 {
            id=length(names);
            names=names.concat([group.name]);
        }
        for i in group.indices {
            if i>=count {invalid=true;} else {owners=owners.set(i,id);}
        }
    }
    if invalid {return Err("Invalid rig splat index");}
    if length(names)>65535 {return Err("Rig part budget exceeded");}
    return Ok(build(names,owners.freeze(),packed.Rig{matrices:[],dirty:[]}));
}
pub fn assign(s:Skeleton,id:u32,indices:List<u32>)->Result<Skeleton,String> {
    if id>=length(s.names) {return Err("Invalid rig part");}
    if length(indices.filter(fn(i)=>i>=length(s.binding.ids)))>0 {return Err("Invalid rig splat index");}
    var ids:Buffer<u32>=buffer(s.binding.ids);
    for i in indices {
        ids=ids.set(i,id);
    }
    let dirty=buffer(s.palette.dirty).set(id,1).freeze();
    return Ok(Skeleton{..s,binding:groupLists(ids.freeze(),length(s.names)),palette:packed.Rig{..s.palette,dirty:dirty}});
}
pub fn assignGroup(s:Skeleton,g:Group)->Result<Skeleton,String> {
    let old=part(s,g.name);
    if old!=0 {return assign(s,old,g.indices);}
    if length(s.names)>=65535 {return Err("Rig part budget exceeded");}
    let next=build(s.names.concat([g.name]),s.binding.ids,s.palette);
    return assign(next,length(s.names),g.indices);
}
pub fn transform(p:packed.Rig,id:u32)->r.Transform {
    let k=id*12;
    let a=packed.readPoint(p.matrices,k);
    let b=packed.readPoint(p.matrices,k+3);
    let c=packed.readPoint(p.matrices,k+6);
    return r.Transform{axes:r.axes(a,b,c),offset:packed.readPoint(p.matrices,k+9)};
}
pub fn at(s:Skeleton,id:u32,point:r.Point)->r.Point {return rig.at(transform(s.palette,id),point);}
pub fn box(s:Skeleton,base:List<f32>,id:u32,include:fn(u32)->Bool)->rig.Box {
    let ids=s.binding.lists.at_or(id,[]);
    return rig.extent(ids.filter(include).map(fn(i)=>packed.readPoint(base,16*i)));
}
// A limb pair, tail chain or complete IK frame writes one palette.
pub fn setMany(s:Skeleton,poses:List<Pose>)->Skeleton {
    var mats:Buffer<f32>=buffer(s.palette.matrices);
    var flags:Buffer<u32>=buffer(s.palette.dirty);
    for p in poses {
        if p.part!=0 && p.part<length(s.names) {
            mats=packed.write(mats,p.part,p.transform);
            flags=flags.set(p.part,1);
        }
    }
    return Skeleton{..s,palette:packed.Rig{matrices:mats.freeze(),dirty:flags.freeze()}};
}
pub fn set(s:Skeleton,p:Pose)->Skeleton {return setMany(s,[p]);}
fn posed(id:u32,t:r.Transform)->Pose {return Pose{part:id,transform:t};}
pub fn joint(id:u32,a:r.Matrix,origin:r.Point,position:r.Point)->Pose {
    return posed(id,rig.joint(a,origin,position));
}
pub fn child(parent:r.Transform,id:u32,local:r.Matrix,origin:r.Point,attachment:r.Point)->Pose {
    let frame=rig.child(parent,local,attachment);
    return joint(id,frame.axes,origin,frame.offset);
}
pub fn hierarchy(s:Skeleton,joints:List<Joint>)->Result<Hierarchy,String> {
    let count=length(s.names);
    let nil=Joint{part:0,parent:0,origin:r.zero()};
    var slots:Buffer<Joint>=buffer_fill(count,nil);
    var invalid:Bool=false;
    for j in joints {
        if j.part==0 || j.part>=count || j.parent>=count || slots.at_or(j.part,nil).part!=0 {invalid=true;}
        else {slots=slots.set(j.part,j);}
    }
    if invalid {return Err("Invalid joint");}
    let indexed=slots.freeze();
    let order=puppet.order(indexed.map(fn(j)=>if j.parent==0 {count} else {j.parent}));
    if length(order)!=count {return Err("Joint cycle");}
    return Ok(Hierarchy{joints:indexed,order:order});
}
// Write then reread binary32 for each parent, including translated sockets.
pub fn pose(s:Skeleton,h:Hierarchy,channels:List<Channel>)->Skeleton {
    let empty=Channel{part:0,axes:r.identity(),translation:r.zero()};
    var keys:Buffer<Channel>=buffer_fill(length(s.names),empty);
    for p in channels {if p.part<length(s.names) {keys=keys.set(p.part,p);}}
    var globals:Buffer<r.Transform>=buffer(s.names.map_indexed(fn(i)=>fn(name)=>transform(s.palette,i)));
    var mats:Buffer<f32>=buffer(s.palette.matrices);
    var flags:Buffer<u32>=buffer(s.palette.dirty);
    for id in h.order {
        let j=h.joints.at_or(id,Joint{part:0,parent:0,origin:r.zero()});
        if j.part!=0 && id<length(s.names) {
            let k=keys.at_or(id,empty);
            let parent=globals.at_or(j.parent,identity());
            let t=child(parent,id,k.axes,j.origin,r.add(j.origin,k.translation)).transform;
            mats=packed.write(mats,id,t);
            flags=flags.set(id,1);
            globals=globals.set(id,narrow(t));
        }
    }
    return Skeleton{..s,palette:packed.Rig{matrices:mats.freeze(),dirty:flags.freeze()}};
}
fn narrow(t:r.Transform)->r.Transform {
    return r.Transform{axes:r.axes(bones.rounded(t.axes.x),bones.rounded(t.axes.y),bones.rounded(t.axes.z)),offset:bones.rounded(t.offset)};
}
pub fn link(id:u32,from:r.Point,to:r.Point,start:r.Point,end:r.Point)->Pose {
    return joint(id,m.aim(m.unit(r.sub(to,from)),m.unit(r.sub(end,start))),from,start);
}
pub fn leg(a:u32,b:u32,restHip:r.Point,restKnee:r.Point,restTip:r.Point,hip:r.Point,
    foot:r.Point,upper:f64,lower:f64,pole:r.Point)->Limb {
    let limb=motion.ik2(hip,foot,upper,lower,pole);
    return Limb{upper:link(a,restHip,restKnee,hip,limb.mid),lower:link(b,restKnee,restTip,limb.mid,limb.tip),
        knee:limb.mid,tip:limb.tip,clamped:limb.clamped};
}

pub fn stage(data:List<f32>,brush:List<f32>)->Stage {
    let count=wrapping_shr(length(data),4);
    let rows:Buffer<u32>=buffer_fill(wrapping_shr(count+511,9),0);
    return Stage{data:data,brush:brush,rows:rows.freeze()};
}
record Writes {data:Buffer<f32>,brush:Buffer<f32>,rows:Buffer<u32>,}
fn move(w:Writes,base:Stage,i:u32,t:r.Transform)->Writes {
    let k=16*i;
    let a=bones.pose(bones.Row{center:packed.readPoint(base.data,k),low:packed.readPoint(base.data,k+4),
        high:packed.readPoint(base.data,k+8),primary:t,secondary:t,weight:0f64,flags:12f64},false,false);
    let data=packed.put(packed.put(packed.put(w.data,k,a.center),k+4,a.low),k+8,a.high);
    var brush:Buffer<f32>=w.brush;
    let j=6*i;
    if j+6<=length(base.brush) {
        brush=packed.put(brush,j,r.apply(t.axes,packed.readPoint(base.brush,j)));
        brush=packed.put(brush,j+3,r.apply(t.axes,packed.readPoint(base.brush,j+3)));
    }
    return Writes{data:data,brush:brush,rows:w.rows.set(wrapping_shr(i,9),1)};
}
// Reads from immutable rest storage. Leave live pigment, opacity, detached
// splats and rows held by another system intact.
pub fn apply(s:Skeleton,base:Stage,live:Stage,free:List<Bool>,physicsOwned:List<Bool>)->Result<Live,String> {
    let n=length(s.binding.ids);
    if wrapping_shr(length(base.data),4)!=n || length(live.data)!=length(base.data) ||
        length(live.brush)!=length(base.brush) || length(live.rows)<wrapping_shr(n+511,9) {return Err("Invalid rig stage");}
    if length(s.palette.dirty.filter(fn(d)=>d!=0))==0 {return Ok(Live{skeleton:s,stage:live});}
    var w:Writes=Writes{data:buffer(live.data),brush:buffer(live.brush),rows:buffer(live.rows)};
    var flags:Buffer<u32>=buffer(s.palette.dirty);
    var id:u32=0;
    for dirty in s.palette.dirty {
        if id!=0 && dirty!=0 {
            let t=transform(s.palette,id);
            for i in s.binding.lists.at_or(id,[]) {
                if !free.at_or(i,false) && !physicsOwned.at_or(i,false) {w=move(w,base,i,t);}
            }
            flags=flags.set(id,0);
        }
        id=id+1;
    }
    let done=Skeleton{..s,palette:packed.Rig{..s.palette,dirty:flags.freeze()}};
    return Ok(Live{skeleton:done,stage:Stage{data:w.data.freeze(),brush:w.brush.freeze(),rows:w.rows.freeze()}});
}

// kc-data.partMotion. Key easing belongs to the arrival key. Motion
// tracks run in author order, then the optional orientation and ZYX pose.
record Track {part:u32,action:String,axis:r.Point,amount:f64,period:f64,phase:f64,speed:f64,loop:f64,keys:List<m.Key>,}
record Override {part:u32,orientation:r.Matrix,rotation:r.Point,scale:f64,translation:r.Point,}
pub fn track(id:u32,action:String)->Track {
    return Track{part:id,action:action,axis:r.identity().y,amount:0.3f64,period:3f64,phase:0f64,speed:1f64,loop:1f64,keys:[]};
}
pub fn neutral(id:u32)->Override {
    return Override{part:id,orientation:r.identity(),rotation:r.zero(),scale:1f64,translation:r.zero()};
}
fn wave(k:Track,t:f64)->f64 {
    if length(k.keys)>0 {
        let first=k.keys.at_or(0,m.Key{time:0f64,value:0f64,curve:""});
        let tail=repeat_until(length(k.keys)-1,buffer_fill(0,first),fn(b)=>false,fn(i)=>fn(b)=>b.push(k.keys.at_or(i+1,first)));
        return m.kf(motion.remainder(t,k.loop),first,tail.freeze());
    }
    let period=if k.period==0f64 {3f64} else {k.period};
    return k.amount*m.sin(r.tau()*(t/period+k.phase));
}
fn overlay(a:r.Matrix,o:Override)->r.Matrix {
    let v=o.rotation;
    let x=m.rot(r.identity().x,v.x);
    let y=m.rot(r.identity().y,v.y);
    let z=m.rot(r.identity().z,v.z);
    let turn=r.multiply(z,r.multiply(y,x));
    let b=r.multiply(turn,r.multiply(o.orientation,a));
    return r.axes(r.scale(b.x,o.scale),r.scale(b.y,o.scale),r.scale(b.z,o.scale));
}
fn channel(j:Joint,t:f64,tracks:List<Track>,overrides:List<Override>)->Channel {
    var a:r.Matrix=r.identity();
    var off:r.Point=r.zero();
    for k in tracks {
        if k.part==j.part {
            let axis=m.unit(k.axis);
            if k.action=="turn" {a=r.multiply(m.rot(axis,wave(k,t)),a);}
            if k.action=="spin" {a=r.multiply(m.rot(axis,k.speed*t),a);}
            if k.action=="bob" {off=m.mad(off,axis,wave(k,t));}
            if k.action=="squash" {a=r.multiply(m.stretch(axis,1f64+wave(k,t),true),a);}
        }
    }
    let o=overrides.filter(fn(v)=>v.part==j.part).at_or(0,neutral(j.part));
    let delta=if j.parent==0 {r.add(off,o.translation)} else {o.translation};
    return Channel{part:j.part,axes:overlay(a,o),translation:delta};
}
pub fn perform(s:Skeleton,h:Hierarchy,t:f64,tracks:List<Track>,overrides:List<Override>)->Skeleton {
    let joints=h.joints.filter(fn(j)=>j.part!=0);
    return pose(s,h,joints.map(fn(j)=>channel(j,t,tracks,overrides)));
}
