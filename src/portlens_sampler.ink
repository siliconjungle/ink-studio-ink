module StudioLensSampler;
import "portlens_optics.ink" as o;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;

record Pixel {rgb:r.Point,alpha:f64,}
pub fn pack(rgb:r.Point,alpha:f64)->Pixel {
    if alpha<=0f64 {return Pixel{rgb:r.zero(),alpha:0f64};}
    return Pixel{rgb:r.scale(o.linearRGB(g.divide(rgb,alpha)),alpha),alpha:alpha};
}
pub fn resolve(pixel:Pixel,influence:f64)->Pixel {
    if pixel.alpha<=1e-6f64 {return Pixel{rgb:r.zero(),alpha:0f64};}
    return Pixel{rgb:o.encodedRGB(g.divide(pixel.rgb,pixel.alpha)),alpha:m.max(0f64,m.min(1f64,pixel.alpha*influence))};
}
pub fn mip(rows:List<f64>,size:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    let stride=n.uint32(size*8f64);
    for i in 0..128 {
        if f64_from_u32(i)<size {
            for c in 0..4 {
                let j=i*8+c;
                out=out.push(o.down(rows.at_or(j,0f64),rows.at_or(j+4,0f64),rows.at_or(j+stride,0f64),rows.at_or(j+stride+4,0f64)));
            }
        }
    }
    return out.freeze();
}
fn rounded(v:r.Point,single:Bool)->r.Point {
    if single {return r.point(m.fround(v.x),m.fround(v.y),m.fround(v.z));}
    return v;
}
record Region {at:r.Point,min:r.Point,max:r.Point,position:r.Point,bounded:Bool,single:Bool,}
fn project(box:Region,ray:r.Point)->r.Point {
    if !box.bounded {return ray;}
    let x=o.exitDistance(f64_from_bits(9218868437227405312),ray.x,box.position.x,box.min.x,box.max.x);
    let y=o.exitDistance(x,ray.y,box.position.y,box.min.y,box.max.y);
    let t=o.exitDistance(y,ray.z,box.position.z,box.min.z,box.max.z);
    let result=rounded(o.parallax(box.position,ray,t,box.at),box.single);
    return if m.hypot_all([result.x,result.y,result.z])>1e-8f64 {result} else {ray};
}
record Sample {ray:r.Point,level:f64,gain:f64,block:Bool,}
record Detail {core:f64,far:f64,angle:f64,grain:r.Point,sharp:r.Point,cluster:f64,x:f64,y:f64,typed:Bool,}
fn streak(detail:Detail,ray:r.Point,single:Bool,spread:f64,gain:f64)->List<Sample> {
    let normal=rounded(o.normal(ray),single);
    let a=rounded(o.tangent(detail.grain,normal),detail.typed);
    let fallback=m.hypot_all([a.x,a.y,a.z])<1e-8f64;
    let up=if g.abs(normal.y)<0.8f64 {r.point(0f64,1f64,0f64)} else {r.point(1f64,0f64,0f64)};
    let u=if fallback {o.normal(r.cross(normal,up))} else {rounded(o.normal(a),detail.typed)};
    let v=r.cross(normal,u);
    let along=m.hypot_all([spread,detail.x*detail.angle]);
    let across=detail.y*detail.angle;
    if along==0f64 && across==0f64 {return [Sample{ray:ray,level:0f64,gain:gain,block:false}];}
    var samples:Buffer<Sample>=Buffer.empty();
    let signs:List<f64>=[0f64,-1f64,-0.5f64,-2f64,1f64,0.5f64,2f64];
    for sign in signs {
        let tap=o.taps(along,across,gain,sign);
        let d=rounded(o.offset(ray,u,v,tap.x,tap.y),single);
        samples=samples.push(Sample{ray:d,level:0f64,gain:tap.z,block:false});
    }
    return samples.freeze();
}
fn anisotropic(ray:r.Point,axis:r.Point,spread:f64,single:Bool)->List<Sample> {
    var out:Buffer<Sample>=Buffer.empty();
    let offsets:List<f64>=[-1f64,-0.5f64,0f64,0.5f64,1f64];
    for offset in offsets {
        let gain=if offset==0f64 {0.30f64} else {if g.abs(offset)==1f64 {0.12f64} else {0.23f64}};
        let d=if offset==0f64 {ray} else {rounded(o.shift(ray,axis,offset,spread),single)};
        out=out.push(Sample{ray:d,level:0f64,gain:gain,block:false});
    }
    return out.freeze();
}
pub fn plan(box:Region,ray:r.Point,single:Bool,axis:r.Point,hasAxis:Bool,detail:Detail,styled:Bool,lod:r.Point,size:f64,last:f64)->List<Sample> {
    var out:Buffer<Sample>=Buffer.empty();
    let mix=o.mix(detail.core,detail.far);
    if styled && mix.x>0f64 {out=out.push(Sample{ray:project(box,detail.sharp),level:0f64,gain:mix.x,block:false});}
    let center:List<Sample>=[Sample{ray:ray,level:0f64,gain:1f64,block:false}];
    let empty:List<Sample>=[];
    let taps=if styled {
        if mix.y>0f64 {streak(detail,ray,single,lod.x,mix.y)} else {empty}
    } else {if lod.x>0f64 && hasAxis {anisotropic(ray,axis,lod.x,single)} else {center}};
    for tap in taps {
        let d=project(box,tap.ray);
        out=out.push(Sample{ray:d,level:lod.y,gain:tap.gain*(1f64-lod.z),block:false});
        if lod.z>0f64 {out=out.push(Sample{ray:d,level:m.min(lod.y+1f64,last),gain:tap.gain*lod.z,block:false});}
    }
    if styled && mix.z>0f64 {
        let count=o.cluster(size,detail.angle,detail.cluster,last);
        let level=floor(count);
        let blend=count-level;
        let d=project(box,detail.sharp);
        out=out.push(Sample{ray:d,level:level,gain:mix.z*(1f64-blend),block:true});
        if blend>0f64 {out=out.push(Sample{ray:d,level:level+1f64,gain:mix.z*blend,block:true});}
    }
    return out.freeze();
}
record Texel {face:f64,index:f64,gain:f64,}
fn coordinates(d:r.Point,size:f64,faces:List<r.Matrix>)->r.Point {
    let face=o.face(d);
    let axes=faces.at_or(n.uint32(face),r.axes(r.zero(),r.zero(),r.zero()));
    let pos=o.uv(d,axes.x,axes.y,axes.z,size);
    return r.point(pos.x,pos.y,face);
}
fn nearest(pos:r.Point,size:f64,gain:f64)->Texel {
    let x=m.min(size-1f64,m.max(0f64,n.round(pos.x)));
    let y=m.min(size-1f64,m.max(0f64,n.round(pos.y)));
    return Texel{face:pos.z,index:(y*size+x)*4f64,gain:gain};
}
pub fn texels(sample:Sample,size:f64,faces:List<r.Matrix>)->List<Texel> {
    let pos=coordinates(sample.ray,size,faces);
    if sample.block {return [nearest(pos,size,sample.gain)];}
    let axes=faces.at_or(n.uint32(pos.z),r.axes(r.zero(),r.zero(),r.zero()));
    var out:Buffer<Texel>=Buffer.empty();
    for j in 0..2 {
        for i in 0..2 {
            let x=floor(pos.x)+f64_from_u32(i);
            let y=floor(pos.y)+f64_from_u32(j);
            let amount=o.bilinear(sample.gain,pos.x-floor(pos.x),pos.y-floor(pos.y),i==1,j==1);
            if amount!=0f64 {
                let pt=if x<0f64 || x>=size || y<0f64 || y>=size {
                    coordinates(o.direction(axes.x,axes.y,axes.z,x,y,size),size,faces)
                } else {r.point(x,y,pos.z)};
                out=out.push(nearest(pt,size,amount));
            }
        }
    }
    return out.freeze();
}
pub fn accumulate(prior:Pixel,rgb:r.Point,a:f64,gain:f64)->Pixel {
    return Pixel{rgb:r.add(prior.rgb,r.scale(rgb,gain)),alpha:prior.alpha+a*gain};
}
