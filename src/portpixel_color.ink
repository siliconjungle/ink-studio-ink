module StudioPortPixelColor;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "rig.ink" as r;

fn clamp(x:f64)->f64 { return m.max(0f64,m.min(1f64,x)); }
pub fn byte(x:f64)->f64 { return n.round(clamp(x)*255f64); }
pub fn read(x:f64)->f64 { return x/255f64; }
pub fn product(x:f64,y:f64)->f64 { return x*y; }
pub fn position(x:f64,lo:f64,hi:f64)->f64 { return clamp((x-lo)/(hi-lo)); }
pub fn blend(a:f64,b:f64,t:f64)->f64 { return byte(a*(1f64-t)+b*t); }
pub fn channel(x:f64,y:f64,z:f64,a:f64,id:f64,gain:f64,bias:f64)->f64 {
    var v:f64=0f64;
    if id==0f64 { v=x; }
    if id==1f64 { v=y; }
    if id==2f64 { v=z; }
    if id==3f64 { v=a; }
    if id==4f64 { v=0.2126f64*x+0.7152f64*y+0.0722f64*z; }
    return n.round(m.max(0f64,m.min(255f64,v*gain+bias)));
}
fn feather(d:f64,t:f64,s:f64)->f64 {
    if d<=t { return 1f64; }
    if s==0f64 || d>=t+s { return 0f64; }
    let x=(d-t)/s;
    return 1f64-x*x*(3f64-2f64*x);
}
pub fn select_color(v:r.Point,target:r.Point,chroma:Bool,t:f64,s:f64)->f64 {
    let d=r.sub(v,target);
    return feather(m.hypot_all([if chroma { 0f64 } else { d.x },d.y,d.z]),t,s);
}
pub fn select_channel(x:f64,lo:f64,hi:f64,s:f64)->f64 {
    return feather(m.max(0f64,m.max(lo-x,x-hi)),0f64,s);
}
pub fn matte(a:f64,gate:f64,invert:Bool,selected:f64)->f64 {
    let amount=if invert { 1f64-selected } else { selected };
    return byte(a*(1f64-gate*amount)/255f64);
}
pub fn error(pixel:r.Point,alpha:f64,color:r.Point)->f64 {
    let d=r.sub(r.scale(pixel,alpha/255f64),color);
    return r.dot(d,d);
}
pub fn adjusted(x:f64,delta:f64)->f64 { return clamp(x+delta); }
record Spread { right:f64,left:f64,down:f64,diagonal:f64, }
pub fn spread(x:f64,target:f64,strength:f64,alpha:f64)->Spread {
    let e=(x-target)*strength*alpha/255f64;
    return Spread{right:e*7f64/16f64,left:e*3f64/16f64,down:e*5f64/16f64,diagonal:e/16f64};
}
