module StudioAnimationLandmarks;
import "animation_raised.ink" as raised;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record XY {x:f64,y:f64,}
record Handle {x:f64,y:f64,u:f64,v:f64,}
record Controls {valid:Bool,rows:List<Handle>,}
record Plane {valid:Bool,origin:r.Point,base:r.Matrix,inverse:r.Matrix,}
record Planar {x:f64,y:f64,a:f64,b:f64,c:f64,d:f64,}
record Totals {weight:f64,u:f64,v:f64,wx:f64,wy:f64,ux:f64,uy:f64,vx:f64,vy:f64,}
record Vertex {valid:Bool,position:r.Point,normal:r.Point,}

pub fn valid_count(count:u32)->Bool {return count<=128;}
pub fn over_budget(count:f64,handles:f64)->Bool {return count*handles>8000000f64;}
pub fn valid_xy(p:XY)->Bool {
    return raised.landmark_coordinate(p.x)&&raised.landmark_coordinate(p.y);
}
pub fn valid_xyz(p:r.Point)->Bool {
    return raised.landmark_coordinate(p.x)&&raised.landmark_coordinate(p.y)&&raised.landmark_coordinate(p.z);
}
pub fn controls(rest:List<XY>,targets:List<XY>)->Controls {
    if !valid_count(length(rest))||length(rest)!=length(targets) {return Controls{valid:false,rows:[]};}
    var rows:Buffer<Handle>=Buffer.empty();
    var valid:Bool=true;
    var i:u32=0;
    for p in rest {
        let q=targets.at_or(i,p);
        valid=valid&&valid_xy(p)&&valid_xy(q);
        var j:u32=0;
        for other in rest {
            if j<i&&math.hypot(p.x-other.x,p.y-other.y)<=1e-6f64 {valid=false;}
            j=j+1;
        }
        rows=rows.push(Handle{x:p.x,y:p.y,u:q.x-p.x,v:q.y-p.y});
        i=i+1;
    }
    return Controls{valid:valid,rows:rows.freeze()};
}
pub fn plane(origin:r.Point,u:r.Point,v:r.Point)->Plane {
    let cross=r.cross(u,v);
    let area=m.len(cross);
    let ok=valid_xyz(origin)&&valid_xyz(u)&&valid_xyz(v)&&area>=1e-18f64&&area>m.len(u)*m.len(v)*1e-6f64;
    if !ok {return Plane{valid:false,origin:origin,base:r.identity(),inverse:r.identity()};}
    let base=m.cols(u,v,r.scale(cross,1f64/area));
    return Plane{valid:true,origin:origin,base:base,inverse:m.inv(base)};
}
fn translated(x:f64,y:f64)->Planar {
    return Planar{x:x,y:y,a:1f64,b:0f64,c:0f64,d:1f64};
}
// The nearest landmark supplies the common scale for all inverse-distance
// weights. Accumulate only displacement differences from this landmark.
// This keeps the quotient and its derivative stable close to a control.
fn include(t:Totals,row:Handle,p:XY,closest:Handle,nearest:f64,gradient:Bool)->Totals {
    let dx=p.x-row.x;
    let dy=p.y-row.y;
    let squared=dx*dx+dy*dy;
    let w=nearest/squared;
    let du=row.u-closest.u;
    let dv=row.v-closest.v;
    let sum=Totals{..t,weight:t.weight+w,u:t.u+w*du,v:t.v+w*dv};
    if !gradient {return sum;}
    let gx= -2f64*dx*w/squared;
    let gy= -2f64*dy*w/squared;
    return Totals{..sum,wx:t.wx+gx,wy:t.wy+gy,ux:t.ux+gx*du,uy:t.uy+gy*du,
        vx:t.vx+gx*dv,vy:t.vy+gy*dv};
}
fn weighted(rows:List<Handle>,p:XY,closest:Handle,nearest:f64,gradient:Bool)->Planar {
    let zero=Totals{weight:0f64,u:0f64,v:0f64,wx:0f64,wy:0f64,ux:0f64,uy:0f64,vx:0f64,vy:0f64};
    let t=foldl(rows,zero,fn(row)=>fn(s)=>include(s,row,p,closest,nearest,gradient));
    let u=t.u/t.weight;
    let v=t.v/t.weight;
    return Planar{x:p.x+closest.u+u,y:p.y+closest.v+v,a:1f64+(t.ux-u*t.wx)/t.weight,
        b:(t.uy-u*t.wy)/t.weight,c:(t.vx-v*t.wx)/t.weight,d:1f64+(t.vy-v*t.wy)/t.weight};
}
fn sample(rows:List<Handle>,p:XY,gradient:Bool)->Planar {
    var nearest:f64=math.infinity();
    var closest:Handle=Handle{x:0f64,y:0f64,u:0f64,v:0f64};
    for row in rows {
        let dx=p.x-row.x;
        let dy=p.y-row.y;
        let d=dx*dx+dy*dy;
        if d<nearest {
            nearest=d;
            closest=row;
        }
    }
    if !is_finite(nearest) {return translated(p.x,p.y);}
    if nearest<1e-24f64 {return translated(p.x+closest.u,p.y+closest.v);}
    return weighted(rows,p,closest,nearest,gradient);
}
pub fn map2d(rows:List<Handle>,p:XY)->List<f64> {
    let f=sample(rows,p,false);
    return [f.x,f.y];
}
pub fn jacobian2d(rows:List<Handle>,p:XY)->List<f64> {
    let f=sample(rows,p,true);
    return [f.a,f.b,f.c,f.d];
}
fn local(chart:Plane,p:r.Point)->XY {
    let q=r.apply(chart.inverse,r.sub(p,chart.origin));
    return XY{x:q.x,y:q.y};
}
fn projected(chart:Plane,p:r.Point,q:XY,f:Planar)->r.Point {
    return r.add(p,r.apply(chart.base,r.point(f.x-q.x,f.y-q.y,0f64)));
}
fn jacobian(chart:Plane,f:Planar)->r.Matrix {
    let j=r.axes(r.point(f.a,f.b,0f64),r.point(f.c,f.d,0f64),r.point(0f64,0f64,1f64));
    return r.multiply(r.multiply(chart.base,j),chart.inverse);
}
pub fn map3d(rows:List<Handle>,chart:Plane,p:r.Point)->r.Point {
    let q=local(chart,p);
    return projected(chart,p,q,sample(rows,q,false));
}
pub fn jacobian3d(rows:List<Handle>,chart:Plane,p:r.Point)->r.Matrix {
    return jacobian(chart,sample(rows,local(chart,p),true));
}
fn transform_normal(j:r.Matrix,n:r.Point)->r.Point {
    if math.abs(m.det(j))>1e-12f64 {return m.norm(r.apply(r.transpose(m.inv(j)),n),n);}
    return n;
}
fn vertex(rows:List<Handle>,chart:Plane,p:r.Point,n:r.Point,hasNormal:Bool)->Vertex {
    let q=local(chart,p);
    let f=sample(rows,q,hasNormal);
    let moved=projected(chart,p,q,f);
    let normal=if hasNormal {transform_normal(jacobian(chart,f),n)} else {n};
    return Vertex{valid:valid_xyz(moved),position:moved,normal:normal};
}
pub fn mesh(rows:List<Handle>,chart:Plane,points:List<r.Point>,normals:List<r.Point>)->List<Vertex> {
    let enabled=length(normals)>0;
    return points.map_indexed(fn(i)=>fn(p)=>vertex(rows,chart,p,normals.at_or(i,r.zero()),enabled));
}
