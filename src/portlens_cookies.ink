module StudioLensCookies;
import "rig.ink" as r;
import "js_number.ink" as n;
import "js_math.ink" as m;
import "geometry_math.ink" as g;

pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn unit(a:r.Point)->r.Point {return g.divide(a,m.hypot_all([a.x,a.y,a.z]));}
fn uv(x:f64,scale:f64,offset:f64,wrap:Bool)->f64 {
    let t=(x-0.5f64)*scale+0.5f64+offset;
    if wrap {return n.remainder(n.remainder(t,1f64)+1f64,1f64);}
    return t;
}
pub fn project(p:r.Point,u:r.Point,v:r.Point,d:f64,s:f64,t:f64,a:f64,b:f64,wrap:Bool)->r.Point {
    if d<=0f64 {return r.point(0f64,0f64,0f64);}
    let x=0.5f64-r.dot(p,u)/d;
    let y=0.5f64-r.dot(p,v)/d;
    if x<0f64 || x>=1f64 || y<0f64 || y>=1f64 {return r.point(0f64,0f64,0f64);}
    return r.point(uv(x,s,a,wrap),uv(y,t,b,wrap),1f64);
}
record Tap {index:f64,weight:f64,}
fn clamp(x:f64,size:f64)->f64 {return m.max(0f64,m.min(size-1f64,x));}
pub fn taps(w:f64,h:f64,u:f64,v:f64,nearest:Bool)->List<Tap> {
    if u<0f64 || v<0f64 || u>=1f64 || v>=1f64 {return [];}
    if nearest {return [Tap{index:(floor(v*h)*w+floor(u*w))*4f64,weight:1f64}];}
    let x=u*w-0.5f64;
    let y=v*h-0.5f64;
    let ix=floor(x);
    let iy=floor(y);
    let fx=x-ix;
    let fy=y-iy;
    var output:Buffer<Tap>=Buffer.empty();
    for j in 0..2 {
        for i in 0..2 {
            let at=clamp(iy+f64_from_u32(j),h)*w+clamp(ix+f64_from_u32(i),w);
            let a=if i==1 {fx} else {1f64-fx};
            let b=if j==1 {fy} else {1f64-fy};
            output=output.push(Tap{index:at*4f64,weight:a*b});
        }
    }
    return output.freeze();
}
pub fn accumulate(a:f64,b:f64,weight:f64)->f64 {return a+b/255f64*weight;}
fn fract(x:f64)->f64 {return x-floor(x);}
fn stencil(kind:f64,u:f64,v:f64,f:f64,t:f64,phase:f64,palette:f64)->f64 {
    if kind==0f64 {return if fract(u*f+phase)<t {0f64} else {-1f64};}
    if kind==1f64 {return if n.remainder(floor(u*f+phase)+floor(v*f),2f64)==0f64 {0f64} else {-1f64};}
    let x=u-0.5f64;
    let y=v-0.5f64;
    let radius=m.hypot_all([x,y]);
    if kind==2f64 {return if fract(radius*f*2f64+phase)<t {0f64} else {-1f64};}
    if kind==3f64 {
        let a=m.atan2(y,x);
        return if radius<0.46f64 && radius>0.1f64 && g.abs(m.sin(a*f/2f64+radius*3f64+phase))<t {0f64} else {-1f64};
    }
    let row=v*m.max(1f64,f*0.7f64);
    let cx=fract(u*f);
    let cy=fract(row);
    let margin=t*0.12f64;
    if cx>margin && cx<1f64-margin && cy>margin && cy<1f64-margin && radius<0.66f64 {
        return n.remainder(floor(u*f)+3f64*floor(row),m.max(1f64,palette));
    }
    return -1f64;
}
pub fn pattern(kind:f64,w:f64,h:f64,start:f64,count:f64,f:f64,t:f64,phase:f64,ink:r.Point,paper:r.Point,palette:List<r.Point>)->List<f64> {
    var bytes:Buffer<f64>=Buffer.empty();
    for i in 0..256 {
        if f64_from_u32(i)<count {
            let pixel=start+f64_from_u32(i);
            let x=pixel-floor(pixel/w)*w;
            let y=floor(pixel/w);
            let idx=stencil(kind,(x+0.5f64)/w,(y+0.5f64)/h,f,t,phase,f64_from_u32(length(palette)));
            let rgb=if idx<0f64 {paper} else {palette.at_or(n.uint32(idx),ink)};
            bytes=bytes.push(rgb.x).push(rgb.y).push(rgb.z).push(255f64);
        }
    }
    return bytes.freeze();
}
