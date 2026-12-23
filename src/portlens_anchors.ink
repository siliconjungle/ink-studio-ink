module StudioLensAnchors;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn covariance(size:f64,thin:f64,v:r.Point)->List<f64> {
    let p=size*size;
    let d=thin*thin-p;
    return [p+d*v.x*v.x,d*v.x*v.y,d*v.x*v.z,p+d*v.y*v.y,d*v.y*v.z,p+d*v.z*v.z];
}
pub fn indices(count:u32,targets:f64)->List<f64> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(v)=>
        m.min(targets-1f64,floor(f64_from_u32(i)*targets/f64_from_u32(count))));
}
pub fn rgb(color:u32)->List<f64> {
    return [f64_from_u32(color&255)/255f64,f64_from_u32(wrapping_shr(color,8)&255)/255f64,
        f64_from_u32(wrapping_shr(color,16)&255)/255f64];
}
fn quantize(x:f64,a:f64,b:f64)->u32 {
    return n.uint32(m.min(255f64,floor((x-a)/m.max(1e-8f64,b-a)*255f64)));
}
fn morton(v:r.Point,lo:r.Point,hi:r.Point)->u32 {
    let x=quantize(v.x,lo.x,hi.x);
    let y=quantize(v.y,lo.y,hi.y);
    let z=quantize(v.z,lo.z,hi.z);
    var code:u32=0;
    for bit in 0..8 {
        code=code|wrapping_shl(wrapping_shr(x,bit)&1,bit*3);
        code=code|wrapping_shl(wrapping_shr(y,bit)&1,bit*3+1);
        code=code|wrapping_shl(wrapping_shr(z,bit)&1,bit*3+2);
    }
    return code;
}
pub fn spatial(rows:List<r.Point>)->List<u32> {
    var lo:r.Point=rows.at_or(0,r.zero());
    var hi:r.Point=lo;
    for p in rows {
        lo=r.point(m.min(lo.x,p.x),m.min(lo.y,p.y),m.min(lo.z,p.z));
        hi=r.point(m.max(hi.x,p.x),m.max(hi.y,p.y),m.max(hi.z,p.z));
    }
    let a=lo;
    let b=hi;
    return rows.map(fn(v)=>morton(v,a,b));
}
pub fn normalize(masses:List<f64>)->List<f64> {
    var total:f64=0f64;
    for value in masses {total=total+value;}
    if !n.truthy(total) {return [];}
    let sum=total;
    return masses.map(fn(x)=>x/sum);
}
