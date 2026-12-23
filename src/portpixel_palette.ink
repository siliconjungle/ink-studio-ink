module StudioPortPixelPalette;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "portpixel_raised.ink" as raised;
import "rig.ink" as r;

pub fn unpack(color:f64)->List<f64> {
    return [floor(n.signed(n.uint32(color))/65536f64)/255f64,
        n.bit_and(n.unsigned_right(color,8f64),255f64)/255f64,n.bit_and(color,255f64)/255f64];
}
pub fn raw_pack(red:f64,green:f64,blue:f64)->f64 {
    return n.bit_or(n.bit_or(n.left(n.round(red*255f64),16f64),n.left(n.round(green*255f64),8f64)),n.round(blue*255f64));
}
pub fn unit(v:f64)->f64 { return m.max(0f64,m.min(1f64,v)); }
pub fn mix(x:f64,y:f64,amount:f64)->f64 { return x+(y-x)*amount; }
pub fn rank(value:f64,size:f64)->f64 { return (value+0.5f64)/size; }
pub fn chroma(a:f64,b:f64)->f64 { return m.hypot(a,b); }
pub fn bias(rank:f64,amount:f64)->f64 { return (rank-0.5f64)*amount; }
pub fn threshold(rank:f64,amount:f64)->f64 { return 0.5f64+bias(rank,amount); }
pub fn project(input:List<f64>,first:List<f64>,second:List<f64>,mode:f64,hue:f64,distance:f64)->r.Point {
    if mode!=0f64 {
        let len=raised.matchDistance(first,second,mode,hue);
        let projection=0.5f64*(raised.matchDistance(input,first,mode,hue)+len-distance);
        return r.point(projection,len,0f64);
    }
    let weights:List<f64>=[0.3f64,0.55f64,0.15f64];
    var dot:f64=0f64;
    var size:f64=0f64;
    for k in 0..3 {
        let a=first.at_or(k,0f64);
        let delta=second.at_or(k,0f64)-a;
        let weighted=weights.at_or(k,0f64)*delta;
        dot=dot+weighted*(input.at_or(k,0f64)-a);
        size=size+weighted*delta;
    }
    return r.point(dot,size,0f64);
}
pub fn average(a:f64,b:f64,c:f64,d:f64)->f64 { return (a+b+c+d)/4f64; }
pub fn shade(base:f64,v:f64,tone:f64,coverage:f64)->f64 {
    let a=coverage/4f64;
    return base*(1f64-a)+(v*0.35f64+tone*0.65f64)*a;
}
pub fn byte(x:f64)->f64 { return n.round(unit(x)*255f64); }
pub fn rank_index(x:f64,y:f64,w:f64,h:f64)->f64 {
    let u=n.remainder(n.remainder(floor(x),w)+w,w);
    let v=n.remainder(n.remainder(floor(y),h)+h,h);
    return v*w+u;
}
pub fn read(x:f64)->f64 { return x/255f64; }
pub fn gain(spacing:f64,scale:f64,footprint:f64)->f64 { return spacing*scale/footprint; }
pub fn ratio(x:f64,y:f64)->f64 { return x/y; }
pub fn mixed(rank:f64,projection:f64,threshold:f64,size:f64)->Bool {
    return rank<0.5f64 && projection>=threshold*size;
}
