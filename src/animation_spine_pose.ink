module Studio.AnimationSpinePose;

import "rig.ink" as r;
import "js_number.ink" as js;
import "animation_spine.ink" as sp;

// K.spine.P remains binary64 between calls. Only wish() writes through
// the packed binary32 control array. This matters for partial reverse lays.
record Pose {positions:List<r.Point>,want:List<f32>,}
record Target {index:u32,value:r.Point,}
pub fn create(s:sp.Spine)->Pose {
    let zeros:Buffer<f32>=buffer_fill(length(s.frames)*3,0.0);
    return Pose{positions:s.path.c,want:zeros.freeze()};
}
fn put(out:Buffer<f32>,i:u32,p:r.Point)->Buffer<f32> {
    return out.set(i,f32_from_f64(p.x)).set(i+1,f32_from_f64(p.y)).set(i+2,f32_from_f64(p.z));
}
pub fn wish(p:Pose,targets:List<Target>)->Pose {
    var want:Buffer<f32>=buffer(p.want);
    for t in targets {
        if t.index<length(p.positions) {want=put(want,t.index*3,t.value);}
    }
    return Pose{..p,want:want.freeze()};
}
fn readPoint(want:List<f32>,i:u32)->r.Point {
    return r.point(f64_from_f32(want.at_or(i,0.0)),f64_from_f32(want.at_or(i+1,0.0)),f64_from_f32(want.at_or(i+2,0.0)));
}
fn slot(first:u32,last:u32,j:u32)->u32 {
    return if first<last {first+j} else {first-j};
}
pub fn lay(s:sp.Spine,p:Pose,first:u32,last:u32)->Result<Pose,String> {
    let n=length(s.frames);
    if first>=n || last>=n || length(p.positions)!=n || length(p.want)!=3*n {return Err("Invalid spine range");}
    let count=if first<last {last-first} else {first-last};
    let empty:Buffer<r.Point>=Buffer.empty();
    let controls=repeat_until(count,empty,fn(v)=>false,fn(i)=>fn(v)=>v.push(readPoint(p.want,slot(first,last,i+1)*3)));
    let line=sp.lay(p.positions.at_or(first,r.zero()),controls.freeze(),s.path.step);
    let next=repeat_until(count,buffer(p.positions),fn(v)=>false,fn(i)=>fn(v)=>
        v.set(slot(first,last,i+1),line.at_or(i,r.zero())));
    return Ok(Pose{..p,positions:next.freeze()});
}

// rig.set packs nine row-major coefficients before three translations.
// Compute the pivot translation before rounding any matrix coefficients.
record Rig {matrices:List<f32>,dirty:List<u32>,}
record Driven {rig:Rig,last:r.Point,}
record Controls {twist:List<f64>,squash:List<f64>,}
fn write(out:Buffer<f32>,part:u32,t:r.Transform)->Buffer<f32> {
    let i=part*12;
    let xy=put(put(out,i,t.axes.x),i+3,t.axes.y);
    return put(put(xy,i+6,t.axes.z),i+9,t.offset);
}
pub fn drive(s:sp.Spine,p:Pose,first:u32,rig:Rig,c:Controls)->Result<Driven,String> {
    let n=length(s.frames);
    let size=length(rig.dirty);
    if n==0 || length(p.positions)!=n || first>size || n>size-first || length(rig.matrices)!=12*size {
        return Err("Expected one rig slot per station");
    }
    var out:Buffer<f32>=buffer(rig.matrices);
    var dirty:Buffer<u32>=buffer(rig.dirty);
    var i:u32=0;
    var last:r.Point=r.zero();
    for f in s.frames {
        let pos=p.positions.at_or(i,f.c);
        let prev=if i==0 {pos} else {p.positions.at_or(i-1,pos)};
        let d=sp.drive(prev,p.positions.at_or(i+1,pos),f.t,length(c.twist)>0,c.twist.at_or(i,0f64),
            length(c.squash)>0,c.squash.at_or(i,1f64));
        if first+i!=0 {
            out=write(out,first+i,r.pivot(d.a,f.c,pos));
            dirty=dirty.set(first+i,1);
        }
        last=d.t;
        i=i+1;
    }
    return Ok(Driven{rig:Rig{matrices:out.freeze(),dirty:dirty.freeze()},last:last});
}

// sp.settle reassigns provisional samples by relative distance, then
// rebuilds the contiguous part lists in source order. Other owners stay.
record Binding {ids:List<u32>,lists:List<List<u32>>,}
pub fn settle(s:sp.Spine,first:u32,base:List<f32>,binding:Binding,radii:List<f64>)->Result<Binding,String> {
    let n=length(s.frames);
    let size=length(binding.lists);
    if first>size || n>size-first || length(radii)!=n || length(binding.ids)>wrapping_shr(length(base),4) {
        return Err("Invalid spine binding");
    }
    var owners:Buffer<u32>=Buffer.empty();
    var counts:Buffer<u32>=buffer_fill(n,0);
    var i:u32=0;
    for id in binding.ids {
        let part=if id==first {first+sp.nearest(s.path.c,radii,readPoint(base,i*16))} else {id};
        owners=owners.push(part);
        if part>=first && part<first+n {
            let j=part-first;
            let old=counts.at_or(j,0); counts=counts.set(j,old+1);
        }
        i=i+1;
    }
    let ids=owners.freeze();
    let lists=regroup(first,ids,binding.lists,counts.freeze());
    return Ok(Binding{ids:ids,lists:lists});
}
fn regroup(first:u32,ids:List<u32>,previous:List<List<u32>>,counts:List<u32>)->List<List<u32>> {
    let n=length(counts);
    var offsets:Buffer<u32>=Buffer.empty();
    var total:u32=0;
    for count in counts {
        offsets=offsets.push(total);
        total=total+count;
    }
    let starts=offsets.push(total).freeze();
    var cursor:Buffer<u32>=buffer(starts);
    var slots:Buffer<u32>=buffer_fill(total,0);
    var row:u32=0;
    for part in ids {
        if part>=first && part<first+n {
            let j=part-first;
            let offset=cursor.at_or(j,0);
            slots=slots.set(offset,row);
            cursor=cursor.set(j,offset+1);
        }
        row=row+1;
    }
    let packed=slots.freeze();
    let lists=repeat_until(n,buffer(previous),fn(v)=>false,fn(j)=>fn(v)=>
        v.set(first+j,members(packed,starts.at_or(j,0),counts.at_or(j,0))));
    return lists.freeze();
}
fn members(packed:List<u32>,start:u32,count:u32)->List<u32> {
    let empty:Buffer<u32>=Buffer.empty();
    let picked=repeat_until(count,empty,fn(v)=>false,fn(i)=>fn(v)=>v.push(packed.at_or(start+i,0)));
    return picked.freeze();
}

// Preserve sp.cur at emission time, including the half-step stagger on
// odd rings. The global ring index keeps adjacent skin pieces in phase.
record Skin {start:f64,end:f64,scale:f64,resolution:f64,offset:f64,}
record Site {distance:f64,angle:f64,}
record Sample {point:r.Point,distance:f64,angle:f64,segment:f64,}
record Ring {frame:sp.Frame,distance:f64,segment:f64,radius:f64,shift:f64,count:f64,phase:f64,}
fn ringAt(s:sp.Spine,skin:Skin,index:f64,d:f64,rad:f64)->Ring {
    let count=sp.ring_count(rad*skin.scale,skin.resolution);
    let phase=js.remainder(index,2f64)*0.5f64;
    return Ring{frame:sp.frameAt(s,d),distance:d,segment:js.round(d/s.path.step),radius:rad*skin.scale,
        shift:skin.offset*rad,count:count,phase:phase};
}
fn indices(n:u32)->List<u32> {
    let empty:Buffer<u32>=Buffer.empty();
    let seq=repeat_until(n,empty,fn(v)=>false,fn(i)=>fn(v)=>v.push(i));
    return seq.freeze();
}
fn emit(ring:Ring,angle:f64)->Sample {
    let v=sp.at(ring.frame,ring.radius,angle,0f64);
    return Sample{point:sp.offset(v,ring.frame.d,ring.shift),distance:ring.distance,angle:angle,segment:ring.segment};
}
pub fn rings(s:sp.Spine,skin:Skin,radius:fn(f64)->f64,keep:fn(Site)->Bool)->Result<List<Sample>,String> {
    let step=skin.resolution*0.8f64;
    if !(step>0f64 && s.path.step>0f64) {return Err("Expected positive resolution and spine length");}
    let first=ceil(skin.start/step-0.5f64);
    let count=ceil(skin.end/step-0.5f64)-first+1f64;
    if !is_finite(count) || count>4294967295f64 {return Err("Invalid ring interval");}
    var result:Buffer<Sample>=Buffer.empty();
    for i in indices(js.uint32(r.max(count,0f64))) {
        let index=first+f64_from_u32(i);
        let d=(index+0.5f64)*step;
        if d<skin.end {
            let ring=ringAt(s,skin,index,d,radius(d));
            for j in indices(js.uint32(ceil(ring.count-ring.phase))) {
                let angle=sp.angle(ring.phase+f64_from_u32(j),ring.count);
                if keep(Site{distance:d,angle:angle}) {result=result.push(emit(ring,angle));}
            }
        }
    }
    return Ok(result.freeze());
}
