module Studio.AnimationSkinPose;

import "animation_skin.ink" as skin;
import "animation_skeleton.ink" as skeleton;
import "animation_spine_pose.ink" as packed;
import "animation_bones.ink" as b;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "deform_splats.ink" as d;

record Tagged {world:d.World,boned:List<u32>,cpu:List<u32>,}
record Blow {active:Bool,age:f64,point:r.Point,amount:f64,kind:String,}
record Binding {
    selection:skin.Selection,rest:d.Rest,boned:List<u32>,cpu:List<u32>,centers:List<r.Point>,
    used:List<Bool>,extent:b.Extent,start:u32,count:u32,react:Bool,
}
record Live {
    binding:Binding,world:d.World,bones:packed.Rig,rows:List<u32>,
    held:f64,blow:Blow,kick:r.Point,
}
fn classify(flags:f32,payload:r.Point,marker:f32,w:skin.Weight)->b.Binding {
    return b.classify(b.Tag{flags:f64_from_f32(flags),payload:payload,
        marker:f64_from_f32(marker),first:f64_from_u32(w.first),
        second:f64_from_u32(w.second),weight:f64_from_f32(w.w)});
}
// boned contains absolute splat IDs. cpu contains selection offsets.
pub fn tag(world:d.World,s:skin.Selection)->Result<Tagged,String> {
    if length(s.ids)!=length(s.weights) || !d.valid(world,s.ids) {return Err("Invalid bone selection");}
    var out:Buffer<f32>=buffer(world.data);
    var boned:Buffer<u32>=Buffer.empty();
    var cpu:Buffer<u32>=Buffer.empty();
    var j:u32=0;
    for id in s.ids {
        let q=id*16;
        let payload=r.point(f64_from_f32(out.at_or(q+12,0.0)),f64_from_f32(out.at_or(q+13,0.0)),
            f64_from_f32(out.at_or(q+14,0.0)));
        let t=classify(out.at_or(q+11,0.0),payload,out.at_or(q+15,0.0),s.weights.at_or(j,skin.zero()));
        if t.gpu {
            out=d.put(out.set(q+11,f32_from_f64(t.flags)),q+12,t.payload);
            boned=boned.push(id);
        } else {cpu=cpu.push(j);}
        j=j+1;
    }
    return Ok(Tagged{world:d.World{..world,data:out.freeze()},boned:boned.freeze(),cpu:cpu.freeze()});
}
fn measure(s:skin.Selection,rest:d.Rest,n:u32)->b.Page {
    let cells:Buffer<b.Cell>=buffer_fill(n,b.empty_cell());
    let page=b.Page{bounds:b.empty_bounds(),cells:cells.freeze()};
    let members=s.weights.map_indexed(fn(i)=>fn(w)=>b.Member{position:d.read(rest.data,i*9),slot:w.first});
    return b.accumulate(page,members);
}
fn initial()->Blow {return Blow{active:false,age:0f64,point:r.zero(),amount:0.6f64,kind:"wood"};}
pub fn bind(world:d.World,s:skin.Selection,palette:packed.Rig,react:Bool)->Result<Live,String> {
    let n=length(palette.dirty);
    if length(palette.matrices)!=n*12 || length(s.ids)==0 {return Err("Expected a palette and non-empty selection");}
    if !foldl(s.weights,true,fn(w)=>fn(ok)=>ok && w.first<n && (w.w<=0.0 || w.second<n)) {return Err("Invalid bone index");}
    let t=tag(world,s)?;
    let rest=d.rest(world,s.ids)?;
    let page=measure(s,rest,n);
    let start=s.ids.at_or(0,0);
    let last=s.ids.at_or(length(s.ids)-1,0);
    if last<start {return Err("Inverted splat range");}
    let binding=Binding{selection:s,rest:rest,boned:t.boned,cpu:t.cpu,centers:b.centers(page.cells),
        used:page.cells.map(fn(c)=>c.count>0f64),extent:b.extent(page.bounds),start:start,count:last-start+1,react:react};
    let rows:Buffer<u32>=buffer_fill(wrapping_shr(length(world.data)+8191,13),0);
    return Ok(Live{binding:binding,world:t.world,bones:palette,rows:rows.freeze(),held:0f64,blow:initial(),kick:r.zero()});
}
fn move(a:List<f32>,i:u32,stride:u32,w:skin.Weight,flags:f64,rig:packed.Rig,gpu:Bool)->b.Posed {
    let primary=skeleton.transform(rig,w.first);
    let other=if w.w>0.0 {skeleton.transform(rig,w.second)} else {primary};
    return b.pose(b.Row{center:d.read(a,i),low:d.read(a,i+stride),high:d.read(a,i+stride*2),
        primary:primary,secondary:other,weight:f64_from_f32(w.w),flags:flags},gpu,true);
}
fn store(out:Buffer<f32>,q:u32,p:b.Posed)->Buffer<f32> {
    return d.put(d.put(d.put(out,q,p.center),q+4,p.low),q+8,p.high);
}
fn gpuRow(a:List<f32>,q:u32,rig:packed.Rig)->b.Posed {
    let flags=f64_from_f32(a.at_or(q+11,0.0));
    let kind=m.unsigned(floor(flags+0.5f64))&15;
    if kind!=12 && kind!=13 {
        return b.Posed{active:false,center:d.read(a,q),low:d.read(a,q+4),high:d.read(a,q+8),
            flags:flags,payload:d.read(a,q+12)};
    }
    let u=d.read(a,q+12);
    let w=skin.Weight{first:m.unsigned(u.x),second:m.unsigned(u.y),w:f32_from_f64(u.z)};
    return move(a,q,4,w,flags,rig,true);
}
// Materialise a headless copy without untagging the live world.
pub fn posed(s:Live)->List<f32> {
    var out:Buffer<f32>=buffer(s.world.data);
    for id in s.binding.boned {
        let q=id*16;
        let p=gpuRow(s.world.data,q,s.bones);
        if p.active {
            out=store(out,q,p);
            out=d.put(out.set(q+11,f32_from_f64(p.flags)),q+12,p.payload);
        }
    }
    return out.freeze();
}
fn cpuRows(s:Live,rig:packed.Rig,owned:List<Bool>)->Live {
    if length(s.binding.cpu)==0 {return Live{..s,bones:rig};}
    let sel=s.binding.selection;
    var out:Buffer<f32>=buffer(s.world.data);
    var rows:Buffer<u32>=buffer(s.rows);
    for j in s.binding.cpu {
        let id=sel.ids.at_or(j,0);
        if !owned.at_or(id,false) {
            let w=sel.weights.at_or(j,skin.zero());
            let p=move(s.binding.rest.data,j*9,3,w,0f64,rig,false);
            out=store(out,id*16,p);
            rows=rows.set(wrapping_shr(id,9),1);
        }
    }
    let world=d.World{..s.world,data:out.freeze()};
    return Live{..s,world:world,bones:rig,rows:rows.freeze()};
}

pub fn flinch(s:Live,p:r.Point,amount:f64,kind:String)->Live {
    let hit=Blow{active:true,age:0f64,point:p,amount:if amount==0f64 {0.6f64} else {amount},
        kind:if kind=="" {"wood"} else {kind}};
    return Live{..s,blow:hit};
}
// Picking needs only the centres of tagged rows, with the same rounding
// and changed-kind handling as the headless copy.
pub fn poke(s:Live,eye:r.Point,direction:r.Point)->Live {
    if !s.binding.react {return s;}
    let centers=s.binding.boned.map(fn(id)=>b.rounded(gpuRow(s.world.data,id*16,s.bones).center));
    let ray=b.ray(eye,direction,s.binding.extent.size,centers,1e9f64);
    if ray.hit {return flinch(s,ray.at,0.6f64,"wood");}
    return s;
}
pub fn clock(s:Live,time:f64,dt:f64)->b.Clock {
    return b.clock(s.held,s.blow.active,s.blow.age,0.045f64,time,dt);
}
fn kick(hit:b.Hit)->r.Point {
    if hit.age<0f64 || hit.age>=0.09f64 {return r.zero();}
    let v=1f64-hit.age/0.09f64;
    let e=v*v;
    return r.point(m.sin(hit.age*230f64)*hit.kick*e,m.cos(hit.age*170f64)*hit.kick*e,0f64);
}
record Bend {index:u32,transform:r.Transform,center:r.Point,}
fn carried(binding:Binding,rig:packed.Rig)->List<Bend> {
    var list:Buffer<Bend>=Buffer.empty();
    var i:u32=0;
    for used in binding.used {
        if used {
            let t=skeleton.transform(rig,i);
            let c=b.world(t,binding.centers.at_or(i,r.zero()));
            list=list.push(Bend{index:i,transform:t,center:c});
        }
        i=i+1;
    }
    return list.freeze();
}
fn bent(rig:packed.Rig,items:List<Bend>,samples:List<d.Sample>)->packed.Rig {
    var out:Buffer<f32>=buffer(rig.matrices);
    var dirty:Buffer<u32>=buffer(rig.dirty);
    var i:u32=0;
    for item in items {
        let v=samples.at_or(i,d.Sample{point:r.zero(),axes:r.identity()});
        let t=b.bend(item.transform,item.center,v.axes,v.point);
        out=packed.write(out,item.index,t);
        dirty=dirty.set(item.index,1);
        i=i+1;
    }
    return packed.Rig{matrices:out.freeze(),dirty:dirty.freeze()};
}
fn valid(s:Live,rig:packed.Rig)->Bool {
    return length(rig.dirty)==length(s.binding.used) && length(rig.matrices)==length(rig.dirty)*12;
}
fn react(s:Live,c:b.Clock,h:b.Hit)->Live {
    let blow=Blow{..s.blow,age:h.age,active:!h.done};
    return Live{..s,held:c.held,blow:blow,kick:kick(h)};
}
// KIT.bones.bind.update: pass an absolute, unwarped palette each frame.
// Hit stop affects the pose callback, never the spring's elapsed time.
pub fn update(s:Live,time:f64,dt:f64,pose:fn(b.Clock)->packed.Rig,owned:List<Bool>)->Result<Live,String> {
    let c=clock(s,time,dt);
    return advance(s,c,dt,pose(c),owned);
}
pub fn advance(s:Live,c:b.Clock,dt:f64,rig:packed.Rig,owned:List<Bool>)->Result<Live,String> {
    if !valid(s,rig) {return Err("Bone palette changed size");}
    if !s.blow.active {return Ok(cpuRows(s,rig,owned));}
    return warp(s,c,dt,rig,owned,fn(p)=>p);
}
fn squash(p:r.Point,base:r.Point,h:b.Hit,active:Bool)->r.Point {
    return if active {b.squash(p,base,h.sx,h.sy)} else {p};
}
// The user warp runs before squash, even on the last frame of a blow.
pub fn warp(s:Live,c:b.Clock,dt:f64,rig:packed.Rig,owned:List<Bool>,map:fn(r.Point)->r.Point)->Result<Live,String> {
    if !valid(s,rig) {return Err("Bone palette changed size");}
    let items=carried(s.binding,rig);
    let points=items.map(fn(item)=>skin.probes(item.center).map(fn(p)=>map(p)));
    return finish(s,c,dt,rig,owned,items,points);
}
fn finish(s:Live,c:b.Clock,dt:f64,rig:packed.Rig,owned:List<Bool>,items:List<Bend>,points:List<List<r.Point>>)->Result<Live,String> {
    let hit=b.hit(s.blow.age,dt,s.blow.kind,s.binding.extent.size,s.blow.amount);
    let base=s.binding.extent.base;
    let samples=points.map(fn(row)=>skin.sample(row.map(fn(p)=>squash(p,base,hit,s.blow.active))));
    let state=if s.blow.active {react(s,c,hit)} else {s};
    return Ok(cpuRows(state,bent(rig,items,samples),owned));
}
