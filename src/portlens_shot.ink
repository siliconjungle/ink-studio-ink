module StudioLensShot;
import "portlens_lightmath.ink" as light;
import "portcolor_raised.ink" as transfer;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn exposure(ev:f64)->f64 {return m.pow(2f64,ev);}
pub fn needsCasters(key:Bool,enabled:Bool,explicit:Bool,disabled:Bool,zero:Bool)->Bool {
    return enabled && !disabled && (key || explicit) && !zero;
}
pub fn receives(exposure:f64,lights:u32,negative:Bool)->Bool {return exposure!=1f64 || lights>0 || negative;}
pub fn retention(at:r.Point,p:r.Point,normal:r.Point,strength:f64,radius:f64)->f64 {
    let d=r.sub(at,p);
    let distance=m.hypot_all([d.x,d.y,d.z]);
    if distance>=radius {return 1f64;}
    let facing=if distance<1e-8f64 {1f64} else {r.sat(r.dot(normal,d)/distance)};
    let fade=1f64-distance/radius;
    return 1f64-strength*facing*(fade*fade);
}
pub fn add(a:r.Point,b:r.Point)->r.Point {return r.add(a,b);}
pub fn tint(value:f64)->f64 {return transfer.decode(value/255f64);}
pub fn scale(input:f64,output:f64,adjust:Bool,gain:f64)->f64 {
    return (if adjust {output/input} else {1f64})*gain;
}
pub fn band(value:f64,bias:f64,steps:f64)->f64 {
    let adjusted=r.sat(value-bias);
    return if steps>1f64 {n.round(adjusted*(steps-1f64))/(steps-1f64)} else {adjusted};
}
pub fn blend(a:r.Point,b:r.Point,t:f64)->r.Point {return r.add(a,r.scale(r.sub(b,a),t));}
pub fn norm(v:r.Point)->f64 {return m.hypot_all([v.x,v.y,v.z]);}
pub fn spill(v:r.Point,low:r.Point,high:r.Point,feather:f64,gain:f64)->f64 {
    let a=r.sub(v,low);
    let b=r.sub(high,v);
    let edge=r.min(r.min(a.x,b.x),r.min(r.min(a.y,b.y),r.min(a.z,b.z)));
    if edge<0f64 {return 0f64;}
    let t=if feather>0f64 {r.sat(edge/feather)} else {1f64};
    return gain*t*t*(3f64-2f64*t);
}
fn channel(v:f64,gain:f64)->f64 {
    let linear=transfer.decode(v);
    if !is_finite(linear) {return linear;}
    return transfer.encode(m.max(0f64,m.min(1f64,linear*gain)));
}
pub fn shade(rgb:r.Point,gains:r.Point)->r.Point {
    return r.point(channel(rgb.x,gains.x),channel(rgb.y,gains.y),channel(rgb.z,gains.z));
}
pub fn eligible(alpha:f64,flags:f64,optical:Bool)->Bool {
    return !(alpha<1f64) && (n.uint32(n.round(flags))&35312)==0 && !optical;
}
pub fn active(retention:f64,exposure:f64,gain:r.Point)->Bool {
    return retention!=1f64 || exposure!=1f64 || n.truthy(gain.x) || n.truthy(gain.y) || n.truthy(gain.z);
}
fn ratio(v:u32,prior:f64,gain:f64,retention:f64,exposure:f64)->f64 {
    let byte=v&255;
    let rgb=if byte==0 {0.5f64} else {f64_from_u32(byte)/255f64};
    return channel(r.sat(rgb*prior),(gain+retention)*exposure)/rgb;
}
pub fn row(packed:f64,prior:r.Point,gain:r.Point,retention:f64,exposure:f64)->List<f64> {
    let c=n.uint32(n.round(packed));
    return [ratio(c,prior.x,gain.x,retention,exposure),ratio(wrapping_shr(c,8),prior.y,gain.y,retention,exposure),
        ratio(wrapping_shr(c,16),prior.z,gain.z,retention,exposure),1f64];
}
