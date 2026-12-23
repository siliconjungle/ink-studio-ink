module StudioPortPixelFilter;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "rig.ink" as r;

pub fn weights(radius:f64,box:Bool,sigma:f64)->List<f64> {
    var values:Buffer<f64>=Buffer.empty();
    var sum:f64=0f64;
    for i in 0..129 {
        let x=f64_from_u32(i);
        if x<=2f64*radius {
            let d=(x-radius)/sigma;
            let weight=if box || x==radius { 1f64 } else { m.exp(-0.5f64*(d*d)) };
            values=values.push(weight);
            sum=sum+weight;
        }
    }
    var normalized:Buffer<f64>=Buffer.empty();
    for v in values.freeze() { normalized=normalized.push(v/sum); }
    return normalized.freeze();
}
pub fn length_step(sum:f64,x:f64,y:f64,a:f64,b:f64)->f64 { return sum+m.hypot(x-a,y-b); }
pub fn interpolate(a:f64,b:f64,d:f64,start:f64,end:f64)->f64 {
    let t=if end==start { 0f64 } else { (d-start)/(end-start) };
    return a+(b-a)*t;
}
pub fn scale(x:f64,t:f64)->f64 { return x*t; }
pub fn ratio(x:f64,y:f64)->f64 { return x/y; }
pub fn path(x:f64,y:f64,u:f64,v:f64,t:f64,falloff:String)->r.Point {
    let w=if falloff=="start" { 1f64-t } else { if falloff=="end" { t } else { 1f64 } };
    return r.point(x-u,y-v,w);
}
pub fn effective(t:r.Point,linear:Bool)->List<r.Point> {
    if !linear { return [r.point(n.round(t.x),n.round(t.y),t.z)]; }
    let u=floor(t.x);
    let v=floor(t.y);
    let x=t.x-u;
    let y=t.y-v;
    return [r.point(u,v,t.z*(1f64-x)*(1f64-y)),r.point(u+1f64,v,t.z*x*(1f64-y)),
        r.point(u,v+1f64,t.z*(1f64-x)*y),r.point(u+1f64,v+1f64,t.z*x*y)];
}
record Halo { left:f64,right:f64,top:f64,bottom:f64, }
record Plan { halo:Halo,tw:f64,th:f64,tiles:f64,samples:f64,gather:Bool,scratch:f64, }
pub fn layout(w:f64,h:f64,sx:f64,sy:f64,radius:f64,taps:List<r.Point>,count:f64,row:Bool)->Plan {
    var l:f64=radius;
    var t:f64=radius;
    var b:f64=radius;
    var edge:f64=radius;
    for tap in taps {
        l=m.max(l,-tap.x);
        edge=m.max(edge,tap.x);
        t=m.max(t,-tap.y);
        b=m.max(b,tap.y);
    }
    let halo=Halo{left:l,right:edge,top:t,bottom:b};
    let pixels=w*h;
    if sx==0f64 || count==0f64 {
        let scratch=if count==0f64 { 0f64 } else { pixels*(if row { 48f64 } else { 32f64 })+32f64 };
        return Plan{halo:halo,tw:w,th:h,tiles:1f64,samples:pixels*count,gather:false,scratch:scratch};
    }
    let tw=m.min(w,sx);
    let th=m.min(h,sy);
    let rows=ceil(h/th);
    let extended=(tw+l+edge)*(th+t+b);
    let gather=(!row) && extended>m.max(262144f64,4f64*tw*th);
    let samples=if row { (2f64*pixels+w*rows*2f64*radius)*(2f64*radius+1f64) } else { pixels*count };
    let scratch=(if gather { 0f64 } else { extended*16f64 })+(if row { tw*(th+t+b)*16f64 } else { 0f64 })+52f64;
    return Plan{halo:halo,tw:tw,th:th,tiles:ceil(w/tw)*rows,samples:samples,gather:gather,scratch:scratch};
}
fn axis(x:f64,w:f64,edge:String)->f64 {
    if edge=="wrap" { return n.remainder(n.remainder(x,w)+w,w); }
    if edge=="clamp" { return m.max(0f64,m.min(w-1f64,x)); }
    return if x>=0f64 && x<w { x } else { -1f64 };
}
pub fn addresses(columns:List<f64>,y:f64,w:f64,h:f64,taps:List<r.Point>,edge:String)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    for x in columns {
        for tap in taps {
            let u=axis(x+tap.x,w,edge);
            let v=axis(y+tap.y,h,edge);
            result=result.push(if u<0f64 || v<0f64 { -1f64 } else { v*w+u });
        }
    }
    return result.freeze();
}
fn byte(x:f64)->f64 { return n.round(m.max(0f64,m.min(255f64,x))); }
fn output(v:f64,a:f64,finish:Bool)->f64 {
    let sample=m.fround(v);
    if !finish { return sample; }
    return if byte(a)>0f64 { byte(255f64*sample/a) } else { 0f64 };
}
// The first pass premultiplies and rounds to f32 before accumulation.
// A separable pass rounds again before the vertical filter samples it.
pub fn convolve(columns:List<f64>,samples:List<f64>,taps:List<r.Point>,first:Bool,finish:Bool)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var offset:u32=0;
    for column in columns {
        var sum:r.Point=r.zero();
        var alpha:f64=0f64;
        for tap in taps {
            let a=samples.at_or(offset+3,0f64);
            let rgb=r.point(samples.at_or(offset,0f64),samples.at_or(offset+1,0f64),samples.at_or(offset+2,0f64));
            let value=if first { r.point(m.fround(rgb.x*a/255f64),m.fround(rgb.y*a/255f64),m.fround(rgb.z*a/255f64)) } else { rgb };
            sum=r.add(sum,r.scale(value,tap.z));
            alpha=alpha+a*tap.z;
            offset=offset+4;
        }
        let a=m.fround(alpha);
        result=result.push(output(sum.x,a,finish));
        result=result.push(output(sum.y,a,finish));
        result=result.push(output(sum.z,a,finish));
        result=result.push(if finish { byte(a) } else { a });
    }
    return result.freeze();
}
