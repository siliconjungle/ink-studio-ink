module StudioLensBounce;
import "portlens_raised.ink" as raised;
import "rig.ink" as r;
import "js_math.ink" as m;
import "geometry_math.ink" as g;

pub fn basis(p:r.Point)->List<f64> {return raised.basis(p.x,p.y,p.z);}
record Direction {axis:r.Point,coefficients:List<f64>,}
pub fn directions(count:f64,start:f64,limit:f64)->List<Direction> {
    let golden=3.141592653589793f64*(3f64-sqrt(5f64));
    var output:Buffer<Direction>=Buffer.empty();
    for j in 0..256 {
        let i=start+f64_from_u32(j);
        if i<limit {
            let y=1f64-2f64*(i+0.5f64)/count;
            let span=sqrt(1f64-y*y);
            let angle=golden*i;
            let axis=r.point(span*m.cos(angle),y,span*m.sin(angle));
            output=output.push(Direction{axis:axis,coefficients:basis(axis)});
        }
    }
    return output.freeze();
}
pub fn project(values:List<f64>,sh:List<f64>,rgb:List<f64>,weight:f64)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..9 {
        let factor=if i==0 {1f64} else {if i<4 {2f64/3f64} else {0.25f64}};
        for c in 0..3 {
            let old=values.at_or(i*3+c,0f64);
            out=out.push(old+sh.at_or(i,0f64)*rgb.at_or(c,0f64)*weight*factor);
        }
    }
    return out.freeze();
}
fn smooth(x:f64)->f64 {
    let t=m.max(0f64,m.min(1f64,x));
    return t*t*(3f64-2f64*t);
}
pub fn ordered(a:r.Point,b:r.Point)->Bool {return a.x<b.x && a.y<b.y && a.z<b.z;}
pub fn influence(at:r.Point,p:r.Point,radius:f64)->f64 {
    let delta=r.sub(p,at);
    let distance=m.hypot_all([delta.x,delta.y,delta.z])/radius;
    if distance>=1f64 {return 0f64;}
    return smooth((1f64-distance)*2f64);
}
pub fn edge(blend:f64,lo:r.Point,hi:r.Point,p:r.Point,feather:f64,typed:Bool)->f64 {
    let a=r.sub(p,lo);
    let b=r.sub(hi,p);
    let x=m.min(a.x,b.x);
    let y=m.min(a.y,b.y);
    let z=m.min(a.z,b.z);
    let d=m.min(x,m.min(y,z));
    let edge=if typed {m.fround(d)} else {d};
    if edge<0f64 {return 0f64;}
    if feather==0f64 {return blend;}
    return blend*smooth(edge/feather);
}
pub fn alpha(power:f64,density:f64,solid:Bool,edge:f64,continuous:Bool)->f64 {
    return raised.alpha(power,density,solid,edge,continuous);
}
pub fn mode(name:String)->f64 {
    if name=="legacy" {return 0f64;}
    if name=="continuous" {return 1f64;}
    if name=="soft" {return 2f64;}
    return -1f64;
}
pub fn supports(kind:String,plane:Bool)->Bool {return kind=="axis" || kind=="texture" && plane;}
record Axis {direction:r.Point,offset:f64,len:f64,}
fn axisDot(a:r.Point,b:r.Point)->f64 {return 0f64+a.x*b.x+a.y*b.y+a.z*b.z;}
pub fn axis(v:r.Point,origin:r.Point)->Axis {
    let len=m.hypot_all([v.x,v.y,v.z]);
    let d=g.divide(v,len);
    return Axis{direction:d,offset:-axisDot(d,origin),len:len};
}
pub fn across(x:r.Point,z:r.Point)->r.Point {return r.sub(z,r.scale(x,axisDot(x,z)));}
record Layer {alpha:f64,rgb:r.Point,colored:Bool,red:Bool,green:Bool,blue:Bool,}
record Contribution {index:f64,weight:f64,before:f64,after:f64,}
record Reduction {items:List<Contribution>,transmission:f64,spectrum:r.Point,colored:Bool,}
pub fn reduceLayers(layers:List<Layer>,threshold:f64)->Reduction {
    var output:Buffer<Contribution>=Buffer.empty();
    var t:f64=1f64;
    var colored:Bool=false;
    var rgb:r.Point=r.point(1f64,1f64,1f64);
    var i:f64=0f64;
    for layer in layers {
        let before=t;
        if layer.colored || colored {
            if !colored {rgb=r.point(t,t,t);}
            colored=true;
            let fallback=1f64-layer.alpha;
            let a=if layer.red {layer.rgb.x} else {fallback};
            let b=if layer.green {layer.rgb.y} else {fallback};
            let c=if layer.blue {layer.rgb.z} else {fallback};
            rgb=r.point(rgb.x*a,rgb.y*b,rgb.z*c);
            t=rgb.x*0.30f64+rgb.y*0.55f64+rgb.z*0.15f64;
        } else {t=t*(1f64-layer.alpha);}
        let weight=before-t;
        if weight>=threshold {output=output.push(Contribution{index:i,weight:weight,before:before,after:t});}
        i=i+1f64;
    }
    return Reduction{items:output.freeze(),transmission:t,spectrum:rgb,colored:colored};
}
