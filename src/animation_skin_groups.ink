module Studio.AnimationSkinGroups;

import "animation_skin.ink" as skin;
import "animation_puppet.ink" as puppet;
import "animation_surface.ink" as surface;
import "animation_spine_pose.ink" as packed;
import "deform_splats.ink" as d;
import "rig.ink" as r;

// As in KIT.puppet, solve in parent order but pack in declaration order.
// Root parent is the part count. Visual-only maps never carry children.
record Part {layout:skin.Layout,parent:u32,joint:puppet.Joint,shape:Bool,visual:Bool,visible:Bool,}
record Query {part:u32,point:r.Point,visual:Bool,}
record Pose {frames:List<r.Transform>,palette:packed.Rig,}
record Samples {parent:Option<d.Sample>,cells:List<d.Sample>,}
pub fn part(layout:skin.Layout,parent:u32,pivot:r.Point)->Part {
    let joint=puppet.Joint{pivot:pivot,rot:r.zero(),turn:r.identity(),scale:r.point(1f64,1f64,1f64),
        pos:r.zero(),rotate:false,turned:false,scaled:false,moved:false};
    return Part{layout:layout,parent:parent,joint:joint,shape:false,visual:false,visible:true};
}
fn query(i:u32,p:r.Point,visual:Bool)->Query {return Query{part:i,point:p,visual:visual};}
fn requests(parts:List<Part>,i:u32,a:Part)->List<Query> {
    let parent=parts.at_or(a.parent,a);
    var out:Buffer<Query>=Buffer.empty();
    if a.parent<length(parts) && parent.shape {
        out=out.push(query(a.parent,a.joint.pivot,false));
    }
    if a.visible && (a.shape || a.visual) {
        for c in a.layout.cells {out=out.push(query(i,c,a.visual));}
    }
    return out.freeze();
}
fn split(a:Part,values:List<d.Sample>)->Samples {
    let count=if a.visible && (a.shape || a.visual) {length(a.layout.cells)} else {0};
    if length(values)==count {return Samples{parent:None,cells:values};}
    let first=values.at_or(0,d.Sample{point:r.zero(),axes:r.identity()});
    return Samples{parent:Some(first),cells:packed.indices(count).map(fn(i)=>values.at_or(i+1,first))};
}
fn attach(a:Part,parent:r.Transform,s:Samples)->r.Transform {
    let frame=s.parent.fold(fn(v)=>puppet.ride(parent,a.joint.pivot,v.axes,v.point),fn(unit)=>parent);
    return puppet.solve(frame,puppet.relative(a.joint).transform);
}
fn solve(parts:List<Part>,order:List<u32>,samples:List<Samples>)->List<r.Transform> {
    let fallback=partEmpty();
    var frames:Buffer<r.Transform>=buffer_fill(length(parts),skin.identity());
    for i in order {
        let a=parts.at_or(i,fallback);
        let parent=frames.at_or(a.parent,skin.identity());
        let s=samples.at_or(i,Samples{parent:None,cells:[]});
        frames=frames.set(i,attach(a,parent,s));
    }
    return frames.freeze();
}
fn partEmpty()->Part {
    let s=surface.slabs([],r.point(0f64,1f64,0f64),1f64);
    return part(skin.Layout{pieces:false,grid:None,slabs:s,cells:[]},0,r.zero());
}
fn writeGroup(out:Buffer<f32>,first:u32,a:Part,frame:r.Transform,s:Samples)->Buffer<f32> {
    var i:u32=0;
    var values:Buffer<f32>=out;
    for c in a.layout.cells {
        let v=s.cells.at_or(i,d.Sample{point:c,axes:r.identity()});
        let t=if a.visible {surface.bone(v.point,c,v.axes,frame,true)} else {puppet.hidden()};
        values=packed.write(values,first+i,t);
        i=i+1;
    }
    return values;
}
fn pack(parts:List<Part>,order:List<u32>,samples:List<Samples>)->Pose {
    let frames=solve(parts,order,samples);
    let zero:u32=0; let count=foldl(parts,zero,fn(a)=>fn(n)=>n+length(a.layout.cells));
    let flags:Buffer<u32>=buffer_fill(count,1);
    var out:Buffer<f32>=buffer_fill(count*12,0.0);
    var first:u32=0;
    var i:u32=0;
    for a in parts {
        let frame=frames.at_or(i,skin.identity());
        let s=samples.at_or(i,Samples{parent:None,cells:[]});
        out=writeGroup(out,first,a,frame,s);
        first=first+length(a.layout.cells);
        i=i+1;
    }
    return Pose{frames:frames,palette:packed.Rig{matrices:out.freeze(),dirty:flags.freeze()}};
}
fn ordered(parts:List<Part>)->Result<List<u32>,String> {
    let parents=parts.map(fn(a)=>a.parent);
    let order=puppet.order(parents);
    if length(order)!=length(parts) || !foldl(parents,true,fn(id)=>fn(ok)=>ok && id<=length(parts)) {
        return Err("Missing or cyclic skin parent");
    }
    return Ok(order);
}
// Callers can provide a composed analytic map or use pose for numerical
// differentiation. The visual flag requests the final, combined map.
pub fn poseWith(parts:List<Part>,sample:fn(Query)->d.Sample)->Result<Pose,String> {
    let order=ordered(parts)?;
    let jobs=parts.map_indexed(fn(i)=>fn(a)=>requests(parts,i,a));
    let results=jobs.map(fn(row)=>row.map(fn(q)=>sample(q)));
    let samples=parts.map_indexed(fn(i)=>fn(a)=>split(a,results.at_or(i,[])));
    return Ok(pack(parts,order,samples));
}
pub fn pose(parts:List<Part>,map:fn(Query)->r.Point)->Result<Pose,String> {
    return poseWith(parts,fn(q)=>skin.sample(skin.probes(q.point).map(fn(p)=>map(query(q.part,p,q.visual)))));
}
