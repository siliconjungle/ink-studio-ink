module StudioStrandAuthor;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;
import "js_number.ink" as n;

record Path { lengths:List<f64>, total:f64, }
pub fn path(points:List<r.Point>)->Path {
    var previous:r.Point=points.at_or(0,r.zero());
    var lengths:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    var first:Bool=true;
    for p in points {
        if !first {
            let span=m.dist(previous,p);
            lengths=lengths.push(span);
            if span>=1e-7f64 {total=total+span;}
        }
        first=false;
        previous=p;
    }
    return Path{lengths:lengths.freeze(),total:total};
}
// Merge the ordered profile cuts and age samples into each physical segment.
record Cut {previous:f64,next:f64,middle:f64,arc:f64,u:f64,start:f64,end:f64,}
record Cursor {cuts:Buffer<Cut>,index:u32,age:f64,previous:f64,}
record Plan {cuts:List<Cut>,index:u32,}
record Segment {distance:f64,span:f64,total:f64,ages:f64,end:f64,}
fn advance(s:Segment,stops:List<f64>,state:Cursor)->Cursor {
    let stop=stops.at_or(state.index,2f64);
    let profile=if stop<s.end-1e-12f64 {(stop*s.total-s.distance)/s.span} else {1f64};
    let age=state.age/s.ages;
    let next=r.min(profile,age);
    let middle=(state.previous+next)/2f64;
    let arc=s.distance+s.span*middle;
    let cut=Cut{previous:state.previous,next:next,middle:middle,arc:arc,u:arc/s.total,
        start:(s.distance+state.previous*s.span)/s.total,end:(s.distance+next*s.span)/s.total};
    return Cursor{cuts:state.cuts.push(cut),index:if next==profile&&profile<1f64 {state.index+1} else {state.index},
        age:if next==age {state.age+1f64} else {state.age},previous:next};
}
pub fn plan(distance:f64,span:f64,total:f64,stops:List<f64>,index:u32,ages:f64,budget:u32)->Plan {
    let s=Segment{distance:distance,span:span,total:total,ages:ages,end:(distance+span)/total};
    let start=distance/total+1e-12f64;
    let first=repeat_until(length(stops),index,fn(i)=>stops.at_or(i,2f64)>start,fn(k)=>fn(i)=>i+1);
    let initial=Cursor{cuts:Buffer.empty(),index:first,age:1f64,previous:0f64};
    let result=repeat_until(budget+1,initial,fn(q)=>q.previous>=1f64,fn(k)=>fn(q)=>advance(s,stops,q));
    return Plan{cuts:result.cuts.freeze(),index:result.index};
}
pub fn ageParts(dt:f64,life:f64,samples:f64)->f64 {return r.max(1f64,ceil(dt/life*samples));}
pub fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn smooth(x:f64)->f64 {
    let u=r.min(1f64,r.max(0f64,x));
    return u*u*(3f64-2f64*u);
}
pub fn size(radius:f64,taper:f64,tip:f64,spread:f64)->f64 {return r.min(100f64,radius*taper*tip*spread);}
pub fn opacity(base:f64,fade:f64,density:f64,hard:Bool)->f64 {
    if fade==1f64&&density==1f64 {return base;}
    if hard {return fade*(1f64-math.pow(1f64-base,density));}
    return -math.expm1(math.log1p(-r.min(0.999f64,base))*fade*density);
}
pub fn rgb(c:r.Point)->f64 {return (c.x*256f64+c.y)*256f64+c.z;}
fn rounded(c:r.Point)->r.Point {return r.point(n.round(c.x),n.round(c.y),n.round(c.z));}
pub fn tint(role:r.Point,color:r.Point,multiply:Bool)->r.Point {
    if !multiply {return rounded(role);}
    return rounded(r.point(role.x*color.x/255f64,role.y*color.y/255f64,role.z*color.z/255f64));
}
pub fn pigment(a:r.Point,b:r.Point,t:f64)->r.Point {return rounded(m.lerp(a,b,t));}
pub fn finish(rough:f64,c:r.Point,gain:f64)->List<f64> {
    return [rough+1f64,c.x*gain/255f64,c.y*gain/255f64,c.z*gain/255f64];
}
pub fn major(direction:r.Point,axis:r.Point,angle:f64)->r.Point {
    let p=m.mad(direction,axis,-r.dot(direction,axis));
    let ref=if m.abs(axis.y)<0.9f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let v=if m.len(p)>1e-7f64 {p} else {m.mad(ref,axis,-r.dot(ref,axis))};
    let a=m.unit(v);
    return m.mad(r.scale(a,m.cos(angle)),r.cross(axis,a),m.sin(angle));
}
pub fn continues(position:r.Point,normal:r.Point,p:r.Point)->Bool {
    let d=r.sub(p,position);
    let epsilon=1e-8f64*r.max(1f64,m.len(d));
    return r.dot(normal,d)>=-epsilon&&m.len(r.cross(normal,d))<=epsilon;
}
record Pose {ends:List<r.Point>,lengths:List<f64>,}
pub fn pose(points:List<r.Point>)->Pose {
    let count=length(points);
    let empty:Buffer<r.Point>=Buffer.empty();
    let ends=repeat_until(count,empty,fn(out)=>false,fn(i)=>fn(out)=>
        if i==0 {out} else {out.push(r.sub(points.at_or(i,r.zero()),points.at_or(i-1,r.zero())))});
    let list=ends.freeze();
    return Pose{ends:list,lengths:list.map(fn(p)=>m.len(p))};
}
record Span {from:r.Point,to:r.Point,hidden:Bool,axis:r.Point,middle:f64,}
pub fn placement(p:r.Point,d:r.Point,span:f64,first:f64,last:f64,active:Bool)->Span {
    let a=m.mad(p,d,first);
    let b=m.mad(p,d,last);
    return Span{from:a,to:b,hidden:!active||m.dist(a,b)<1e-7f64,
        axis:if span==0f64 {r.zero()} else {r.scale(d,1f64/span)},middle:(first+last)/2f64};
}

// Authoring edits use [0,1] arc fractions. IEEE positive bit patterns have
// the same order as those fractions, so no lossy integer quantisation is needed.
record Cap {kind:u32,span:f64,}
record Join {at:f64,span:f64,gap:Bool,spread:f64,strength:f64,}
record Interval {lo:f64,hi:f64,}
record Run {from:f64,to:f64,bluntStart:Bool,bluntEnd:Bool,}
record Edits {runs:List<Run>,stops:List<f64>,}
fn subdivide(cuts:Buffer<u64>,a:f64,b:f64)->Buffer<u64> {
    var out:Buffer<u64>=cuts;
    for i in 0..25 {out=out.push(f64_bits(a+(b-a)*f64_from_u32(i)/24f64));}
    return out;
}
fn complement(starts:List<u64>,gaps:List<Interval>,first:Cap,last:Cap,closed:Bool)->List<Run> {
    var runs:Buffer<Run>=Buffer.empty();
    var cursor:f64=0f64;
    for key in starts {
        let lo=f64_from_bits(key);
        if lo>cursor {
            runs=runs.push(Run{from:cursor,to:lo,bluntStart:cursor>0f64||(!closed&&first.kind==1),bluntEnd:true});
        }
        for gap in gaps {if gap.lo==lo {cursor=r.max(cursor,gap.hi);}}
    }
    if cursor<1f64 {
        runs=runs.push(Run{from:cursor,to:1f64,bluntStart:cursor>0f64||(!closed&&first.kind==1),bluntEnd:!closed&&last.kind==1});
    }
    return runs.freeze();
}
fn unique(values:List<u64>)->List<f64> {
    var last:f64=0f64;
    var out:Buffer<f64>=Buffer.empty();
    for key in values {
        let u=f64_from_bits(key);
        if u>last&&u<1f64 {out=out.push(u);last=u;}
    }
    return out.freeze();
}
pub fn edits(profile:List<f64>,joins:List<Join>,first:Cap,last:Cap,closed:Bool)->Edits {
    var cuts:Buffer<u64>=buffer(profile.map(fn(x)=>f64_bits(x)));
    var gaps:Buffer<Interval>=Buffer.empty();
    var keys:Buffer<u64>=Buffer.empty();
    let shifts=if closed {[-1f64,0f64,1f64]} else {[0f64]};
    for j in joins {
        for shift in shifts {
            let lo=r.max(0f64,j.at+shift-j.span/2f64);
            let hi=r.min(1f64,j.at+shift+j.span/2f64);
            if lo<hi {
                if j.gap {
                    gaps=gaps.push(Interval{lo:lo,hi:hi});
                    keys=keys.push(f64_bits(lo));
                    cuts=cuts.push(f64_bits(lo));
                    cuts=cuts.push(f64_bits(hi));
                } else {cuts=subdivide(cuts,lo,hi);}
            }
        }
    }
    let runs=complement(keys.freeze().sort(),gaps.freeze(),first,last,closed);
    if !closed {
        for run in runs {
            if run.from==0f64&&first.kind>=2 {cuts=subdivide(cuts,0f64,first.span);}
            if run.to==1f64&&last.kind>=2 {cuts=subdivide(cuts,1f64-last.span,1f64);}
        }
    }
    return Edits{runs:runs,stops:unique(cuts.freeze().sort())};
}
record Plane {point:r.Point,normal:r.Point,segment:u32,blend:f64,sign:f64,ok:Bool,}
pub fn boundary(knots:List<r.Point>,lengths:List<f64>,total:f64,u:f64,sign:f64)->Plane {
    let at=u*total;
    let tol=total*1e-12f64;
    var distance:f64=0f64;
    var i:u32=0;
    var chosen:Plane=Plane{point:r.zero(),normal:r.zero(),segment:0,blend:0f64,sign:sign,ok:false};
    for len in lengths {
        if !chosen.ok&&len>=1e-7f64 {
            let end=distance+len;
            let hit=if sign>0f64 {at<end-tol||end==total} else {at<=end+tol};
            if hit {
                let blend=m.clamp((at-distance)/len,0f64,1f64);
                let a=knots.at_or(i,r.zero());
                let b=knots.at_or(i+1,r.zero());
                chosen=Plane{point:m.lerp(a,b,blend),normal:m.mul(m.sub(b,a),sign/len),segment:i,blend:blend,sign:sign,ok:true};
            }
            distance=end;
        }
        i=i+1;
    }
    return chosen;
}
record Weights {tip:f64,fade:f64,spread:f64,density:f64,weights:List<f64>,}
fn capEffect(cap:Cap,d:f64,kind:u32,active:Bool)->f64 {
    return if active&&cap.kind==kind&&d<cap.span {smooth(d/cap.span)} else {1f64};
}
pub fn weights(u:f64,start:Bool,end:Bool,a:Cap,b:Cap,pools:List<Join>,closed:Bool)->Weights {
    let tip=capEffect(a,u,2,start&&!closed)*capEffect(b,1f64-u,2,end&&!closed);
    let fade=capEffect(a,u,3,start&&!closed)*capEffect(b,1f64-u,3,end&&!closed);
    var spread:f64=1f64;
    var density:f64=1f64;
    var values:Buffer<f64>=Buffer.empty();
    for pool in pools {
        let delta=m.abs(u-pool.at);
        let distance=if closed {r.min(delta,1f64-delta)} else {delta};
        let weight=smooth(1f64-2f64*distance/pool.span);
        spread=spread+weight*pool.spread;
        density=density+weight*pool.strength;
        values=values.push(weight);
    }
    return Weights{tip:tip,fade:fade,spread:spread,density:density,weights:values.freeze()};
}
pub fn gradient(side:r.Point,du:r.Point,dv:r.Point)->List<f64> {
    let aa=m.dot(du,du);
    let ab=m.dot(du,dv);
    let bb=m.dot(dv,dv);
    let det=aa*bb-ab*ab;
    if !(det>aa*bb*1e-10f64) {return [];}
    let a=m.dot(side,du);
    let b=m.dot(side,dv);
    return [(a*bb-b*ab)/det,(b*aa-a*ab)/det];
}
