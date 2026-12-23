module StudioAnimationRetarget;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "animation_deform.ink" as deform;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Binding {
    present:Bool,marker:Bool,point:r.Point,aim:u32,axis:r.Point,authored:Bool,up:r.Point,hint:Bool,
}
record Segment {present:Bool,marker:Bool,point:r.Point,span:f64,frame:r.Matrix,}
record Basis {matrix:r.Matrix,valid:Bool,}
record Rig {basis:r.Matrix,roles:List<Segment>,}
record Ratio {source:f64,target:f64,}
record Pair {root:Bool,transform:r.Matrix,inverse:r.Matrix,scale:f64,}
record Match {shared:Bool,conflict:Bool,driven:Bool,pair:Pair,}
record Alignment {scale:f64,up:r.Point,matrix:r.Matrix,matches:List<Match>,}
record Channel {
    pair:Pair,position:r.Point,moved:Bool,rotation:r.Point,rotated:Bool,turn:r.Matrix,turned:Bool,
    scale:r.Point,scaled:Bool,near:r.Point,prior:Bool,
}
record Pose {position:r.Point,rotation:r.Point,scale:r.Point,}
record Schedule {valid:Bool,jump:Bool,times:List<f64>,}

fn forward()->r.Point {return r.point(0f64,0f64,1f64);}
fn vertical()->r.Point {return r.point(0f64,1f64,0f64);}
fn side()->r.Point {return r.point(1f64,0f64,0f64);}
pub fn extent(axis:r.Point)->Bool {return m.len(axis)>1e-8f64;}
fn independent(z:r.Point,hint:r.Point)->Bool {
    return math.abs(r.dot(z,m.unit(hint)))<0.99f64;
}
fn frame(axis:r.Point,hints:List<r.Point>)->r.Matrix {
    let z=m.unit(axis);
    var found:Bool=false;
    var hint:r.Point=r.zero();
    for candidate in hints {
        if !found&&independent(z,candidate) {
            found=true;
            hint=candidate;
        }
    }
    let x=m.unit(r.cross(hint,z));
    return m.cols(x,r.cross(z,x),z);
}
pub fn basis(axis:r.Point,up:r.Point)->Basis {
    let valid=extent(axis)&&extent(up)&&independent(m.unit(axis),up);
    return Basis{matrix:frame(axis,[up]),valid:valid};
}
fn absent()->Binding {
    return Binding{present:false,marker:false,point:r.zero(),aim:0,axis:r.zero(),authored:false,up:r.zero(),hint:false};
}
fn empty()->Segment {
    return Segment{present:false,marker:false,point:r.zero(),span:0f64,frame:r.identity()};
}
// A profile may skip an intermediate limb or contain an aim cycle.
// At most one pass through the roles can discover the next bound point.
fn ray(rows:List<Binding>,index:u32,b:Binding)->r.Point {
    let count=length(rows);
    let target=repeat_until(count,b.aim,fn(next)=>next>=count||next==index||rows.at_or(next,absent()).present,
        fn(i)=>fn(next)=>rows.at_or(next,absent()).aim);
    let other=rows.at_or(target,absent());
    return if target!=index&&other.present {r.sub(other.point,b.point)} else {r.zero()};
}
fn segment(basis:r.Matrix,rows:List<Binding>,root:u32,index:u32,b:Binding)->Segment {
    if !b.present {return empty();}
    let delta=ray(rows,index,b);
    let axis=if b.authored {b.axis} else {delta};
    let front=r.apply(basis,forward());
    let up=r.apply(basis,vertical());
    let x=r.apply(basis,side());
    let hints=if b.hint {[b.up,front,up,x]} else {[front,up,x]};
    let local=if index!=root&&extent(axis) {frame(axis,hints)} else {basis};
    return Segment{present:true,marker:b.marker,point:b.point,span:m.len(delta),frame:local};
}
pub fn rig(basis:r.Matrix,rows:List<Binding>,root:u32)->Rig {
    return Rig{basis:basis,roles:rows.map_indexed(fn(i)=>fn(b)=>segment(basis,rows,root,i,b))};
}
fn measure(from:Rig,to:Rig,chain:List<u32>,prior:Ratio)->Ratio {
    var total:Ratio=prior;
    var a:Segment=empty();
    var b:Segment=empty();
    for index in chain {
        let next=from.roles.at_or(index,empty());
        let other=to.roles.at_or(index,empty());
        if next.present&&other.present {
            let x=m.dist(a.point,next.point);
            let y=m.dist(b.point,other.point);
            if a.present&&x>1e-8f64&&y>1e-8f64 {
                total=Ratio{source:total.source+x,target:total.target+y};
            }
            a=next;
            b=other;
        }
    }
    return total;
}
fn travel(from:Rig,to:Rig,chains:List<List<u32>>,units:Ratio)->f64 {
    if units.source>0f64 {return units.target/units.source;}
    let total=foldl(chains,units,fn(roles)=>fn(q)=>measure(from,to,roles,q));
    return if total.source>0f64 {total.target/total.source} else {1f64};
}
fn link(a:Segment,b:Segment,root:Bool,scale:f64)->Match {
    let shared=a.present&&b.present;
    let transform=r.multiply(b.frame,r.transpose(a.frame));
    let ratio=if !root&&a.span>1e-8f64&&b.span>1e-8f64 {b.span/a.span} else {scale};
    let pair=Pair{root:root,transform:transform,inverse:r.transpose(transform),scale:ratio};
    return Match{shared:shared,driven:shared&&!a.marker&&!b.marker,conflict:shared&&a.marker!=b.marker,pair:pair};
}
pub fn align(from:Rig,to:Rig,chains:List<List<u32>>,units:Ratio,root:u32)->Alignment {
    let scale=travel(from,to,chains,units);
    let rotation=r.multiply(to.basis,r.transpose(from.basis));
    let pairs=from.roles.map_indexed(fn(i)=>fn(a)=>link(a,to.roles.at_or(i,empty()),i==root,scale));
    return Alignment{scale:scale,up:r.apply(to.basis,vertical()),matrix:rotation,matches:pairs};
}
pub fn status(root:Bool,incomplete:Bool,skipped:u32,conflicts:u32)->String {
    if !root {return "unsupported";}
    return if incomplete||skipped>0||conflicts>0 {"partial"} else {"ready"};
}
pub fn time(t:f64,duration:f64)->f64 {return m.clamp(t,0f64,duration);}
pub fn valid_turn(turn:r.Matrix)->Bool {return m.det(turn)>1e-8f64;}
fn offset(c:Channel,basis:r.Matrix,up:r.Point,mode:String)->r.Point {
    let frame=if c.pair.root {basis} else {c.pair.transform};
    let delta=r.apply(frame,c.position);
    if c.pair.root&&mode=="in-place" {return r.scale(up,r.dot(up,delta)*c.pair.scale);}
    return r.scale(delta,if c.pair.root&&mode=="unscaled" {1f64} else {c.pair.scale});
}
fn orient(c:Channel)->r.Point {
    let rotation=if c.rotated {deform.euler(c.rotation)} else {r.identity()};
    let local=if c.turned {r.multiply(m.polar(c.turn),rotation)} else {rotation};
    let aligned=r.multiply(c.pair.transform,r.multiply(local,c.pair.inverse));
    return deform.angles(aligned,c.near,c.prior);
}
fn projected(scale:r.Point,row:r.Point)->f64 {
    return scale.x*(row.x*row.x)+scale.y*(row.y*row.y)+scale.z*(row.z*row.z);
}
fn resize(scale:r.Point,basis:r.Matrix)->r.Point {
    return r.point(projected(scale,basis.x),projected(scale,basis.y),projected(scale,basis.z));
}
fn sample(c:Channel,basis:r.Matrix,up:r.Point,mode:String)->Pose {
    let pos=if c.moved {offset(c,basis,up,mode)} else {r.zero()};
    let rot=if c.rotated||c.turned {orient(c)} else {r.zero()};
    let scale=if c.scaled {resize(c.scale,c.pair.transform)} else {r.zero()};
    return Pose{position:pos,rotation:rot,scale:scale};
}
pub fn pose(channels:List<Channel>,basis:r.Matrix,up:r.Point,mode:String)->List<Pose> {
    return channels.map(fn(c)=>sample(c,basis,up,mode));
}

fn ceiling(v:f64)->f64 {let neg=0f64-v;let lo=floor(neg);return 0f64-lo;}
fn none(valid:Bool)->Schedule {return Schedule{valid:valid,jump:false,times:[]};}
pub fn clock(duration:f64,fps:f64)->Schedule {
    let intervals=ceiling(duration*fps);
    if !is_finite(fps)||fps<1f64||fps>240f64||intervals>7200f64 {return none(false);}
    let count=number.uint32(intervals);
    let initial:Buffer<f64>=Buffer.empty();
    let prior=repeat_until(count,initial,fn(out)=>false,fn(i)=>fn(out)=>out.push(f64_from_u32(i)/fps));
    let times=prior.push(duration);
    return Schedule{valid:true,jump:false,times:times.freeze()};
}
// Preserve a held discontinuity and subdivide large Euler turns before
// choosing each next representation relative to the prior baked frame.
pub fn edge(from:f64,to:f64,step:Bool,rotation:Bool,start:r.Point,end:r.Point)->Schedule {
    if !(from<to) {return none(true);}
    if step {
        let before=to-math.min(1e-7f64,(to-from)/2f64);
        if before<to {return Schedule{valid:true,jump:true,times:[before]};}
        return none(true);
    }
    if from<0f64||!rotation {return none(true);}
    let span=m.largest(r.sub(start,end));
    let segments=ceiling(span/60f64);
    if segments>7200f64 {return none(false);}
    if segments<=1f64 {return none(true);}
    let initial:Buffer<f64>=Buffer.empty();
    let times=repeat_until(number.uint32(segments)-1,initial,fn(out)=>false,
        fn(i)=>fn(out)=>out.push(from+(to-from)*f64_from_u32(i+1)/segments));
    return Schedule{valid:true,jump:false,times:times.freeze()};
}
pub fn key_budget(frames:f64,pairs:f64)->Bool {return frames<=8192f64&&frames*pairs<=320000f64;}
fn equal(a:List<f64>,b:List<f64>)->Bool {
    if length(a)!=length(b) {return false;}
    var same:Bool=true;
    var index:u32=0;
    for value in a {
        same=same&&value==b.at_or(index,0f64);
        index=index+1;
    }
    return same;
}
pub fn constant(first:List<f64>,values:List<List<f64>>)->Bool {
    var same:Bool=true;
    for value in values {same=same&&equal(first,value);}
    return same;
}
