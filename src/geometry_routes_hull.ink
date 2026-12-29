module Studio.GeometryRoutesHull;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "rig.ink" as v;

// The route visibility APIs bound world coordinates before expanding a
// clearance hull. A supplied side count of zero is invalid.
fn scalar(x:f64)->Bool {return is_finite(x) && m.abs(x)<=1e6f64;}
fn valid(q:p.UV)->Bool {return scalar(q.x)&&scalar(q.y);}
fn point(q:v.Point)->Bool {return scalar(q.x)&&scalar(q.y)&&scalar(q.z);}
fn ring(points:List<p.UV>,lo:u32,hi:u32)->Bool {
    return length(points)>=lo && length(points)<=hi && foldl(points,true,fn(q)=>fn(ok)=>ok && valid(q));
}
// Margin expansion creates eight points per vertex. Merge each pair of
// runs directly in a buffer so each lookup reads one UV, preserving x/y
// order and the reference's adjacent-sample duplicate rule.
record Runs {points:Buffer<p.UV>,width:u32,}
fn earlier(a:p.UV,b:p.UV)->Bool {return a.x<b.x || (a.x==b.x && a.y<=b.y);}
fn merge(runs:Runs)->Runs {
    let n=runs.points.len();
    let size=runs.width;
    var rows:Buffer<p.UV>=Buffer.empty();
    var left:u32=0;
    var right:u32=size;
    var mid:u32=size;
    var end:u32=size*2;
    let fallback=p.uv(0f64,0f64);
    for i in p.indices(n) {
        if i==end {
            left=i;
            mid=i+size;
            right=mid;
            end=mid+size;
        }
        let a=runs.points.at_or(left,fallback);
        let b=runs.points.at_or(right,fallback);
        if left<mid && (right>=end || right>=n || earlier(a,b)) {
            rows=rows.push(a);
            left=left+1;
        } else {
            rows=rows.push(b);
            right=right+1;
        }
    }
    return Runs{points:rows,width:size*2};
}
fn sorted(points:List<p.UV>)->List<p.UV> {
    let n=length(points);
    var rows:Buffer<p.UV>=Buffer.empty();
    for q in points {rows=rows.push(q);}
    let initial=Runs{points:rows,width:1};
    return repeat_until(32,initial,fn(r)=>r.width>=n,fn(i)=>fn(r)=>merge(r)).points.freeze();
}
fn hull(points:List<p.UV>)->List<p.UV> {
    let n=length(points);
    var forward:Buffer<p.UV>=Buffer.empty();
    var reverse:Buffer<p.UV>=buffer_fill(n,p.uv(0f64,0f64));
    var prior:p.UV=p.uv(0f64,0f64);
    var used:u32=0;
    for q in sorted(points) {
        if used==0 || plan.apart(prior,q) {
            forward=forward.push(q);
            used=used+1;
            reverse=reverse.set(n-used,q);
        }
        prior=q;
    }
    if used<2 {return [];}
    return plan.half(forward.freeze()).concat(plan.half(reverse.freeze().drop(n-used)));
}
fn expand(outline:List<p.UV>,margin:f64)->List<p.UV> {
    if margin==0f64 {return outline;}
    let d=margin*(sqrt(2f64)-1f64);
    let offsets=[p.uv(-margin,-d),p.uv(-margin,d),p.uv(-d,-margin),p.uv(-d,margin),
        p.uv(margin,-d),p.uv(margin,d),p.uv(d,-margin),p.uv(d,margin)];
    var cloud:Buffer<p.UV>=Buffer.empty();
    for q in outline {for delta in offsets {cloud=cloud.push(plan.add(q,delta));}}
    return hull(cloud.freeze());
}
fn simplify(outline:List<p.UV>,sides:u32)->List<p.UV> {
    if sides==0 || length(outline)<=sides {return outline;}
    let planes=p.indices(sides).map(fn(i)=>plan.support(outline,i,sides));
    let corners=planes.map_indexed(fn(i)=>fn(a)=>plan.corner(a,planes.at_or(rem_or(i+1,sides,0),a)));
    return hull(corners);
}
pub fn convexFootprint(points:List<p.UV>,margin:f64,maxSides:Option<u32>)->Result<List<p.UV>,String> {
    let allowed=maxSides.fold(fn(n)=>n>=4 && n<=256,fn(u)=>true);
    if !ring(points,3,4096) || !is_finite(margin) || margin<0f64 || margin>1e4f64 || !allowed {
        return Err("A clearance footprint needs finite XZ samples and a nonnegative margin");
    }
    let outline=hull(points);
    if length(outline)<3 {return Err("A clearance footprint needs noncollinear samples");}
    return Ok(simplify(expand(outline,margin),maxSides.fold(fn(n)=>n,fn(u)=>0)));
}

pub fn elevationFrame(drift:p.UV,datum:f64)->Result<plan.Frame,String> {
    if !valid(drift) || !scalar(datum) {return Err("An elevation frame needs finite drift and datum");}
    return Ok(plan.frame(drift,datum));
}
pub fn prismFootprint(f:plan.Frame,outline:List<p.UV>,low:f64,high:f64,margin:f64,maxSides:Option<u32>)->Result<List<p.UV>,String> {
    if !ring(outline,3,2048) || !scalar(low) || !scalar(high) || low>high {
        return Err("Frame footprints need a bounded ring and ordered heights");
    }
    return convexFootprint(plan.sweep(f,outline,low,high),margin,maxSides);
}
pub fn grade(f:plan.Frame,limit:f64)->Result<f64,String> {
    if !is_finite(limit) || limit<=0f64 {return Err("Frame grade must be positive and finite");}
    return Ok(plan.grade(f,limit));
}
