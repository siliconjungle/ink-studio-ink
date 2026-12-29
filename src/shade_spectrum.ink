module Studio.ShadeSpectrum;

import "rig.ink" as r;
import "js_math.ink" as m;
import "portcolor_core.ink" as c;

// KIT.paint uses 36 bands of opaque reflectance under a 6504 K illuminant.
// Form a single response matrix per batch, so a ramp and a table can reuse
// both the white balance and the expensive RGB fits of their end points.
record Observer {response:List<r.Point>,}
record Band {xyz:r.Point,light:f64,}
record Display {rgb:List<f64>,hex:u32,gamutMapped:Bool,}
pub fn wavelengths()->List<f64> {
    return buffer_fill(36,0f64).freeze().map_indexed(fn(i)=>fn(v)=>380f64+10f64*f64_from_u32(i));
}
fn gaussian(w:f64,center:f64,left:f64,right:f64)->f64 {
    let x=(w-center)*(if w<center {left} else {right});
    return m.exp(-0.5f64*(x*x));
}
// Analytic CIE 1931 observer, Wyman, Sloan and Shirley (2013), equation 4.
fn band(w:f64)->Band {
    let x=0.362f64*gaussian(w,442f64,0.0624f64,0.0374f64)
        +1.056f64*gaussian(w,599.8f64,0.0264f64,0.0323f64)
        -0.065f64*gaussian(w,501.1f64,0.049f64,0.0382f64);
    let y=0.821f64*gaussian(w,568.8f64,0.0213f64,0.0247f64)
        +0.286f64*gaussian(w,530.9f64,0.0613f64,0.0322f64);
    let z=1.217f64*gaussian(w,437f64,0.0845f64,0.0278f64)
        +0.681f64*gaussian(w,459f64,0.0385f64,0.0725f64);
    let light=1f64/(m.pow(w,5f64)*m.expm1(1.438776877e7f64/(w*6504f64)));
    return Band{xyz:r.point(x,y,z),light:light};
}
fn contribution(b:Band,total:r.Point,x:f64,y:f64,z:f64)->f64 {
    return x*b.xyz.x*b.light*0.95047f64/total.x+y*b.xyz.y*b.light/total.y+z*b.xyz.z*b.light*1.08883f64/total.z;
}
fn row(b:Band,total:r.Point)->r.Point {
    return r.point(contribution(b,total,3.2404542f64,-1.5371385f64,-0.4985314f64),
        contribution(b,total,-0.969266f64,1.8760108f64,0.041556f64),
        contribution(b,total,0.0556434f64,-0.2040259f64,1.0572252f64));
}
pub fn observer()->Observer {
    let bands=wavelengths().map(fn(w)=>band(w));
    let total=foldl(bands,r.zero(),fn(b)=>fn(t)=>r.add(t,r.scale(b.xyz,b.light)));
    return Observer{response:bands.map(fn(b)=>row(b,total))};
}
fn project(o:Observer,reflectance:List<f64>)->r.Point {
    var red:f64=0f64;
    var green:f64=0f64;
    var blue:f64=0f64;
    var i:u32=0;
    for p in o.response {
        let v=reflectance.at_or(i,0f64);
        red=red+v*p.x;
        green=green+v*p.y;
        blue=blue+v*p.z;
        i=i+1;
    }
    return r.point(red,green,blue);
}
// Jacobi update. Every neighbour comes from the previous spectrum, including
// the repeated end samples. Each step projects onto the physical interval.
fn iteration(o:Observer,previous:List<f64>,target:r.Point)->List<f64> {
    let delta=r.sub(project(o,previous),target);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var left:f64=previous.at_or(0,0f64);
    for p in o.response {
        let value=previous.at_or(i,0f64);
        let right=previous.at_or(i+1,value);
        let grad=p.x*delta.x+p.y*delta.y+p.z*delta.z+0.00012f64*(2f64*value-left-right);
        let step=value-2f64*grad;
        out=out.push(if step<1e-6f64 {1e-6f64} else {if step>0.999999f64 {0.999999f64} else {step}});
        left=value;
        i=i+1;
    }
    return out.freeze();
}
fn v(a:List<f64>,i:u32)->f64 {return a.at_or(i,0f64);}
pub fn fit(o:Observer,rgb:List<f64>)->List<f64> {
    let target=r.point(c.linear(v(rgb,0)),c.linear(v(rgb,1)),c.linear(v(rgb,2)));
    var spectrum:List<f64>=buffer_fill(36,(target.x+target.y+target.z)/3f64).freeze();
    for pass in 0..1400 {spectrum=iteration(o,spectrum,target);}
    return spectrum;
}
// The observer uses the straight low-end slope for every negative channel.
// ColorSpace.toOKLab then applies the signed extended-sRGB decoder.
fn encode(value:f64)->f64 {return if value<=0.0031308f64 {12.92f64*value} else {c.encoded(value)};}
pub fn maxError(a:List<f64>,b:List<f64>)->f64 {
    return m.max(m.abs(v(a,0)-v(b,0)),m.max(m.abs(v(a,1)-v(b,1)),m.abs(v(a,2)-v(b,2))));
}
pub fn hex(rgb:List<f64>)->u32 {
    return u32_from_f64(c.pack(v(rgb,0),v(rgb,1),v(rgb,2))).fold(fn(x)=>x,fn(e)=>0);
}
fn encoded(linear:r.Point)->List<f64> {return [encode(linear.x),encode(linear.y),encode(linear.z)];}
fn gamut(raw:List<f64>)->List<f64> {
    let lab=c.lab(c.linear(v(raw,0)),c.linear(v(raw,1)),c.linear(v(raw,2)));
    return c.gamut(v(lab,0),v(lab,1),v(lab,2));
}
pub fn rgb(linear:r.Point)->List<f64> {return gamut(encoded(linear));}
pub fn display(o:Observer,reflectance:List<f64>)->Display {
    let raw=encoded(project(o,reflectance));
    let rgb=gamut(raw);
    return Display{rgb:rgb,hex:hex(rgb),gamutMapped:maxError(raw,rgb)>1e-5f64};
}
pub fn absorption(reflectance:f64,scattering:f64)->f64 {
    let x=m.max(1e-6f64,reflectance);
    return (1f64-x)*(1f64-x)/(2f64*x)*scattering;
}
pub fn reflect(k:f64,s:f64)->f64 {
    if s==0f64 {return 0f64;}
    let q=k/s;
    return 1f64/(1f64+q+sqrt(q)*sqrt(q+2f64));
}
