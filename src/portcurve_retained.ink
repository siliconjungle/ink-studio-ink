module StudioRetainedSplines;
import "rig.ink" as r;
import "js_math.ink" as math;
import "js_number.ink" as js;
import "portcurve_neural.ink" as hashes;

fn vec(a:List<f64>)->r.Point {return r.point(a.at_or(0,0f64),a.at_or(1,0f64),a.at_or(2,0f64));}
fn xyz(p:r.Point)->List<f64> {return [p.x,p.y,p.z];}
fn len(p:r.Point)->f64 {return math.hypot_all(xyz(p));}
fn mix(a:f64,b:f64,t:f64)->f64 {return a+(b-a)*t;}
fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
fn bound(x:f64,hi:f64)->f64 {return math.max(0f64,math.min(hi,x));}
pub fn revisionChunk(prior:List<u32>,units:List<u32>)->List<u32> {
    return [prior.at_or(0,0)+length(units),hashes.signature(units,prior.at_or(1,2166136261)),hashes.signature(units,prior.at_or(2,2654435769))];
}
pub fn revision(units:List<u32>)->List<u32> {return revisionChunk([],units);}
record Control {position:List<f64>,inHandle:List<f64>,outHandle:List<f64>,radius:f64,tilt:f64,}
record Net {a:r.Point,b:r.Point,c:r.Point,d:r.Point,r0:f64,r1:f64,t0:f64,t1:f64,}
fn control(a:Control,b:Control)->Net {
    let p=vec(a.position);
    let q=vec(b.position);
    return Net{a:p,b:r.add(p,vec(a.outHandle)),c:r.add(q,vec(b.inHandle)),d:q,r0:a.radius,r1:b.radius,t0:a.tilt,t1:b.tilt};
}
pub fn nets(points:List<Control>,closed:Bool)->List<Net> {
    var result:Buffer<Net>=Buffer.empty();
    for i in buffer_fill(length(points),0).freeze().map_indexed(fn(j)=>fn(x)=>j) {
        if closed || i+1<length(points) {
            let empty=Control{position:[],inHandle:[],outHandle:[],radius:0f64,tilt:0f64};
            result=result.push(control(points.at_or(i,empty),points.at_or(rem_or(i+1,length(points),0),empty)));
        }
    }
    return result.freeze();
}
pub fn cubic(net:Net,t:f64)->List<f64> {
    let u=1f64-t;
    let a=r.scale(net.a,math.pow(u,3f64));
    let b=r.scale(net.b,3f64*u*u*t);
    let c=r.scale(net.c,3f64*u*t*t);
    return xyz(r.add(r.add(r.add(a,b),c),r.scale(net.d,math.pow(t,3f64))));
}
record Split {left:List<f64>,right:List<f64>,middle:Control,}
pub fn split(a:Control,b:Control,t:f64)->Split {
    let net=control(a,b);
    let q0=lerp(net.a,net.b,t);
    let q1=lerp(net.b,net.c,t);
    let q2=lerp(net.c,net.d,t);
    let r0=lerp(q0,q1,t);
    let r1=lerp(q1,q2,t);
    let p=lerp(r0,r1,t);
    let middle=Control{position:xyz(p),inHandle:xyz(r.sub(r0,p)),outHandle:xyz(r.sub(r1,p)),
        radius:mix(a.radius,b.radius,t),tilt:mix(a.tilt,b.tilt,t)};
    return Split{left:xyz(r.sub(q0,net.a)),right:xyz(r.sub(q2,net.d)),middle:middle};
}
record Section {lengths:List<f64>,parameters:List<f64>,}
pub fn section(points:List<List<f64>>,parameters:List<f64>,index:f64,n:f64)->Section {
    var lengths:Buffer<f64>=Buffer.empty();
    lengths=lengths.push(0f64);
    var total:f64=0f64;
    var previous:r.Point=vec(points.at_or(0,[]));
    for row in points.drop(1) {
        let p=vec(row);
        total=total+len(r.sub(p,previous));
        lengths=lengths.push(total);
        previous=p;
    }
    return Section{lengths:lengths.freeze(),parameters:parameters.map(fn(t)=>(index+t)/n)};
}
pub fn bracket(values:List<f64>,x:f64)->u32 {
    var lo:u32=0;
    var hi:u32=length(values)-1;
    for i in 0..16 {
        if hi>lo+1 {
            let mid=quot_or(lo+hi,2,0);
            if values.at_or(mid,0f64)<=x {lo=mid;} else {hi=mid;}
        }
    }
    return lo;
}
fn lookup(xs:List<f64>,ys:List<f64>,x:f64)->f64 {
    let i=bracket(xs,x);
    let a=xs.at_or(i,0f64);
    return mix(ys.at_or(i,0f64),ys.at_or(i+1,0f64),(x-a)/(xs.at_or(i+1,0f64)-a));
}
record Anchor {station:f64,p:List<f64>,radius:f64,tilt:f64,}
pub fn anchor(net:Net,parameters:List<f64>,lengths:List<f64>,start:f64,total:f64,t:f64)->Anchor {
    let distance=start+lookup(parameters,lengths,t);
    return Anchor{station:bound(distance/total,1f64),p:cubic(net,t),radius:mix(net.r0,net.r1,t),tilt:mix(net.t0,net.t1,t)};
}
pub fn localTime(parameters:List<f64>,lengths:List<f64>,distance:f64,start:f64,size:f64)->f64 {
    return lookup(lengths,parameters,bound(distance-start,size));
}
pub fn profile(distance:f64,size:f64,total:f64,closed:Bool)->f64 {
    let d=if closed {js.remainder(js.remainder(distance,size)+size,size)} else {distance};
    return d/size*total;
}
pub fn radius(net:Net,t:f64)->f64 {return mix(net.r0,net.r1,t);}
pub fn tilt(net:Net,t:f64)->f64 {return mix(net.t0,net.t1,t);}
pub fn rotate(n:List<f64>,b:List<f64>,angle:f64)->List<f64> {
    return xyz(r.add(r.scale(vec(n),math.cos(angle)),r.scale(vec(b),math.sin(angle))));
}
record Basis {pivot:r.Point,along:r.Point,normal:r.Point,binormal:r.Point,curvature:f64,}
record Frame {position:r.Point,tangent:r.Point,radial:r.Point,stretch:f64,}
fn bentFrame(b:Basis,p:r.Point)->Frame {
    let d=r.sub(p,b.pivot);
    let s=r.dot(d,b.along);
    let offset=r.dot(d,b.normal);
    let theta=s*b.curvature;
    let sn=math.sin(theta);
    let cs=math.cos(theta);
    let tangent=r.add(r.scale(b.along,cs),r.scale(b.normal,sn));
    let radial=r.sub(r.scale(b.normal,cs),r.scale(b.along,sn));
    let forward=if theta==0f64 {s} else {s*sn/theta};
    let half=math.sin(theta/2f64);
    let inward=if theta==0f64 {0f64} else {2f64*s*(half*half)/theta};
    let extra=r.add(r.scale(radial,offset),r.scale(b.binormal,r.dot(d,b.binormal)));
    let position=r.add(b.pivot,r.add(r.scale(b.along,forward),r.add(r.scale(b.normal,inward),extra)));
    return Frame{position:position,tangent:tangent,radial:radial,stretch:1f64-b.curvature*offset};
}
fn direction(b:Basis,f:Frame,v:r.Point,stretch:f64)->List<f64> {
    return xyz(r.add(r.scale(f.tangent,r.dot(v,b.along)*stretch),
        r.add(r.scale(f.radial,r.dot(v,b.normal)),r.scale(b.binormal,r.dot(v,b.binormal)))));
}
fn bendControl(b:Basis,p:Control)->Control {
    let f=bentFrame(b,vec(p.position));
    return Control{position:xyz(f.position),inHandle:direction(b,f,vec(p.inHandle),f.stretch),
        outHandle:direction(b,f,vec(p.outHandle),f.stretch),radius:p.radius,tilt:p.tilt};
}
record Pose {points:List<Control>,up:List<f64>,}
pub fn bend(points:List<Control>,pivot:List<f64>,along:List<f64>,normal:List<f64>,binormal:List<f64>,up:List<f64>,angle:f64,size:f64)->Pose {
    let b=Basis{pivot:vec(pivot),along:vec(along),normal:vec(normal),binormal:vec(binormal),curvature:angle/size};
    let first=points.at_or(0,Control{position:[],inHandle:[],outHandle:[],radius:0f64,tilt:0f64});
    let f=bentFrame(b,vec(first.position));
    return Pose{points:points.map(fn(p)=>bendControl(b,p)),up:direction(b,f,vec(up),1f64)};
}

record Samples {points:List<List<f64>>,parameters:List<f64>,limited:Bool,}
record Rail {starts:List<f64>,lengths:List<List<f64>>,parameters:List<f64>,knots:List<List<f64>>,breaks:List<f64>,limited:Bool,}
fn offsets(lengths:List<List<f64>>)->List<f64> {
    var starts:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    for row in lengths {
        starts=starts.push(total);
        total=total+row.at_or(length(row)-1,0f64);
    }
    starts=starts.push(total);
    return starts.freeze();
}
fn joinPoints(samples:List<Samples>)->List<List<f64>> {
    var knots:Buffer<List<f64>>=Buffer.empty();
    var skip:u32=0;
    for sample in samples {
        for p in sample.points.drop(skip) {knots=knots.push(p);}
        skip=1;
    }
    return knots.freeze();
}
fn joinTime(rows:List<Section>)->List<f64> {
    var parameters:Buffer<f64>=Buffer.empty();
    var skip:u32=0;
    for row in rows {
        for t in row.parameters.drop(skip) {parameters=parameters.push(t);}
        skip=1;
    }
    return parameters.freeze();
}
pub fn assemble(samples:List<Samples>)->Rail {
    let n=f64_from_u32(length(samples));
    let rows=samples.map_indexed(fn(i)=>fn(s)=>section(s.points,s.parameters,f64_from_u32(i),n));
    let lengths=rows.map(fn(row)=>row.lengths);
    let starts=offsets(lengths);
    let breaks=starts.map_indexed(fn(i)=>fn(t)=>f64_from_u32(i)/n);
    var limited:Bool=false;
    for sample in samples {limited=limited || sample.limited;}
    return Rail{starts:starts,lengths:lengths,parameters:joinTime(rows),knots:joinPoints(samples),breaks:breaks,limited:limited};
}
record Address {index:u32,t:f64,}
pub fn address(u:f64,n:f64)->Address {
    let x=bound(u,1f64)*n;
    let i=math.min(n-1f64,floor(x));
    return Address{index:js.uint32(i),t:x-i};
}
pub fn budget(n:f64)->f64 {return math.min(128f64,floor(4096f64/n));}
pub fn distance(a:List<f64>,b:List<f64>)->f64 {return len(r.sub(vec(a),vec(b)));}
pub fn magnitude(v:List<f64>)->f64 {return len(vec(v));}
pub fn cross(a:List<f64>,b:List<f64>)->List<f64> {return xyz(r.cross(vec(a),vec(b)));}
pub fn anchors(net:Net,parameters:List<f64>,lengths:List<f64>,start:f64,total:f64,times:List<f64>)->List<Anchor> {
    return times.map(fn(t)=>anchor(net,parameters,lengths,start,total,t));
}
pub fn displacements(before:List<List<f64>>,after:List<List<f64>>)->List<f64> {
    return before.map_indexed(fn(i)=>fn(p)=>distance(p,after.at_or(i,[])));
}
fn normalize(p:r.Point)->r.Point {
    let d=len(p);
    if d<=0.000000001f64 {return r.point(0f64,1f64,0f64);}
    return r.point(p.x/d,p.y/d,p.z/d);
}
record Axes {along:List<f64>,normal:List<f64>,binormal:List<f64>,valid:Bool,}
pub fn axes(axis:List<f64>,toward:List<f64>)->Axes {
    let along=normalize(vec(axis));
    let side=r.cross(along,normalize(vec(toward)));
    let binormal=normalize(side);
    return Axes{along:xyz(along),normal:xyz(r.cross(binormal,along)),binormal:xyz(binormal),valid:len(side)>=0.00000001f64};
}
