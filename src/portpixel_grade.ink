module StudioPortPixelGrade;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "rig.ink" as r;

fn unit(v:f64)->f64 { return m.max(0f64,m.min(1f64,v)); }
fn byte(v:f64)->u32 { return n.uint32(n.round(unit(v)*255f64)); }
pub fn pack(x:f64,y:f64,z:f64)->u32 { return byte(x)*65536+byte(y)*256+byte(z); }
fn toward(h:f64,t:f64,k:f64)->f64 {
    let d=n.remainder(t-h+540f64,360f64)-180f64;
    return n.remainder(h+d*k+360f64,360f64);
}
fn channel(p:f64,q:f64,h:f64)->f64 {
    let t=n.remainder(h+1f64,1f64);
    if t<1f64/6f64 { return p+(q-p)*6f64*t; }
    if t<0.5f64 { return q; }
    if t<2f64/3f64 { return p+(q-p)*(2f64/3f64-t)*6f64; }
    return p;
}
pub fn grade(color:f64,cool:f64,warm:f64,hc:f64,hw:f64,sat:f64,contrast:f64)->u32 {
    let red=n.bit_and(n.unsigned_right(color,16f64),255f64)/255f64;
    let green=n.bit_and(n.unsigned_right(color,8f64),255f64)/255f64;
    let blue=n.bit_and(color,255f64)/255f64;
    let hi=m.max(red,m.max(green,blue));
    let lo=m.min(red,m.min(green,blue));
    let l=(hi+lo)/2f64;
    let diff=hi-lo;
    let s=if hi==lo { 0f64 } else { if l>0.5f64 { diff/(2f64-hi-lo) } else { diff/(hi+lo) } };
    let y=0.3f64*red+0.59f64*green+0.11f64*blue;
    let dark=unit((0.55f64-y)/0.45f64);
    let light=unit((y-0.5f64)/0.45f64);
    var h:f64=if dark>light { hc } else { hw };
    var saturation:f64=s;
    if s<0.08f64 { saturation=m.max(s,0.1f64*m.max(dark,light)); }
    else {
        let hue=if hi==red { n.remainder((green-blue)/diff+6f64,6f64) }
            else { if hi==green { (blue-red)/diff+2f64 } else { (red-green)/diff+4f64 } };
        h=toward(toward(hue*60f64,hc,cool*dark),hw,warm*light);
    }
    let sv=m.min(1f64,saturation*(1f64+sat*(1f64-m.abs(2f64*l-1f64))));
    let lum=unit(0.5f64+(l-0.5f64)*contrast);
    let q=if lum<0.5f64 { lum*(1f64+sv) } else { lum+sv-lum*sv };
    let p=2f64*lum-q;
    let t=h/360f64;
    return pack(channel(p,q,t+1f64/3f64),channel(p,q,t),channel(p,q,t-1f64/3f64));
}
