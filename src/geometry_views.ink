module StudioGeometryViews;

import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as spatial;
import "geometry_profile.ink" as poly;
import "js_math.ink" as math;

record Domain {bounds:spatial.Box,padded:spatial.Box,}
record Hit {valid:Bool,point:r.Point,}
fn finite(p:r.Point)->Bool {return is_finite(p.x)&&is_finite(p.y)&&is_finite(p.z);}
fn slack(a:f64,b:f64)->f64 {
    return 8.881784197001252e-16f64*math.max(math.max(math.abs(b),math.abs(a)),b-a);
}
pub fn domain(box:spatial.Box)->Domain {
    let lo=box.min;
    let hi=box.max;
    let d=r.point(slack(lo.x,hi.x),slack(lo.y,hi.y),slack(lo.z,hi.z));
    return Domain{bounds:box,padded:spatial.box(r.sub(lo,d),r.add(hi,d))};
}
fn clamp(v:f64,a:f64,b:f64)->f64 {return math.min(b,math.max(a,v));}
pub fn clip(d:Domain,p:r.Point)->Hit {
    if !spatial.contains(d.padded,p) {return Hit{valid:false,point:r.zero()};}
    let lo=d.bounds.min;
    let hi=d.bounds.max;
    let q=r.point(clamp(p.x,lo.x,hi.x),clamp(p.y,lo.y,hi.y),clamp(p.z,lo.z,hi.z));
    return Hit{valid:true,point:q};
}
pub fn contains(box:spatial.Box,p:r.Point)->Bool {return spatial.contains(box,p);}
pub fn promote(a:f64,b:f64,components:String)->r.Point {
    if components=="xy" {return r.point(a,b,0f64);}
    if components=="yz" {return r.point(0f64,a,b);}
    return r.point(a,0f64,b);
}
pub fn magnitude(v:r.Point)->f64 {return m.len(v);}
pub fn range(values:List<f64>)->List<f64> {
    if length(values)==0 {return [];}
    var lo:f64=math.infinity();
    var hi:f64=-math.infinity();
    for value in values {
        lo=math.min(lo,value);
        hi=math.max(hi,value);
    }
    return [lo,hi];
}

record Frame {origin:r.Point,u:r.Point,v:r.Point,normal:r.Point,width:f64,height:f64,}
record Orientation {frame:Frame,error:u32,}
fn initial(p:r.Point,u:r.Point,v:r.Point,width:f64,height:f64)->Frame {
    return Frame{origin:p,u:u,v:v,normal:r.zero(),width:width,height:height};
}
pub fn axial(box:spatial.Box,axis:String,specified:Bool,at:f64)->Frame {
    let p=box.min;
    let span=r.sub(box.max,p);
    let center=m.mad(p,span,0.5f64);
    let x=r.point(1f64,0f64,0f64);
    let y=r.point(0f64,1f64,0f64);
    let z=r.point(0f64,0f64,1f64);
    if axis=="x" {return initial(r.point(if specified {at} else {center.x},p.y,p.z),y,z,span.y,span.z);}
    if axis=="y" {return initial(r.point(p.x,if specified {at} else {center.y},p.z),x,z,span.x,span.z);}
    return initial(r.point(p.x,p.y,if specified {at} else {center.z}),x,y,span.x,span.y);
}
pub fn onPlane(frame:Frame,s:f64,t:f64)->r.Point {
    return m.mad(m.mad(frame.origin,frame.u,s),frame.v,t);
}
pub fn orientation(origin:r.Point,u:r.Point,v:r.Point,width:f64,height:f64)->Orientation {
    let a=m.len(u);
    let b=m.len(v);
    let f=initial(origin,u,v,width,height);
    if !is_finite(a)||!is_finite(b)||a<=1e-9f64||b<=1e-9f64 {return Orientation{frame:f,error:1};}
    let x=r.scale(u,1f64/a);
    let y=r.scale(v,1f64/b);
    if math.abs(r.dot(x,y))>=1e-6f64 {return Orientation{frame:f,error:2};}
    let frame=Frame{..f,u:x,v:y,normal:m.unit(r.cross(x,y))};
    return Orientation{frame:frame,error:if finite(onPlane(frame,width,height)) {0} else {3}};
}
fn midpoint(i:u32,n:u32)->f64 {return (f64_from_u32(i)+0.5f64)/f64_from_u32(n);}
fn planeCell(f:Frame,cols:u32,rows:u32,i:u32)->r.Point {
    let u=midpoint(rem_or(i,cols,0),cols)*f.width;
    let v=midpoint(quot_or(i,cols,0),rows)*f.height;
    return onPlane(f,u,v);
}
pub fn planePoints(f:Frame,cols:u32,rows:u32,first:u32,n:u32)->List<r.Point> {
    return poly.indices(n).map(fn(i)=>planeCell(f,cols,rows,first+i));
}
fn coordinate(a:f64,b:f64,index:u32,n:u32)->f64 {return a+(b-a)*midpoint(rem_or(index,n,0),n);}
fn center(box:spatial.Box,nx:u32,ny:u32,nz:u32,i:u32)->r.Point {
    let x=coordinate(box.min.x,box.max.x,i,nx);
    let y=coordinate(box.min.y,box.max.y,quot_or(i,nx,0),ny);
    let z=coordinate(box.min.z,box.max.z,quot_or(i,nx*ny,0),nz);
    return r.point(x,y,z);
}
pub fn gridPoints(box:spatial.Box,nx:u32,ny:u32,nz:u32,first:u32,n:u32)->List<r.Point> {
    return poly.indices(n).map(fn(i)=>center(box,nx,ny,nz,first+i));
}
pub fn projected(frame:Frame,points:List<poly.UV>)->List<r.Point> {
    return points.map(fn(p)=>onPlane(frame,p.x,p.y));
}
record Levels {spacing:f64,budget:u32,}
pub fn levels(frame:Frame,n:u32,limit:u32)->Levels {
    return Levels{spacing:math.max(frame.width,frame.height)/96f64,budget:quot_or(limit,n,0)};
}
pub fn spacing(box:spatial.Box)->f64 {
    let size=r.sub(box.max,box.min);
    return math.max(size.x,math.max(size.y,size.z))/36f64;
}
pub fn signed(value:f64,level:f64,above:Bool)->f64 {
    if above {return -(value-level);}
    return value-level;
}
record Arrow {to:r.Point,magnitude:f64,emit:Bool,error:u32,}
pub fn glyph(p:r.Point,velocity:r.Point,scale:f64,normalize:Bool,minimum:f64,maximum:f64)->Arrow {
    let size=m.len(velocity);
    let none=Arrow{to:p,magnitude:size,emit:false,error:0};
    if size<=1e-9f64 {return none;}
    let distance=math.min(maximum,scale*(if normalize {1f64} else {size}));
    if !is_finite(distance) {return Arrow{..none,error:1};}
    if distance<minimum {return none;}
    let to=m.mad(p,velocity,distance/size);
    return Arrow{to:to,magnitude:size,emit:true,error:if finite(to) {0} else {2}};
}
