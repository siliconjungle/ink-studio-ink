module StudioGeometryLattice;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as spatial;
import "portscene_sdf.ink" as sdf;
import "js_math.ink" as math;

// A signed field uses a fixed 16-brick longest axis. Grid probes and sparse
// queries share the half-open cell convention, including the outer edge.
record Grid {lo:r.Point,edge:f64,radius:f64,nx:u32,ny:u32,nz:u32,valid:Bool,}
record Brick {key:u32,center:r.Point,valid:Bool,}
record Span {id:u32,first:u32,end:u32,}
pub fn grid(b:spatial.Box)->Grid {
    let d=r.sub(b.max,b.min);
    let edge=r.max(d.x,r.max(d.y,d.z))/16f64;
    let radius=sqrt(3f64)*edge/2f64;
    let valid=edge>0f64&&is_finite(radius);
    return Grid{lo:b.min,edge:edge,radius:radius,nx:m.unsigned(ceil(d.x/edge)),
        ny:m.unsigned(ceil(d.y/edge)),nz:m.unsigned(ceil(d.z/edge)),valid:valid};
}
fn axis(x:f64,lo:f64,edge:f64,n:u32)->u32 {
    let v=floor((x-lo)/edge);
    return if v>=0f64&&v<f64_from_u32(n) {m.unsigned(v)} else {n};
}
pub fn brick(g:Grid,x:u32,y:u32,z:u32)->Brick {
    let mid=r.point(f64_from_u32(x)+0.5f64,f64_from_u32(y)+0.5f64,f64_from_u32(z)+0.5f64);
    return Brick{key:x+g.nx*(y+g.ny*z),center:m.mad(g.lo,mid,g.edge),valid:x<g.nx&&y<g.ny&&z<g.nz};
}
pub fn locate(g:Grid,p:r.Point)->Brick {
    return brick(g,axis(p.x,g.lo.x,g.edge,g.nx),axis(p.y,g.lo.y,g.edge,g.ny),axis(p.z,g.lo.z,g.edge,g.nz));
}
pub fn spans(g:Grid,k:u32,xs:List<f64>,start:u32)->List<Span> {
    let lo=if k==0 {g.lo.x} else {if k==1 {g.lo.y} else {g.lo.z}};
    let n=if k==0 {g.nx} else {if k==1 {g.ny} else {g.nz}};
    var out:Buffer<Span>=Buffer.empty();
    var first:u32=start;
    var i:u32=start;
    var prior:u32=0;
    for x in xs {
        let id=axis(x,lo,g.edge,n);
        if i>start&&id!=prior {
            out=out.push(Span{id:prior,first:first,end:i});
            first=i;
        }
        prior=id;
        i=i+1;
    }
    if i>first {out=out.push(Span{id:prior,first:first,end:i});}
    return out.freeze();
}
pub fn charge(remaining:f64,work:u32,samples:u32)->f64 {
    return remaining-f64_from_u32(work)*f64_from_u32(samples);
}

// Compile a conservative interval for every subexpression. A discarded
// operand maps to a jump over its contiguous postfix range. Each instruction
// is visited at most twice, including deeply nested transformed expressions.
record Interval {first:u32,low:f64,high:f64,}
record Frame {first:u32,center:r.Point,radius:f64,}
record Scan {
    frame:Frame,frames:Map<u32,Frame>,depth:u32,
    hit:Interval,saved:Map<u32,Interval>,top:u32,jumps:Buffer<u32>,i:u32,
}
fn margin(p:r.Point)->f64 {return r.max(1f64,m.largest(p));}
fn interval(op:sdf.Op,frame:Frame,i:u32)->Interval {
    let d=sdf.distance(op.kind,op.dimensions,frame.center,op.scale);
    let reach=frame.radius+1e-12f64*r.max(margin(frame.center),r.max(frame.radius,m.abs(d)));
    if !is_finite(d)||!is_finite(reach) {return Interval{first:i,low: -math.infinity(),high:math.infinity()};}
    return Interval{first:i,low:d-reach,high:d+reach};
}
fn local(op:sdf.Op,p:r.Point)->r.Point {return r.apply(op.pose.axes,r.sub(p,op.pose.offset));}
fn merge(s:Scan,kind:String)->Scan {
    let a=s.saved.get_or(s.top-1,s.hit);
    let b=s.hit;
    let low=if kind=="subtract" {-b.high} else {b.low};
    let high=if kind=="subtract" {-b.low} else {b.high};
    let union=kind=="union";
    let left=if union {a.high<low} else {a.low>high};
    let right=if union {high<a.low} else {low>a.high};
    var jumps:Buffer<u32>=s.jumps;
    if left {jumps=jumps.set(b.first,s.i+1);}
    // Retain the subtraction operator when the cutter owns the distance.
    if right&&kind!="subtract" {
        jumps=jumps.set(a.first,b.first);
        jumps=jumps.set(s.i,s.i+1);
    }
    let hit=Interval{first:a.first,low:if union {r.min(a.low,low)} else {r.max(a.low,low)},
        high:if union {r.min(a.high,high)} else {r.max(a.high,high)}};
    return Scan{..s,i:s.i+1,top:s.top-1,hit:hit,jumps:jumps};
}
fn scan(s:Scan,op:sdf.Op)->Scan {
    let k=op.kind;
    if k=="enter" {
        let p=s.frame.center;
        let next=Frame{first:s.i,center:local(op,p),radius:(s.frame.radius+1e-12f64*margin(p))/op.scale};
        return Scan{..s,i:s.i+1,frames:s.frames.set(s.depth,s.frame),frame:next,depth:s.depth+1};
    }
    if k=="leave" {
        let frame=s.frames.get_or(s.depth-1,s.frame);
        let hit=Interval{first:s.frame.first,low:s.hit.low*op.scale,high:s.hit.high*op.scale};
        return Scan{..s,i:s.i+1,depth:s.depth-1,frame:frame,hit:hit};
    }
    if k=="union"||k=="intersection"||k=="subtract" {return merge(s,k);}
    if k=="tag" {return Scan{..s,i:s.i+1};}
    let hit=interval(op,s.frame,s.i);
    return Scan{..s,i:s.i+1,top:s.top+1,saved:s.saved.set(s.top,s.hit),hit:hit};
}
pub fn selectOps(ops:List<sdf.Op>,center:r.Point,radius:f64)->List<u32> {
    let start=Scan{frame:Frame{first:0,center:center,radius:radius},frames:Map.empty(),depth:0,
        hit:Interval{first:0,low:0f64,high:0f64},saved:Map.empty(),top:0,jumps:buffer_fill(length(ops),0),i:0};
    let last=foldl(ops,start,fn(op)=>fn(s)=>scan(s,op));
    let jumps=last.jumps.freeze();
    var out:Buffer<u32>=Buffer.empty();
    var resume:u32=0;
    var i:u32=0;
    for jump in jumps {
        if i>=resume {
            if jump>0 {resume=jump;} else {out=out.push(i);}
        }
        i=i+1;
    }
    return out.freeze();
}
fn program(ops:List<sdf.Op>)->sdf.Plan {
    return sdf.Plan{ops:ops,work:0,objects:[],materials:[],tagged:false};
}
pub fn sample(ops:List<sdf.Op>,p:r.Point)->f64 {
    return sdf.evaluate(program(ops),p).value;
}
pub fn batch(ops:List<sdf.Op>,sites:List<r.Point>)->List<f64> {
    let plan=program(ops);
    return sites.map(fn(p)=>sdf.evaluate(plan,p).value);
}
