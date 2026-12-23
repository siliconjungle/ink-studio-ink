module StudioGeometrySections;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as order;
import "geometry_spatial.ink" as spatial;
import "js_math.ink" as math;
import "js_number.ink" as number;

record Profile {outline:List<p.UV>,span:p.UV,frame:r.Transform,}
record Plane {point:r.Point,normal:r.Point,tolerance:f64,}
record Vertex {point:r.Point,side:f64,}
record PlaneSection {points:List<r.Point>,error:String,}
fn finite(v:r.Point)->Bool {return is_finite(v.x)&&is_finite(v.y)&&is_finite(v.z);}
fn vertex(frame:r.Transform,q:p.UV,z:f64,plane:Plane)->Vertex {
    let v=r.place(frame,r.point(q.x,q.y,z));
    return Vertex{point:v,side:r.dot(r.sub(v,plane.point),plane.normal)};
}
fn crossing(a:Vertex,b:Vertex,eps:f64,points:Buffer<r.Point>)->Buffer<r.Point> {
    if (a.side< -eps&&b.side>eps)||(b.side< -eps&&a.side>eps) {
        let t=1f64/(1f64+m.abs(b.side/a.side));
        return points.push(r.add(r.scale(a.point,1f64-t),r.scale(b.point,t)));
    }
    return points;
}
fn planeError(message:String)->PlaneSection {return PlaneSection{points:[],error:message};}
pub fn planeSection(s:Profile,plane:Plane)->PlaneSection {
    let size=m.len(plane.normal);
    if !is_finite(size)||size<1e-12f64 {return planeError("Profile section plane needs a nonzero normal");}
    let unit=Plane{..plane,normal:r.scale(plane.normal,1f64/size)};
    let top=s.outline.map(fn(q)=>vertex(s.frame,q,s.span.x,unit));
    let bottom=s.outline.map(fn(q)=>vertex(s.frame,q,s.span.y,unit));
    let eps=plane.tolerance;
    var points:Buffer<r.Point>=Buffer.empty();
    var valid:Bool=true;
    for v in top.concat(bottom) {
        if !finite(v.point)||!is_finite(v.side) {valid=false;}
        if m.abs(v.side)<=eps {points=points.push(m.mad(v.point,unit.normal,-v.side));}
    }
    if !valid {return planeError("Profile sections exceed their coordinate range");}
    let empty=Vertex{point:r.zero(),side:0f64};
    for i in p.indices(length(top)) {
        let j=rem_or(i+1,length(top),0);
        let a=top.at_or(i,empty);
        let b=bottom.at_or(i,empty);
        points=crossing(a,top.at_or(j,empty),eps,points);
        points=crossing(b,bottom.at_or(j,empty),eps,points);
        points=crossing(a,b,eps,points);
    }
    return PlaneSection{points:points.freeze(),error:""};
}

// Each inequality on the swept triangle becomes either a bound on the
// cylinder axis or a restriction on its angular coordinate. A triple holds
// the coefficients of 1, cos(u), sin(u) in that order.
record Cylinder {origin:r.Point,cosine:r.Point,sine:r.Point,axis:r.Point,}
record Wall {normal:r.Point,offset:f64,}
record Piece {lower:List<r.Point>,upper:List<r.Point>,station:List<r.Point>,valid:Bool,}
record Interval {low:r.Point,high:r.Point,min:f64,max:f64,active:Bool,}
record Band {min:p.UV,max:p.UV,}
record Section {pieces:List<Piece>,bands:List<Band>,error:String,}
fn eps()->f64 {return 1e-10f64;}
fn angle(t:f64)->f64 {return number.remainder(number.remainder(t,r.tau())+r.tau(),r.tau());}
fn evaluate(f:r.Point,u:f64)->f64 {return f.x+f.y*math.cos(u)+f.z*math.sin(u);}
fn roots(f:r.Point,out:Buffer<f64>)->Buffer<f64> {
    let size=math.hypot(f.y,f.z);
    if size==0f64||m.abs(f.x)>size {return out;}
    let phase=math.atan2(f.z,f.y);
    let delta=math.acos(-f.x/size);
    return out.push(angle(phase-delta)).push(angle(phase+delta));
}
fn extremum(f:r.Point,a:f64,b:f64,maximum:Bool)->f64 {
    let phase=angle(math.atan2(f.z,f.y)+(if maximum {0f64} else {r.pi()}));
    let x=evaluate(f,a);
    let y=evaluate(f,b);
    let edge=if maximum {math.max(x,y)} else {math.min(x,y)};
    if phase<a||phase>b {return edge;}
    let z=evaluate(f,phase);
    return if maximum {math.max(edge,z)} else {math.min(edge,z)};
}
fn interval(piece:Piece,u:f64)->Interval {
    var valid:Bool=true;
    for f in piece.station {if evaluate(f,u)>eps() {valid=false;}}
    var low:r.Point=r.zero();
    var high:r.Point=r.point(1f64,0f64,0f64);
    var a:f64=0f64;
    var b:f64=1f64;
    for f in piece.lower {
        let value=evaluate(f,u);
        if value>a {low=f;a=value;}
    }
    for f in piece.upper {
        let value=evaluate(f,u);
        if value<b {high=f;b=value;}
    }
    return Interval{low:low,high:high,min:a,max:b,active:valid&&b-a>eps()};
}
fn wall(a:p.UV,b:p.UV)->Wall {
    let normal=m.unit(r.point(b.y-a.y,a.x-b.x,0f64));
    return Wall{normal:normal,offset:r.dot(r.point(a.x,a.y,0f64),normal)};
}
fn walls(s:Profile,tri:p.Face)->List<Wall> {
    let a=p.get(s.outline,tri.a);
    let b=p.get(s.outline,tri.b);
    let c=p.get(s.outline,tri.c);
    return [wall(a,b),wall(b,c),wall(c,a),
        Wall{normal:r.point(0f64,0f64,-1f64),offset: -s.span.x},
        Wall{normal:r.point(0f64,0f64,1f64),offset:s.span.y}];
}
fn prism(c:Cylinder,walls:List<Wall>)->Piece {
    var lower:List<r.Point>=[r.zero()];
    var upper:List<r.Point>=[r.point(1f64,0f64,0f64)];
    var station:List<r.Point>=[];
    var valid:Bool=true;
    for w in walls {
        let n=w.normal;
        let terms=r.point(r.dot(n,c.origin)-w.offset,r.dot(n,c.cosine),r.dot(n,c.sine));
        let slope=r.dot(n,c.axis);
        let flat=m.abs(slope)<eps();
        let bound=if flat {terms} else {r.point(-terms.x/slope,-terms.y/slope,-terms.z/slope)};
        if !finite(bound)||!is_finite(slope) {valid=false;}
        if flat {station=station.concat([bound]);}
        else {if slope<0f64 {lower=lower.concat([bound]);} else {upper=upper.concat([bound]);}}
    }
    return Piece{lower:lower,upper:upper,station:station,valid:valid};
}

// Only pairwise bound intersections and stationary wall roots can change
// the active inequality. Between them one analytic interval is sufficient.
fn breaks(piece:Piece)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    values=values.push(0f64).push(r.tau());
    for f in piece.station {values=roots(f,values);}
    let bounds=piece.lower.concat(piece.upper);
    var i:u32=0;
    for a in bounds {
        i=i+1;
        for b in bounds.drop(i) {values=roots(r.sub(a,b),values);}
    }
    let keys=values.freeze();
    return order.order(keys).map(fn(k)=>keys.at_or(k,0f64));
}
fn segment(run:Interval,a:f64,b:f64)->Band {
    let lo=math.max(0f64,extremum(run.low,a,b,false));
    let hi=math.min(1f64,extremum(run.high,a,b,true));
    return Band{min:p.uv(a/r.tau(),lo),max:p.uv(b/r.tau(),hi)};
}
fn segments(pieces:List<Piece>)->List<Band> {
    var out:Buffer<Band>=Buffer.empty();
    for piece in pieces {
        let knots=breaks(piece);
        var a:f64=0f64;
        for b in knots.drop(1) {
            if b-a>=eps() {
                let run=interval(piece,(a+b)*0.5f64);
                if run.active {out=out.push(segment(run,a,b));}
            }
            a=b;
        }
    }
    return out.freeze();
}
fn blank()->Band {return Band{min:p.uv(0f64,0f64),max:p.uv(0f64,0f64)};}
fn merge(a:Band,b:Band,wrap:Bool)->Band {
    let end=if wrap {b.max.x+1f64} else {math.max(a.max.x,b.max.x)};
    return Band{min:p.uv(a.min.x,math.min(a.min.y,b.min.y)),max:p.uv(end,math.max(a.max.y,b.max.y))};
}
fn bands(rows:List<Band>)->List<Band> {
    let ids=order.order(rows.map(fn(row)=>row.min.x));
    var out:Buffer<Band>=Buffer.empty();
    var last:Band=blank();
    var size:u32=0;
    for i in ids {
        let row=rows.at_or(i,blank());
        if size>0 && row.min.x<=last.max.x+eps() {last=merge(last,row,false);}
        else {
            if size>0 {out=out.push(last);}
            last=row;
            size=size+1;
        }
    }
    if size==0 {return [];}
    let first=out.at_or(0,blank());
    if size>1&&first.min.x<=eps()&&last.max.x>=1f64-eps() {
        return out.push(merge(last,first,true)).freeze().drop(1);
    }
    return out.push(last).freeze();
}
fn local(frame:r.Transform,inverse:r.Matrix,c:Cylinder)->Cylinder {
    return Cylinder{origin:r.apply(inverse,r.sub(c.origin,frame.offset)),cosine:r.apply(inverse,c.cosine),
        sine:r.apply(inverse,c.sine),axis:r.apply(inverse,c.axis)};
}
fn fail(message:String)->Section {return Section{pieces:[],bands:[],error:message};}
pub fn cylinderSection(s:Profile,c:Cylinder)->Section {
    let axes=m.cols(m.unit(c.cosine),m.unit(c.sine),m.unit(c.axis));
    if m.abs(m.det(axes))<eps() {return fail("Cylinder section axes must span three dimensions");}
    let d=m.det(s.frame.axes);
    let inv=m.inv(s.frame.axes);
    if d==0f64||!is_finite(d)||!finite(inv.x)||!finite(inv.y)||!finite(inv.z) {
        return fail("Distance scaling needs an invertible matrix");
    }
    let scale=spatial.distanceScale(s.frame.axes);
    if !is_finite(scale)||scale<=0f64 {return fail("Distance scaling needs a finite nonzero bound");}
    let q=local(s.frame,inv,c);
    if !finite(q.origin)||!finite(q.cosine)||!finite(q.sine)||!finite(q.axis) {
        return fail("Cylinder sections exceed their coordinate range");
    }
    let cap=p.triangulate(s.outline,false);
    if cap.error==1 {return fail("Profile has no area");}
    if cap.error!=0 {return fail("Profile is not simple or cannot be triangulated");}
    let pieces=cap.faces.map(fn(t)=>prism(q,walls(s,t)));
    if length(pieces.filter(fn(piece)=>!piece.valid))>0 {return fail("Cylinder sections exceed their coordinate range");}
    return Section{pieces:pieces,bands:bands(segments(pieces)),error:""};
}
pub fn at(pieces:List<Piece>,u:f64)->List<p.UV> {
    let theta=angle(number.remainder(u,1f64)*r.tau());
    let runs=pieces.map(fn(piece)=>interval(piece,theta)).filter(fn(run)=>run.active).map(fn(v)=>p.uv(v.min,v.max));
    let ids=order.order(runs.map(fn(v)=>v.x));
    var out:Buffer<p.UV>=Buffer.empty();
    var last:p.UV=p.uv(0f64,0f64);
    var any:Bool=false;
    for i in ids {
        let run=p.get(runs,i);
        if any&&run.x<=last.y+eps() {last=p.uv(last.x,math.max(last.y,run.y));}
        else {
            if any {out=out.push(last);}
            last=run;
            any=true;
        }
    }
    if any {out=out.push(last);}
    return out.freeze();
}
