module StudioGeometryLook;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "geometry_spatial.ink" as s;
import "geometry_mesh.ink" as mesh;
import "geometry_field.ink" as field;

// Face-area weighted palette extraction. The nearest-bin ties are settled in
// insertion order, including the initial area sort, to keep hue IDs stable.
record Swatch { rgb:r.Point,weight:f64, }
fn empty()->Swatch { return Swatch{rgb:r.zero(),weight:0f64}; }
fn swatch(f:field.Face,colors:List<r.Point>,ids:List<u32>,i:u32,perVertex:Bool)->Swatch {
    let weight=mesh.single(0.5f64*m.len(r.cross(f.u,f.v))+1e-12f64);
    if !perVertex { return Swatch{rgb:mesh.roundPoint(colors.at_or(i,r.zero())),weight:weight}; }
    let a=colors.at_or(ids.at_or(i*3,0),r.zero());
    let b=colors.at_or(ids.at_or(i*3+1,0),r.zero());
    let c=colors.at_or(ids.at_or(i*3+2,0),r.zero());
    return Swatch{rgb:mesh.roundPoint(m.divide(r.add(r.add(a,b),c),3f64)),weight:weight};
}
fn accumulate(a:Swatch,p:Swatch)->Swatch {
    return Swatch{rgb:m.mad(a.rgb,p.rgb,p.weight),weight:a.weight+p.weight};
}
fn average(p:Swatch)->Swatch { return Swatch{rgb:m.divide(p.rgb,p.weight),weight:p.weight}; }
fn binChannel(value:f64)->u32 {
    let x=floor(value*31f64+0.5f64);
    return if x>=0f64 { m.unsigned(x) } else { m.unsigned(4294967296f64+x) };
}
fn binKey(p:r.Point)->u32 { return (binChannel(p.x)*1024) | (binChannel(p.y)*32) | binChannel(p.z); }
record Bins { values:Map<u32,Swatch>,keys:Buffer<u32>, }
fn collect(state:Bins,p:Swatch)->Bins {
    let k=binKey(p.rgb);
    let old=state.values.get_or(k,empty());
    let keys=if old.weight==0f64 { state.keys.push(k) } else { state.keys };
    return Bins{keys:keys,values:state.values.set(k,accumulate(old,p))};
}
fn byWeight(samples:List<Swatch>)->List<Swatch> {
    let initial=Bins{values:Map.empty(),keys:Buffer.empty()};
    let bins=foldl(samples,initial,fn(p)=>fn(b)=>collect(b,p));
    let points=bins.keys.freeze().map(fn(k)=>average(bins.values.get_or(k,empty())));
    let keys=points.map_indexed(fn(i)=>fn(p)=>s.SortKey{value:-p.weight,rank:f64_from_u32(i),slot:i});
    return s.order(keys).map(fn(i)=>points.at_or(i,empty()));
}
fn distance(a:r.Point,b:r.Point)->f64 {
    let p=r.sub(a,b);
    return p.x*p.x*0.3f64+p.y*p.y*0.59f64+p.z*p.z*0.11f64;
}
record Nearest { index:u32,score:f64, }
fn nearest(p:r.Point,choices:List<r.Point>)->Nearest {
    var best:Nearest=Nearest{index:0,score:1e9f64};
    var i:u32=0;
    for choice in choices {
        let d=distance(p,choice);
        if d<best.score { best=Nearest{index:i,score:d}; }
        i=i+1;
    }
    return best;
}
fn furthest(points:List<Swatch>,centers:List<r.Point>)->r.Point {
    var best:r.Point=r.zero();
    var score:f64=-1f64;
    for p in points {
        let d=nearest(p.rgb,centers).score*sqrt(p.weight);
        if d>score { score=d;best=p.rgb; }
    }
    return best;
}
fn cluster(points:List<Swatch>,centers:List<r.Point>)->List<r.Point> {
    var sums:Buffer<Swatch>=buffer_fill(length(centers),empty());
    for p in points {
        let i=nearest(p.rgb,centers).index;
        let next=accumulate(sums.at_or(i,empty()),p);
        sums=sums.set(i,next);
    }
    return sums.freeze().map_indexed(fn(i)=>fn(p)=>
        if p.weight>0f64 { average(p).rgb } else { centers.at_or(i,r.zero()) });
}
fn centers(points:List<Swatch>,hues:u32,shades:u32)->List<r.Point> {
    let total:u32=47; let limit=quot_or(total,shades,0);
    var choices:List<r.Point>=[points.at_or(0,empty()).rgb];
    for i in 1..47 {
        if i<hues && i<length(points) && i<limit { choices=choices.concat([furthest(points,choices)]); }
    }
    for i in 0..8 { choices=cluster(points,choices); }
    return choices;
}
fn byte(v:f64)->u32 { return m.unsigned(floor(r.sat(v)*255f64+0.5f64)); }
fn hex(p:r.Point)->u32 { return byte(p.x)*65536+byte(p.y)*256+byte(p.z); }
fn channel(value:u32)->f64 { return f64_from_u32(value & 255)/255f64; }
fn rgb(value:u32)->r.Point {
    return r.point(channel(quot_or(value,65536,0)),channel(quot_or(value,256,0)),channel(value));
}
record Palette { hues:List<r.Point>,triHue:List<u32>,pal:List<u32>,ramps:List<List<u32>>, }
fn palette(colors:List<r.Point>,ids:List<u32>,shades:u32,custom:Bool,pal:List<u32>,bg:u32)->Palette {
    let rows=colors.map(fn(c)=>mesh.ramp(c,shades));
    if custom {
        let options=pal.drop(1).map(fn(c)=>rgb(c));
        let ramps=rows.map(fn(row)=>row.map(fn(p)=>nearest(p,options).index+1));
        return Palette{hues:colors,triHue:ids,pal:pal,ramps:ramps};
    }
    var packed:Buffer<u32>=Buffer.empty();
    packed=packed.push(bg);
    for row in rows {
        for p in row { packed=packed.push(hex(p)); }
    }
    let steps=field.steps(shades);
    let ramps=rows.map_indexed(fn(i)=>fn(row)=>steps.map(fn(j)=>1+i*shades+j));
    return Palette{hues:colors,triHue:ids,pal:packed.freeze(),ramps:ramps};
}
pub fn look(points:List<r.Point>,ids:List<u32>,colors:List<r.Point>,perVertex:Bool,hues:u32,shades:u32,
    custom:Bool,pal:List<u32>,bg:u32)->Palette {
    let faces=field.triangles(points,ids);
    let samples=faces.map_indexed(fn(i)=>fn(f)=>swatch(f,colors,ids,i,perVertex));
    let choices=centers(byWeight(samples),hues,shades);
    let assignment=samples.map(fn(p)=>nearest(p.rgb,choices).index);
    return palette(choices,assignment,shades,custom,pal,bg);
}
pub fn shadeIndex(t:f64,n:u32)->u32 {
    let scale=f64_from_u32(n);
    return m.unsigned(m.clamp(floor(t*scale),0f64,scale-1f64));
}

record Ball { center:r.Point,radius:f64, }
pub fn bound(points:List<r.Point>,thick:f64)->Ball {
    let b=mesh.box(points);
    let center=r.scale(r.add(b.min,b.max),0.5f64);
    return Ball{center:center,radius:m.dist(b.max,center)+thick};
}
record Samples { carry:f64,k:u32,points:Buffer<r.Point>, }
fn location(f:field.Face,k:u32)->r.Point {
    let x=m.frac(f64_from_u32(k)*0.7548776662466927f64);
    let y=m.frac(f64_from_u32(k)*0.5698402909980532f64);
    if x+y>1f64 { return m.mad(m.mad(f.a,f.u,1f64-x),f.v,1f64-y); }
    return m.mad(m.mad(f.a,f.u,x),f.v,y);
}
fn emit(state:Samples,f:field.Face,unit:f64,thick:f64)->Samples {
    let normal=r.cross(f.u,f.v);
    let size=m.len(normal);
    let quantity=state.carry+0.5f64*size/unit;
    let n=m.unsigned(floor(quantity));
    let sheet=thick>0f64 && size>0f64;
    let offset=if sheet { r.scale(normal,thick/2f64/size) } else { r.zero() };
    var rows:Buffer<r.Point>=state.points;
    for i in field.steps(n) {
        let p=location(f,state.k+i+1);
        if sheet { rows=rows.push(r.add(p,offset)).push(r.sub(p,offset)); }
        else { rows=rows.push(p); }
    }
    return Samples{carry:quantity-floor(quantity),k:state.k+n,points:rows};
}
pub fn samples(points:List<r.Point>,ids:List<u32>,res:f64,thick:f64)->List<r.Point> {
    if res<=0f64 { return []; }
    let faces=field.triangles(points,ids);
    let unit=res*res*0.8f64;
    let start=Samples{carry:0.5f64,k:0,points:Buffer.empty()};
    return foldl(faces,start,fn(f)=>fn(state)=>emit(state,f,unit,thick)).points.freeze();
}
