module StudioGeometryPlans;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as order;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_math.ink" as math;

fn eps()->f64 {return 1e-9f64;}
fn close(a:p.UV,b:p.UV)->Bool {return math.hypot(a.x-b.x,a.y-b.y)<=eps();}
fn vec(a:r.Point)->p.UV {return p.uv(a.x,a.z);}
fn dot(a:p.UV,b:p.UV)->f64 {return a.x*b.x+a.y*b.y;}
fn cross(a:p.UV,b:p.UV)->f64 {return a.x*b.y-a.y*b.x;}
fn sub(a:p.UV,b:p.UV)->p.UV {return p.uv(a.x-b.x,a.y-b.y);}
fn add(a:p.UV,b:p.UV)->p.UV {return p.uv(a.x+b.x,a.y+b.y);}
fn size(a:p.UV)->f64 {return math.hypot(a.x,a.y);}
fn next(row:List<p.UV>,i:u32)->p.UV {return p.get(row,rem_or(i+1,length(row),0));}
fn reverse(points:List<p.UV>)->List<p.UV> {
    return points.map_indexed(fn(i)=>fn(v)=>p.get(points,length(points)-1-i));
}
fn compact(points:List<p.UV>)->List<p.UV> {
    let ids=p.indices(length(points)).filter(fn(i)=>i==0||!close(p.get(points,i),p.get(points,i-1)));
    let out=ids.map(fn(i)=>p.get(points,i));
    let n=length(out);
    return if n>1 && close(p.get(out,0),p.get(out,n-1)) {out.take(n-1)} else {out};
}
fn area(points:List<p.UV>)->f64 {
    let base=p.get(points,0);
    var sum:f64=0f64;
    var i:u32=1;
    for q in points.drop(2) {
        sum=sum+p.turn(base,p.get(points,i),q);
        i=i+1;
    }
    return sum;
}
record Ring { points:List<p.UV>,error:String, }
fn reject(message:String)->Ring {return Ring{points:[],error:message};}
fn side(a:p.UV,d:p.UV,step:f64,q:p.UV)->f64 {return cross(d,sub(q,a))/step;}
pub fn normalize(raw:List<p.UV>)->Ring {
    let cleaned=compact(raw);
    let signed=area(cleaned);
    if !is_finite(signed)||math.abs(signed)<=eps()*eps() {return reject("Convex plans need a nonzero area");}
    let points=if signed<0f64 {reverse(cleaned)} else {cleaned};
    var valid:Bool=true;
    var i:u32=0;
    for a in points {
        let d=sub(next(points,i),a);
        let step=size(d);
        for q in points {if side(a,d,step,q)< -eps() {valid=false;}}
        i=i+1;
    }
    return if valid {Ring{points:points,error:""}} else {reject("Plans must be convex")};
}
fn clip(points:List<p.UV>,a:p.UV,b:p.UV)->List<p.UV> {
    let d=sub(b,a);
    let step=size(d);
    var kept:Buffer<p.UV>=Buffer.empty();
    var i:u32=0;
    for q in points {
        let end=next(points,i);
        let first=side(a,d,step,q);
        let last=side(a,d,step,end);
        if first>= -eps() {kept=kept.push(q);}
        if (first>= -eps())!=(last>= -eps()) {
            let t=math.max(0f64,math.min(1f64,first/(first-last)));
            kept=kept.push(p.uv(q.x+t*(end.x-q.x),q.y+t*(end.y-q.y)));
        }
        i=i+1;
    }
    return compact(kept.freeze());
}
pub fn intersect(subject:List<p.UV>,boundary:List<p.UV>)->List<p.UV> {
    let points=repeat_until(length(boundary),subject,fn(row)=>length(row)<3,
        fn(i)=>fn(row)=>clip(row,p.get(boundary,i),next(boundary,i)));
    return if length(points)>=3&&area(points)>eps()*eps() {points} else {[]};
}

// Convex hulls for clearance planning collapse adjacent, almost identical
// samples and discard collinear interior sites on both chains.
record Chain { data:Buffer<p.UV>,used:u32,done:Bool, }
fn pop(chain:Chain,q:p.UV)->Chain {
    let n=chain.used;
    let a=chain.data.at_or(n-2,q);
    let b=chain.data.at_or(n-1,q);
    return if p.turn(a,b,q)<=0f64 {Chain{..chain,used:n-1}} else {Chain{..chain,done:true}};
}
fn push(chain:Chain,q:p.UV)->Chain {
    let n=chain.used;
    let top=repeat_until(n,chain,fn(s)=>s.used<2||s.done,fn(i)=>fn(s)=>pop(s,q));
    let k=top.used;
    return Chain{data:top.data.set(k,q),used:k+1,done:false};
}
fn half(points:List<p.UV>)->List<p.UV> {
    let empty=Chain{data:buffer_fill(length(points),p.uv(0f64,0f64)),used:0,done:false};
    let result=foldl(points,empty,fn(q)=>fn(s)=>push(s,q));
    return result.data.freeze().take(result.used-1);
}
fn apart(a:p.UV,b:p.UV)->Bool {
    let d=sub(b,a);
    return dot(d,d)>eps()*eps();
}
fn hull(points:List<p.UV>)->List<p.UV> {
    let rows=order.order(points.map(fn(q)=>q.y)).map(fn(i)=>p.get(points,i));
    let sorted=order.order(rows.map(fn(q)=>q.x)).map(fn(i)=>p.get(rows,i));
    let kept=p.indices(length(points)).filter(fn(i)=>i==0||apart(p.get(sorted,i),p.get(sorted,i-1)));
    let distinct=kept.map(fn(i)=>p.get(sorted,i));
    if length(distinct)<2 {return [];}
    return half(distinct).concat(half(reverse(distinct)));
}
fn dilate(outline:List<p.UV>,margin:f64)->List<p.UV> {
    if margin==0f64 {return outline;}
    let d=margin*(sqrt(2f64)-1f64);
    let offsets=[p.uv(-margin,-d),p.uv(-margin,d),p.uv(-d,-margin),p.uv(-d,margin),
        p.uv(margin,-d),p.uv(margin,d),p.uv(d,-margin),p.uv(d,margin)];
    var cloud:Buffer<p.UV>=Buffer.empty();
    for q in outline {for delta in offsets {cloud=cloud.push(add(q,delta));}}
    return hull(cloud.freeze());
}
record Support { n:p.UV,offset:f64, }
fn support(points:List<p.UV>,i:u32,n:u32)->Support {
    let angle=r.tau()*f64_from_u32(i)/f64_from_u32(n);
    let normal=p.uv(math.cos(angle),math.sin(angle));
    let max=foldl(points,-math.infinity(),fn(q)=>fn(v)=>math.max(v,dot(q,normal)));
    return Support{n:normal,offset:max+1e-11f64*(1f64+math.abs(max))};
}
fn corner(a:Support,b:Support)->p.UV {
    let det=cross(a.n,b.n);
    return p.uv((a.offset*b.n.y-a.n.y*b.offset)/det,(a.n.x*b.offset-a.offset*b.n.x)/det);
}
pub fn footprint(points:List<p.UV>,margin:f64,sides:u32)->Ring {
    let outline=hull(points);
    if length(outline)<3 {return reject("A clearance footprint needs noncollinear samples");}
    let expanded=dilate(outline,margin);
    if sides==0||length(expanded)<=sides {return Ring{points:expanded,error:""};}
    let planes=p.indices(sides).map(fn(i)=>support(expanded,i,sides));
    let vertices=planes.map_indexed(fn(i)=>fn(a)=>corner(a,planes.at_or(rem_or(i+1,sides,0),a)));
    return Ring{points:hull(vertices),error:""};
}

record Frame { drift:p.UV,datum:f64,speed:f64, }
pub fn frame(drift:p.UV,datum:f64)->Frame {return Frame{drift:drift,datum:datum,speed:size(drift)};}
pub fn project(f:Frame,q:r.Point)->r.Point {
    return r.point(q.x-(q.y-f.datum)*f.drift.x,q.y,q.z-(q.y-f.datum)*f.drift.y);
}
pub fn lift(f:Frame,q:r.Point)->r.Point {
    return r.point(q.x+(q.y-f.datum)*f.drift.x,q.y,q.z+(q.y-f.datum)*f.drift.y);
}
pub fn grade(f:Frame,limit:f64)->f64 {return limit/(1f64+limit*f.speed);}
pub fn sweep(f:Frame,points:List<p.UV>,low:f64,high:f64)->List<p.UV> {
    var out:Buffer<p.UV>=Buffer.empty();
    for q in points {
        out=out.push(vec(project(f,r.point(q.x,low,q.y))));
        out=out.push(vec(project(f,r.point(q.x,high,q.y))));
    }
    return out.freeze();
}
