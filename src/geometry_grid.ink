module StudioGeometryGrid;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_profile.ink" as profile;
import "js_number.ink" as number;

// Work in bounded batches. Even a maximum-size patch does not marshal a
// million vector records across the value ABI in one call.
pub fn valid(points:List<f64>,uvs:List<f64>,ids:List<f64>,n:f64)->Bool {
    let finite=foldl(points,true,fn(x)=>fn(valid)=>valid && is_finite(x));
    let normalized=foldl(uvs,true,fn(x)=>fn(valid)=>valid && x>=0f64 && x<=1f64);
    let indices=foldl(ids,true,fn(x)=>fn(valid)=>valid && x>=0f64 && x<n && floor(x)==x);
    return finite && normalized && indices;
}
pub fn size(x:f64,y:f64,max:f64)->Bool {
    return x>=1f64 && y>=1f64 && floor(x)==x && floor(y)==y && floor(max)==max &&
        max>=2f64 && max<=2000000f64 && x*y*2f64<=max;
}
pub fn coordinates(nx:u32,ny:u32,start:u32,n:u32)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in profile.indices(n) {
        let x=f64_from_u32(rem_or(start+i,nx+1,0))/f64_from_u32(nx);
        let y=f64_from_u32(quot_or(start+i,nx+1,0))/f64_from_u32(ny);
        out=out.push(x).push(y);
    }
    return out.freeze();
}
pub fn triangles(nx:u32,start:u32,n:u32,flip:Bool)->List<u32> {
    var out:Buffer<u32>=Buffer.empty();
    for i in profile.indices(n) {
        let a=start+i+quot_or(start+i,nx,0);
        let b=a+1;
        let c=a+nx+1;
        let d=c+1;
        if flip { out=out.push(a).push(c).push(b).push(c).push(d).push(b); }
        else { out=out.push(a).push(b).push(c).push(c).push(b).push(d); }
    }
    return out.freeze();
}
record Location { a:u32,b:u32,c:u32,weight:r.Point,u:f64,v:f64, }
pub fn locate(nx:u32,ny:u32,u:f64,v:f64)->Location {
    let x=u*f64_from_u32(nx);
    let y=v*f64_from_u32(ny);
    let i=r.min(f64_from_u32(nx-1),floor(x));
    let j=r.min(f64_from_u32(ny-1),floor(y));
    let a=m.unsigned(j)*(nx+1)+m.unsigned(i);
    let left=x-i;
    let top=y-j;
    if left+top<=1f64 {
        return Location{a:a,b:a+1,c:a+nx+1,weight:r.point(1f64-left-top,left,top),u:left,v:top};
    }
    return Location{a:a+nx+2,b:a+nx+1,c:a+1,weight:r.point(left+top-1f64,1f64-left,1f64-top),u:1f64-left,v:1f64-top};
}
record Sample { point:r.Point,normal:r.Point, }
pub fn sample(a:r.Point,b:r.Point,c:r.Point,weight:r.Point,flip:Bool)->Sample {
    let p=r.add(r.add(r.scale(a,weight.x),r.scale(b,weight.y)),r.scale(c,weight.z));
    let n=r.cross(r.sub(b,a),r.sub(c,a));
    let size=m.len(n);
    let normal=if size>1e-10f64 { m.divide(if flip { r.scale(n,-1f64) } else { n },size) } else { r.zero() };
    return Sample{point:p,normal:normal};
}
record Domain { x0:f64,x1:f64,z0:f64,z1:f64,nx:u32,ny:u32, }
record HeightPoint { x:f64,z:f64,index:u32, }
pub fn heightPoint(d:Domain,u:f64,v:f64)->HeightPoint {
    let i=m.unsigned(number.round(u*f64_from_u32(d.nx)));
    let j=m.unsigned(number.round(v*f64_from_u32(d.ny)));
    return HeightPoint{x:r.mix(d.x0,d.x1,u),z:d.z1-(d.z1-d.z0)*v,index:j*(d.nx+1)+i};
}
pub fn heightLocation(d:Domain,x:f64,z:f64)->Location {
    return locate(d.nx,d.ny,r.sat((x-d.x0)/(d.x1-d.x0)),r.sat((d.z1-z)/(d.z1-d.z0)));
}
pub fn height(at:Location,a:f64,b:f64,c:f64)->f64 { return a+(b-a)*at.u+(c-a)*at.v; }
pub fn pathAt(v:f64,closed:Bool,distance:f64)->f64 {
    if closed && v==1f64 { return 0f64; }
    return v*distance;
}
record Basis { tangent:r.Point,side:r.Point,vertical:r.Point,valid:Bool, }
fn normalize(v:r.Point)->r.Point {
    let length=m.len(v);
    if length<1e-10f64 { return r.zero(); }
    return m.divide(v,length);
}
pub fn basis(up:r.Point,tan:r.Point,right:List<r.Point>,above:List<r.Point>)->Basis {
    let tangent=normalize(tan);
    let side=normalize(right.at_or(0,r.cross(up,tangent)));
    let vertical=normalize(above.at_or(0,r.cross(tangent,side)));
    return Basis{tangent:tangent,side:side,vertical:vertical,valid:m.len(tangent)>0f64 && m.len(side)>0f64 && m.len(vertical)>0f64};
}
record Span { i:u32,t:f64, }
pub fn profileSpan(u:f64,n:u32)->Span {
    let where=u*f64_from_u32(n-1);
    let i=r.min(f64_from_u32(n-2),floor(where));
    return Span{i:m.unsigned(i),t:where-i};
}
pub fn profilePoint(pos:r.Point,b:Basis,a:profile.UV,v:profile.UV,t:f64)->r.Point {
    return m.mad(m.mad(pos,b.side,r.mix(a.x,v.x,t)),b.vertical,r.mix(a.y,v.y,t));
}
