module StudioLensPath;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "rig.ink" as r;
import "portcolor_raised.ink" as transfer;

fn mul(a:u32,b:u32)->u32 {
    return word_narrow_u64_to_u32(word_widen_u32_to_u64(a)*word_widen_u32_to_u64(b));
}
pub fn sampleSeed(p:u32,s:u32,seed:u32)->u32 {
    return mul(p+1,0x9e3779b1)^mul(s+1,0x85ebca77)^seed;
}
pub fn random(state:u32)->f64 {
    let a=mul(state^wrapping_shr(state,15),1|state);
    let b=a^(a+mul(a^wrapping_shr(a,7),61|a));
    return f64_from_u32(b^wrapping_shr(b,14))/4294967296f64;
}
pub fn next(state:u32)->u32 {return state+0x6d2b79f5;}
pub fn jitter(x:f64,cell:f64,noise:f64,half:f64)->f64 {return x+(cell+noise)/half;}
pub fn focal(height:f64,tangent:f64)->f64 {return height*0.5f64/tangent;}
pub fn skyFocal(height:f64,fov:f64)->f64 {return focal(height,m.tan(fov*0.5f64));}
fn channel(v:f64,exposure:f64)->f64 {return transfer.encode(r.sat(v*exposure));}
fn bytes(v:r.Point,exposure:f64)->List<f64> {
    return [n.round(channel(v.x,exposure)*255f64),n.round(channel(v.y,exposure)*255f64),n.round(channel(v.z,exposure)*255f64)];
}
fn diff(a:f64,b:f64,samples:f64,exposure:f64)->f64 {
    return m.abs(channel(2f64*a/samples,exposure)-channel(2f64*b/samples,exposure));
}
record Pixel {rgb:List<f64>,sampling:f64,coverage:f64,}
pub fn pixel(a:r.Point,b:r.Point,hits:f64,samples:f64,exposure:f64)->Pixel {
    let v=r.add(a,b);
    let avg=r.point(v.x/samples,v.y/samples,v.z/samples);
    let d=m.max(diff(a.x,b.x,samples,exposure),m.max(diff(a.y,b.y,samples,exposure),diff(a.z,b.z,samples,exposure)));
    return Pixel {rgb:bytes(avg,exposure),sampling:d,coverage:hits/samples};
}
record Light {rgb:List<f64>,lit:Bool,}
pub fn light(v:r.Point,samples:f64,exposure:f64)->Light {
    let avg=r.point(v.x/samples,v.y/samples,v.z/samples);
    return Light {rgb:bytes(avg,exposure),lit:m.max(avg.x,m.max(avg.y,avg.z))>0.005f64};
}
pub fn coverage(count:f64,samples:f64)->f64 {return n.round(255f64*count/samples);}
pub fn enough(count:f64,samples:f64)->Bool {return count>=samples/4f64;}

// Only unwrap guides where the host has no prior matte, shutter or deep setup.
pub fn guides(requested:Bool,multisample:Bool,coveragePass:Bool,matte:Bool,shutter:Bool,deep:Bool)->Bool {
    return requested && !multisample && !coveragePass && !matte && !shutter && !deep;
}
