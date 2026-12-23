module StudioCurveDrivers;
import "geometry_math.ink" as m;
import "rig.ink" as r;
import "js_number.ink" as n;

pub fn blend(a:List<f64>,b:List<f64>,w:f64)->List<f64> {
    return a.map_indexed(fn(i)=>fn(x)=>x+(b.at_or(i,0f64)-x)*w);
}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn transform(a:r.Matrix,p:r.Point)->r.Point {return r.apply(a,p);}
pub fn normal(a:r.Matrix,p:r.Point)->r.Point {
    let t=if m.abs(m.det(a))>1e-8f64 { r.transpose(m.inv(a)) } else {a};
    return m.norm(r.apply(t,p),p);
}
pub fn unit(p:r.Point,fallback:r.Point)->r.Point {return m.norm(p,fallback);}
pub fn nonzero(p:r.Point)->Bool {return m.len(p)>1e-8f64;}
pub fn offset(p:r.Point,normal:r.Point,d:f64)->r.Point {return m.mad(p,normal,d);}
pub fn midpoint(a:f64,b:f64)->f64 {return (a+b)*0.5f64;}
pub fn scalar(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
pub fn finite(x:f64,lo:f64,hi:f64)->Bool {return is_finite(x)&&x>=lo&&x<=hi;}
pub fn refine(u:f64,v:f64,a:r.Point,b:r.Point,mid:r.Point,na:r.Point,nb:r.Point,tolerance:f64)->Bool {
    if m.abs(u)>0.0625f64||m.abs(v)>0.0625f64 {return true;}
    return m.dist(mid,m.lerp(a,b,0.5f64))>tolerance||r.dot(na,nb)<0.9848f64;
}
pub fn fraction(at:f64,lo:f64,hi:f64)->f64 {return (at-lo)/(hi-lo);}
pub fn bound(index:f64,count:f64)->Bool {return index<count;}
pub fn active(free:Bool,broken:Bool)->Bool {return free||!broken;}
pub fn close(count:f64,size:f64,loop:Bool)->Bool {return loop&&count+1f64==size;}
pub fn detailed(rig:Bool,bones:Bool,pose:Bool)->u32 {
    if rig {return 1;}
    if bones {return 2;}
    return if pose {3} else {0};
}
pub fn distance(a:r.Point,b:r.Point)->f64 {return m.dist(b,a);}
pub fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point {return m.lerp(a,b,t);}
pub fn stretch(p:r.Point)->f64 {return m.len(r.point(1f64,p.x/p.z,p.y/p.z));}
pub fn width(current:f64,radius:f64,magnification:f64,scale:f64)->f64 {
    return r.max(current,2f64*radius*magnification*scale);
}
pub fn spacing(current:f64,mag:f64,offset:f64,change:f64,shadow:Bool,scale:f64)->f64 {
    let deviation=r.max(offset,if shadow {m.abs(change)} else {change});
    return r.max(current,2f64*mag*deviation*scale);
}
fn weight(lo:f64,hi:f64,v:f64)->f64 {
    if v>=hi {return 1f64;}
    if v<=lo {return 0f64;}
    let t=(v-lo)/(hi-lo);
    return t*t*(3f64-2f64*t);
}
pub fn detail(a:f64,b:f64,c:f64,d:f64,width:f64,spacing:f64)->f64 {
    return n.round(16f64*r.max(weight(a,b,width),weight(c,d,spacing)));
}
record Span {first:f64,end:f64,}
record Mark {first:f64,end:f64,code:f64,proxy:Bool,hide:Bool,}
record Stats {groups:f64,grouped:f64,blending:f64,individual:f64,proxySpans:f64,replacedSpans:f64,}
record Decision {grouped:f64,requested:f64,stats:Stats,marks:List<Mark>,}
pub fn decision(request:f64,held:Bool,proxy:Span,detailRows:List<Span>,prior:Stats)->Decision {
    let step=if held {16f64} else {request};
    let active=step!=16f64;
    let hidden=step==0f64;
    var marks:Buffer<Mark>=Buffer.empty();
    var replaced:f64=prior.replacedSpans;
    if active {
        marks=marks.push(Mark{first:proxy.first,end:proxy.end,code:-step,proxy:true,hide:false});
        for row in detailRows {
            marks=marks.push(Mark{first:row.first,end:row.end,code:step,proxy:false,hide:hidden});
            if hidden {replaced=replaced+(row.end-row.first);}
        }
    }
    let stats=Stats{groups:prior.groups+1f64,grouped:prior.grouped+(if hidden {1f64} else {0f64}),
        blending:prior.blending+(if active&&!hidden {1f64} else {0f64}),individual:prior.individual+(if active {0f64} else {1f64}),
        proxySpans:prior.proxySpans+(if active {proxy.end-proxy.first} else {0f64}),replacedSpans:replaced};
    return Decision{grouped:1f64-step/16f64,requested:1f64-request/16f64,stats:stats,marks:marks.freeze()};
}
