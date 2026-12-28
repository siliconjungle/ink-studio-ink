module Studio.RenderFrameModels;

import "rig.ink" as r;
import "animation_frames.ink" as shape;
import "render_frame_splats.ink" as frame;
import "animation_skin.ink" as skin;
import "splats_frames.ink" as world;

// KIT.frameSplats.capture in src/kit/kn-frame-splats.js. Only the first
// twelve Float32 values are copied. The local pivot is rounded on capture,
// before later instance transforms, just like the Float32Array snapshot.
record Model {rows:List<shape.Row>,}
record Pose {at:r.Point,matrix:r.Matrix,opacity:f64,color:Option<u32>,}
record Warp {point:r.Point,jacobian:r.Matrix,}
fn row(data:List<f32>,i:u32)->shape.Row {
    let j=16*i;
    return shape.Row{center:world.triple(data,j),alpha:world.value(data,j+3),low:world.triple(data,j+4),
        color:world.value(data,j+7),high:world.triple(data,j+8),flags:world.value(data,j+11)};
}
fn rounded(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
fn local(q:shape.Row)->shape.Row {
    let p=q.center;
    return shape.Row{..q,center:r.point(rounded(p.x),rounded(p.y),rounded(p.z))};
}
fn visible(out:Buffer<shape.Row>,data:List<f32>,i:u32)->Buffer<shape.Row> {
    if world.value(data,16*i+3)>0f64 {return out.push(row(data,i));}
    return out;
}
fn selected(data:List<f32>,n:u32,ids:Option<List<u32>>)->Result<List<shape.Row>,String> {
    let indices=ids.fold(fn(v)=>v,fn(unit)=>[]);
    if length(indices.filter(fn(i)=>i>=n))>0 {return Err("Captured splat indices must belong to the world");}
    let rows:Buffer<shape.Row>=Buffer.empty();
    if ids==None {
        let all=repeat_until(n,rows,fn(out)=>false,fn(i)=>fn(out)=>visible(out,data,i));
        return Ok(all.freeze());
    }
    let subset=foldl(indices,rows,fn(i)=>fn(out)=>visible(out,data,i));
    return Ok(subset.freeze());
}
pub fn capture(w:world.World,origin:r.Point,indices:Option<List<u32>>)->Result<Model,String> {
    if !frame.valid(origin) || (length(w.data)&15)!=0 {return Err("Capture needs a baked world and a finite model origin");}
    let source=selected(w.data,wrapping_shr(length(w.data),4),indices)?;
    return Ok(Model{rows:shape.capture(source,origin).map(fn(q)=>local(q))});
}
pub fn pose(at:r.Point)->Pose {
    return Pose{at:at,matrix:r.identity(),opacity:1f64,color:None};
}
fn matrix(m:r.Matrix)->Bool {return frame.valid(m.x) && frame.valid(m.y) && frame.valid(m.z);}
record Plan {draw:Bool,accepted:Bool,issue:Option<String>,tint:f64,}
fn plan(p:Pose,n:u32,left:u32,palette:List<f32>)->Plan {
    let empty=Plan{draw:false,accepted:true,issue:None,tint:0f64};
    if !frame.valid(p.at) || !matrix(p.matrix) || !frame.channel(p.opacity) {
        return Plan{..empty,accepted:false,issue:Some("A model needs a finite transform and opacity from 0 to 1")};
    }
    if p.opacity==0f64 {return empty;}
    if n>left {return Plan{..empty,accepted:false};}
    let tint=p.color.fold(fn(i)=>f64_from_f32(palette.at_or(i,-1.0)),fn(unit)=>0f64);
    if tint<0f64 {return Plan{..empty,accepted:false,issue:Some("Invalid frame splat palette index")};}
    return Plan{..empty,draw:true,tint:tint};
}
fn mapped(d:frame.Draw,q:shape.Row,p:Pose,tint:f64,w:Warp)->frame.Draw {
    if !matrix(w.jacobian) {return frame.failed(d,"A deformation Jacobian must contain nine finite values");}
    let pos=shape.position(p.matrix,p.at,w.point,q.alpha,p.opacity);
    let localRow=shape.Row{..q,center:pos.center,alpha:pos.alpha};
    return frame.push(d,shape.deform(localRow,p.matrix,w.jacobian,tint,p.color!=None));
}
// A supplied analytic derivative can be carried with the mapped point.
// Otherwise take KIT.deform.jac's six ordered samples in model space.
fn writable(problem:Option<String>,owned:List<Bool>,i:u32)->Bool {
    return problem==None && !owned.at_or(i,false);
}
fn skip(d:frame.Draw)->frame.Draw {
    if d.issue!=None {return d;}
    return frame.Draw{..d,used:d.used+1};
}
pub fn modelMapped(d:frame.Draw,m:Model,p:Pose,map:fn(r.Point)->Warp)->frame.Draw {
    if d.issue!=None {return d;}
    let checked=plan(p,length(m.rows),d.span.n-d.used,d.palette);
    if !checked.draw {return frame.Draw{..d,accepted:checked.accepted,issue:checked.issue};}
    let first=frame.Draw{..d,accepted:true};
    return foldl(m.rows,first,fn(q)=>fn(out)=>if writable(out.issue,out.owned,out.span.first+out.used) {
        mapped(out,q,p,checked.tint,map(q.center))
    } else {skip(out)});
}
pub fn model(d:frame.Draw,m:Model,p:Pose)->frame.Draw {
    return modelMapped(d,m,p,fn(point)=>Warp{point:point,jacobian:r.identity()});
}
fn sampled(points:List<r.Point>)->Warp {
    let q=skin.sample(points);
    return Warp{point:q.point,jacobian:q.axes};
}
pub fn deformed(d:frame.Draw,m:Model,p:Pose,map:fn(r.Point)->r.Point)->frame.Draw {
    return modelMapped(d,m,p,fn(point)=>sampled(skin.probes(point).map(fn(q)=>map(q))));
}
