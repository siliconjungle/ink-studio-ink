module StudioRouteMotion;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as js;

record Motion {valid:Bool,axes:r.Matrix,offset:r.Point,}
record Range {far:u32,run:f64,}
record Sample {distance:f64,t:f64,lap:f64,ahead:f64,behind:f64,ended:Bool,}
record Basis {forward:r.Point,side:r.Point,up:r.Point,}

fn norm(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
pub fn distance(a:r.Point,b:r.Point)->f64 {return norm(r.sub(a,b));}
fn lengthXZ(p:r.Point)->f64 {return m.hypot_all([p.x,p.z]);}
fn farthest(points:List<r.Point>,a:r.Point)->Range {
    var result:Range=Range{far:0,run:0f64};
    var i:u32=0;
    for p in points {
        let d=lengthXZ(r.sub(p,a));
        if d>result.run {result=Range{far:i,run:d};}
        i=i+1;
    }
    return result;
}
fn rotation(c:f64,s:f64)->r.Matrix {
    return r.axes(r.point(c,0f64,s),r.point(0f64,1f64,0f64),r.point(s*(-1f64),0f64,c));
}
fn fit(p:r.Point,q:r.Point,run:f64,tol:f64)->r.Matrix {
    if run<=tol {return rotation(1f64,0f64);}
    let ax=p.x/run;
    let az=p.z/run;
    let len=lengthXZ(q);
    return rotation((ax*q.x+az*q.z)/len,(az*q.x-ax*q.z)/len);
}
fn matches(before:List<r.Point>,after:List<r.Point>,axes:r.Matrix,offset:r.Point,tol:f64)->Bool {
    var valid:Bool=true;
    var i:u32=0;
    for p in before {
        let q=r.add(r.apply(axes,p),offset);
        valid=valid && distance(q,after.at_or(i,r.zero()))<=tol;
        i=i+1;
    }
    return valid;
}
pub fn upright(before:List<r.Point>,after:List<r.Point>,tol:f64)->Motion {
    let a=before.at_or(0,r.zero());
    let b=after.at_or(0,r.zero());
    let segment=farthest(before,a);
    let p=r.sub(before.at_or(segment.far,a),a);
    let q=r.sub(after.at_or(segment.far,b),b);
    let len=lengthXZ(q);
    if segment.run>tol && (len==0f64 || m.abs(len-segment.run)>tol) {
        return Motion{valid:false,axes:rotation(1f64,0f64),offset:r.zero()};
    }
    let axes=fit(p,q,segment.run,tol);
    let offset=r.sub(b,r.apply(axes,a));
    return Motion{valid:matches(before,after,axes,offset,tol),axes:axes,offset:offset};
}
fn along(d:f64,len:f64,loop:Bool)->f64 {
    return if loop {js.remainder(js.remainder(d,len)+len,len)} else {m.max(0f64,m.min(len,d))};
}
pub fn sample(distance:f64,direction:f64,len:f64,loop:Bool,lookAhead:f64)->Sample {
    let look=m.min(lookAhead,len*0.24f64);
    let d=along(distance,len,loop);
    let ahead=along(d+look*0.74f64*direction,len,loop)/len;
    let behind=along(d-look*0.26f64*direction,len,loop)/len;
    let ended=!loop && (if direction==1f64 {distance>=len} else {distance<=0f64});
    return Sample{distance:d,t:d/len,lap:if loop {floor(distance/len)} else {0f64},ahead:ahead,behind:behind,ended:ended};
}
pub fn usable(p:r.Point)->Bool {
    let d=norm(p);
    return d>0.00000001f64 && d<1f64/0f64;
}
pub fn unit(p:r.Point)->r.Point {
    let n=norm(p);
    return if n>0.000000001f64 {r.point(p.x/n,p.y/n,p.z/n)} else {r.point(0f64,1f64,0f64)};
}
pub fn heading(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn basis(up:r.Point,heading:r.Point,direction:f64)->Basis {
    let forward=unit(r.scale(heading,direction));
    let cross=r.cross(up,forward);
    let alternate=if m.abs(forward.x)<0.8f64 {r.point(1f64,0f64,0f64)} else {r.point(0f64,0f64,1f64)};
    let side=unit(if norm(cross)<0.00000001f64 {r.cross(alternate,forward)} else {cross});
    return Basis{forward:forward,side:side,up:r.cross(forward,side)};
}
