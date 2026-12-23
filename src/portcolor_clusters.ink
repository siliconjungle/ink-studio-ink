module StudioClusterTracking;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn sq(x:f64)->f64 {return x*x;}
fn byte(x:u32,shift:u32)->f64 {return f64_from_u32(wrapping_shr(x,shift)&255);}
pub fn support(a:u32,b:u32,vote:f64)->f64 {
    let red=sq(byte(a,16)-byte(b,16));
    let green=sq(byte(a,8)-byte(b,8));
    let blue=sq(byte(a,0)-byte(b,0));
    let distance=(red*0.30f64+green*0.55f64+blue*0.15f64)/65025f64;
    return vote/(1f64+3f64*distance);
}
pub fn wins(value:f64,best:f64,size:u32,old_size:u32,id:u32,other:u32)->Bool {
    return value>best||(value==best&&(size>old_size||(size==old_size&&id<other)));
}
pub fn border(p:f64,w:f64,count:f64)->Bool {
    return n.remainder(p,w)==0f64||n.remainder(p,w)==w-1f64||p<w||p>=count-w;
}
pub fn emissive(r:f64,g:f64,b:f64)->Bool {return m.max(r,m.max(g,b))>0.12f64;}
pub fn connected(hits:u32,overlap:f64,area:u32,prior:u32)->Bool {
    let small=if area<prior {area} else {prior};
    return f64_from_u32(hits)>=overlap*f64_from_u32(small);
}
pub fn reproject(x:f64,y:f64,a:f64,b:f64,z:f64,px:f64,py:f64,pz:f64,max_motion:f64)->List<f64> {
    let scale=pz/z;
    let u=px+(x+0.5f64-a)*scale;
    let v=py+(y+0.5f64-b)*scale;
    if m.hypot(u-x-0.5f64,v-y-0.5f64)>max_motion||!is_finite(scale)||scale<0.5f64||scale>2f64 {return [];}
    return [floor(u),floor(v)];
}
pub fn occluded(a:f64,b:f64)->Bool {return m.abs(a-b)>0.12f64*m.min(a,b);}
pub fn age(previous:u32)->u32 {return if previous<60 {previous+1} else {60};}
pub fn donor(count:u32,support:u32,color:u32,best:u32)->Bool {
    return count>support||(count==support&&color<best);
}
pub fn extent(cells:List<u32>,width:u32,previous:List<f64>)->List<f64> {
    var x0:f64=previous.at_or(0,1048576f64);
    var y0:f64=previous.at_or(1,1048576f64);
    var x1:f64=previous.at_or(2,0f64);
    var y1:f64=previous.at_or(3,0f64);
    var sx:f64=previous.at_or(4,0f64);
    var sy:f64=previous.at_or(5,0f64);
    for p in cells {
        let x=n.remainder(f64_from_u32(p),f64_from_u32(width));
        let y=floor(f64_from_u32(p)/f64_from_u32(width));
        x0=m.min(x0,x);x1=m.max(x1,x);
        y0=m.min(y0,y);y1=m.max(y1,y);
        sx=sx+x+0.5f64;sy=sy+y+0.5f64;
    }
    return [x0,y0,x1,y1,sx,sy];
}
pub fn measure(x0:f64,y0:f64,x1:f64,y1:f64,sx:f64,sy:f64,area:f64)->List<f64> {
    return [x0,y0,x1-x0+1f64,y1-y0+1f64,sx/area,sy/area];
}
