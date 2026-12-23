module StudioShadowProxies;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

pub fn sub(a:r.Point,b:r.Point)->r.Point {return m.sub(a,b);}
fn transform(axis:r.Point,t:r.Point,center:f64,s:f64)->List<f64> {
    let a=m.mul(axis,s);
    return [a.x,a.y,a.z,-m.dot(a,t)-center];
}
record Inverse {rows:List<f64>,valid:Bool,}
pub fn inverse(matrix:r.Matrix,t:r.Point,center:r.Point)->Inverse {
    let cols=r.transpose(matrix);
    let first=m.cross(cols.y,cols.z);
    let det=m.dot(first,cols.x);
    if det==0f64|| !is_finite(det) {return Inverse{valid:false,rows:[]};}
    let s=1f64/det;
    let a=transform(first,t,center.x,s);
    let b=transform(m.cross(cols.z,cols.x),t,center.y,s);
    let c=transform(m.cross(cols.x,cols.y),t,center.z,s);
    let rows=a.concat(b).concat(c);
    var valid:Bool=true;
    for value in rows {if !is_finite(math.fround(value)) {valid=false;}}
    return Inverse{valid:valid,rows:if valid {rows} else {buffer_fill(12,0f64).freeze()}};
}
fn abs(x:f64)->f64 {return if x<0f64 {-x} else {x};}
record Range {lo:f64,hi:f64,}
fn slab(prev:Range,o:f64,d:f64,size:f64)->Range {
    if abs(d)<=1e-7f64 {
        if abs(o)>size {return Range{lo:1f64,hi:0f64};}
        return prev;
    }
    let a=(-size-o)/d;
    let b=(size-o)/d;
    return Range{lo:r.max(prev.lo,r.min(a,b)),hi:r.min(prev.hi,r.max(a,b))};
}
fn box(p:r.Point,o:r.Point,d:r.Point,s:r.Point)->f64 {
    if abs(p.x)<=s.x&&abs(p.y)<=s.y&&abs(p.z)<=s.z {return 1f64;}
    let first=Range{lo:0f64,hi:f64_from_bits(9218868437227405312)};
    let a=slab(first,o.x,d.x,s.x);
    let b=slab(a,o.y,d.y,s.y);
    let c=slab(b,o.z,d.z,s.z);
    return if c.hi<c.lo {1f64} else {0f64};
}
fn unit(x:f64)->f64 {return m.clamp(x,0f64,1f64);}
fn squared(p:r.Point)->f64 {return m.dot(p,p);}
fn distance(p:r.Point,d:r.Point)->f64 {return squared(m.mad(p,d,-r.max(0f64,m.dot(p,d))));}
fn capsule(p:r.Point,o:r.Point,d:r.Point,axis:r.Point,radius:f64,feather:f64)->f64 {
    let len=squared(axis);
    let closest=if len>0f64 {unit(m.dot(p,axis)/len)} else {0f64};
    if squared(m.mad(p,axis,-closest))<=radius*radius {return 1f64;}
    let start=m.mul(o,-1f64);
    var gap:f64=r.min(distance(start,d),distance(m.sub(axis,o),d));
    if len>0f64 {
        gap=r.min(gap,squared(m.mad(o,axis,-unit(m.dot(o,axis)/len))));
        let across=m.mad(axis,d,-m.dot(axis,d));
        let size=squared(across);
        if size>1e-7f64*1e-7f64*len {
            let at=unit(m.dot(o,across)/size);
            gap=r.min(gap,distance(m.mad(start,axis,at),d));
        }
    }
    if gap>=radius*radius {return 1f64;}
    if feather==0f64 {return 0f64;}
    let edge=unit((sqrt(gap)-(radius-feather))/feather);
    return edge*edge*(3f64-2f64*edge);
}
fn triple(u:List<f64>,i:u32)->r.Point {return r.point(u.at_or(i,0f64),u.at_or(i+1,0f64),u.at_or(i+2,0f64));}
fn cast(u:List<f64>,j:u32,p:r.Point,n:r.Point,dir:r.Point,bias:f64)->f64 {
    let basis=r.axes(triple(u,j),triple(u,j+4),triple(u,j+8));
    let offset=r.point(u.at_or(j+3,0f64),u.at_or(j+7,0f64),u.at_or(j+11,0f64));
    let point=m.add(r.apply(basis,p),offset);
    let origin=m.mad(point,r.apply(basis,n),bias);
    let ray=r.apply(basis,dir);
    let len=m.len(ray);
    if len==0f64 {return 1f64;}
    let d=m.mul(ray,1f64/len);
    let shape=triple(u,j+12);
    if u.at_or(j+16,0f64)==1f64 {return box(point,origin,d,shape);}
    return capsule(point,origin,d,shape,u.at_or(j+15,0f64),u.at_or(j+17,0f64));
}
pub fn visibility(u:List<f64>,mask:u32,p:r.Point,n:r.Point,dir:r.Point,bias:f64)->f64 {
    if mask==0||m.dot(n,dir)<=0f64 {return 1f64;}
    var bit:u32=1;
    var visible:f64=1f64;
    for i in 0..8 {
        let j=i*20;
        if visible>0f64&&(mask&bit)!=0&&u.at_or(j+16,0f64)!=0f64 {visible=r.min(visible,cast(u,j,p,n,dir,bias));}
        bit=bit*2;
    }
    return visible;
}
