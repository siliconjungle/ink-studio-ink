module StudioTextures;
import "portcolor_texraised.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn smooth(t:f64)->f64 {return t*t*(3f64-2f64*t);}
fn plane(x:f64,y:f64,z:f64,a:f64,b:f64)->f64 {
    let lo=r.L(r.h3(x,y,z,0f64),r.h3(x+1f64,y,z,0f64),a);
    let hi=r.L(r.h3(x,y+1f64,z,0f64),r.h3(x+1f64,y+1f64,z,0f64),a);
    return r.L(lo,hi,b);
}
fn value(x:f64,y:f64,z:f64)->f64 {
    let u=floor(x);let v=floor(y);let w=floor(z);
    let a=smooth(x-u);let b=smooth(y-v);
    return r.L(plane(u,v,w,a,b),plane(u,v,w+1f64,a,b),smooth(z-w));
}
record Octave {index:f64,x:f64,y:f64,z:f64,amplitude:f64,sum:f64,total:f64,}
fn octave(o:Octave)->Octave {
    return Octave{index:o.index+1f64,x:o.x*2.03f64,y:o.y*2.03f64,z:o.z*2.03f64,amplitude:o.amplitude*0.5f64,
        sum:o.sum+value(o.x,o.y,o.z)*o.amplitude,total:o.total+o.amplitude};
}
pub fn noise(x:f64,y:f64,z:f64,scale:f64,oct:f64)->f64 {
    let start=Octave{index:0f64,x:x*scale,y:y*scale,z:z*scale,amplitude:0.5f64,sum:0f64,total:0f64};
    // The scaled coordinates overflow to NaN noise before 2200 doublings
    // even for a subnormal input. At the origin further terms are all zero.
    let result=repeat_until(2200,start,fn(o)=>!(o.index<oct),fn(i)=>fn(o)=>octave(o));
    return result.sum/result.total;
}
pub fn wave(x:f64,y:f64,z:f64,d:List<f64>,scale:f64,warp:f64,sharp:f64)->f64 {
    let bend=if n.truthy(warp) {(noise(x,y,z,0.9f64,2f64)-0.5f64)*warp*6f64} else {0f64};
    let v=r.dot([x,y,z],d)*scale+bend;
    let s=0.5f64+0.5f64*m.sin(v*3.141592653589793f64*2f64);
    return if n.truthy(sharp) {m.pow(s,1f64+sharp*12f64)} else {s};
}
pub fn white(x:f64,y:f64,z:f64,seed:f64)->f64 {
    return r.h3(n.round(x*97f64),n.round(y*97f64),n.round(z*97f64),seed);
}
pub fn brick(x:f64,y:f64,z:f64,w:f64,h:f64,mortar:f64,off:f64,along_z:Bool)->f64 {
    let a=if along_z {z} else {x};
    let row=floor(y/h);
    let u=a/w+(if n.truthy(n.remainder(row,2f64)) {off} else {0f64});
    let col=floor(u);let fu=u-col;let fv=y/h-row;
    let gap=mortar*m.min(w,h);
    if m.min(fu,1f64-fu)*w<gap||m.min(fv,1f64-fv)*h<gap {return 0f64;}
    return 0.5f64+0.5f64*r.h3(col,row,0f64,7f64);
}
pub fn checker(x:f64,y:f64,z:f64,scale:f64)->f64 {
    return n.bit_and(floor(x*scale)+floor(y*scale)+floor(z*scale),1f64);
}
fn sub(a:List<f64>,b:List<f64>)->List<f64> {
    return [a.at_or(0,0f64)-b.at_or(0,0f64),a.at_or(1,0f64)-b.at_or(1,0f64),a.at_or(2,0f64)-b.at_or(2,0f64)];
}
pub fn direction(a:List<f64>,b:List<f64>)->List<f64> {return sub(b,a);}
pub fn gradient(p:List<f64>,a:List<f64>,d:List<f64>)->f64 {
    let norm=r.dot(d,d);
    return r.clamp(r.dot(sub(p,a),d)/(if n.truthy(norm) {norm} else {1f64}));
}
fn fraction(v:f64,a:f64,b:f64)->f64 {
    return (v-a)/(if n.truthy(b-a) {b-a} else {1e-9f64});
}
pub fn remap(v:f64,a:f64,b:f64,c:f64,d:f64)->f64 {return r.L(c,d,r.clamp(fraction(v,a,b)));}
pub fn curve(v:f64,points:List<List<f64>>)->f64 {
    var x:f64=0f64;var y:f64=0f64;var first:Bool=true;var found:Bool=false;
    for point in points {
        let t=point.at_or(0,0f64);let u=point.at_or(1,0f64);
        if !found {
            found=v<=t;
            y=if first||!found {u} else {r.L(y,u,fraction(v,x,t))};
            first=false;x=t;
        }
    }
    return y;
}
pub fn step(v:f64,edges:List<f64>)->u32 {
    var count:u32=0;
    for edge in edges {if v>=edge {count=count+1;}}
    return count;
}
