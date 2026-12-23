module StudioPortPixel;
import "js_math.ink" as m;
import "rig.ink" as r;

fn clamp(x:f64,hi:f64)->f64 { return m.min(hi,m.max(0f64,x)); }
pub fn center(x:f64,w:f64)->f64 { return (x+0.5f64)/w; }
pub fn affine(u:f64,v:f64,a:r.Point,b:r.Point)->r.Point {
    return r.point(a.x*u+a.y*v+a.z,b.x*u+b.y*v+b.z,1f64);
}

// Shared by image filtering and UV composition. Coordinates have already
// been floored, so the remainder is exact throughout the UV work budget.
fn axis(x:f64,w:f64,mode:f64)->f64 {
    if mode==0f64 { return clamp(x,w-1f64); }
    if mode==1f64 { return if x>=0f64 && x<w { x } else { -1f64 }; }
    let period=if mode==2f64 { w } else { w*2f64 };
    let phase=x-floor(x/period)*period;
    return if phase<w { phase } else { period-1f64-phase };
}
record Footprint { a:f64,b:f64,c:f64,d:f64,u:f64,v:f64, }
fn index(x:f64,y:f64,w:f64)->f64 {
    if x<0f64 || y<0f64 { return -1f64; }
    return y*w+x;
}
pub fn footprint(x:f64,y:f64,w:f64,h:f64,s:f64,t:f64,linear:Bool)->Footprint {
    let shift=if linear { 0.5f64 } else { 0f64 };
    let i=floor(x-shift);
    let j=floor(y-shift);
    let l=axis(i,w,s);
    let right=axis(i+1f64,w,s);
    let top=axis(j,h,t);
    let bottom=axis(j+1f64,h,t);
    return Footprint{a:index(l,top,w),b:index(right,top,w),c:index(l,bottom,w),d:index(right,bottom,w),
        u:if linear { x-shift-i } else { 0f64 },v:if linear { y-shift-j } else { 0f64 }};
}
pub fn taps(u:f64,v:f64,w:f64,h:f64,s:f64,t:f64,linear:Bool)->Footprint {
    return footprint(u*w,v*h,w,h,s,t,linear);
}
record Weights { a:f64,b:f64,c:f64,d:f64, }
pub fn weights(u:f64,v:f64)->Weights {
    return Weights{a:(1f64-u)*(1f64-v),b:u*(1f64-v),c:(1f64-u)*v,d:u*v};
}
record Color { red:f64,green:f64,blue:f64,alpha:f64, }
pub fn add(red:f64,green:f64,blue:f64,alpha:f64,x:f64,y:f64,z:f64,a:f64,w:f64)->Color {
    let k=a/255f64*w;
    return Color{red:red+x*k,green:green+y*k,blue:blue+z*k,alpha:alpha+k};
}
fn rounded(n:f64)->f64 {
    let whole=floor(n);
    return if n-whole>=0.5f64 { whole+1f64 } else { whole };
}
pub fn paint(x:f64,y:f64,z:f64,a:f64,coverage:f64)->Color {
    let alpha=rounded(clamp(a*coverage,1f64)*255f64);
    if alpha==0f64 { return Color{red:0f64,green:0f64,blue:0f64,alpha:0f64}; }
    return Color{red:rounded(clamp(x/a,255f64)),green:rounded(clamp(y/a,255f64)),
        blue:rounded(clamp(z/a,255f64)),alpha:alpha};
}
pub fn gather(p:r.Point,u:f64,v:f64,a:f64,w:f64)->r.Point {
    let k=a*w;
    return r.point(p.x+u*k,p.y+v*k,p.z+k);
}
pub fn resolve(p:r.Point,coverage:f64)->r.Point {
    if p.z==0f64 { return r.zero(); }
    return r.point(p.x/p.z,p.y/p.z,coverage*m.min(1f64,p.z));
}
fn wrap(x:f64)->f64 { return x-floor(x); }
fn continuous(x:f64,mode:f64)->f64 {
    if mode<0f64 { return x; }
    if mode==2f64 && (x<0f64 || x>1f64) { return wrap(x); }
    return clamp(x,1f64);
}
pub fn displacement(u:f64,v:f64,x:f64,y:f64,cx:f64,cy:f64,sx:f64,sy:f64,mode:f64)->r.Point {
    let a=u-(x-cx)*sx;
    let b=v-(y-cy)*sy;
    let inside=a>=0f64 && a<=1f64 && b>=0f64 && b<=1f64;
    return r.point(continuous(a,mode),continuous(b,mode),if mode!=1f64 || inside { 1f64 } else { 0f64 });
}
pub fn scale(amount:f64,k:f64,span:f64)->f64 { return amount*k/span; }
pub fn refract(u:f64,v:f64,w:f64,h:f64,left:f64,right:f64,top:f64,bottom:f64,height:f64,ior:f64,depth:f64)->r.Point {
    let dx=(right-left)*height/2f64;
    let dy=(bottom-top)*height/2f64;
    let len=m.hypot_all([dx,dy,1f64]);
    if !(len<m.infinity()) { return r.point(0f64,0f64,-1f64); }
    let n=1f64/len;
    let ratio=1f64/ior;
    let k=ratio*n-sqrt(m.max(0f64,1f64-ratio*ratio*(1f64-n*n)));
    let z=ratio-k*n;
    return r.point(u-k*dx*n*depth/z/w,v-k*dy*n*depth/z/h,1f64);
}
pub fn polar(u:f64,v:f64,w:f64,h:f64,cx:f64,cy:f64,lo:f64,hi:f64,angle:f64,clockwise:Bool,strip:Bool)->r.Point {
    let fit=m.min(w,h);
    let direction=if clockwise { 1f64 } else { -1f64 };
    let tau=6.283185307179586f64;
    let base=wrap(angle);
    if strip {
        let dx=(u-cx)*w/fit;
        let dy=(v-cy)*h/fit;
        let radius=m.hypot(dx,dy);
        let x=wrap(direction*(m.atan2(dy,dx)/tau-base));
        if radius<lo || radius>hi { return r.point(x,0f64,0f64); }
        return r.point(x,(radius-lo)/(hi-lo),1f64);
    }
    let theta=(base+direction*u)*tau;
    let radius=(lo+(hi-lo)*v)*fit;
    return r.point(cx+m.cos(theta)*radius/w,cy+m.sin(theta)*radius/h,1f64);
}
// Batches cover whole rows. Refraction receives one extra row on each
// available side so the gradient stencil is independent of batch size.
record Strip { width:u32,height:u32,start:u32,count:u32,channels:u32, }
record Projection { kind:String,a:r.Point,b:r.Point,w:f64,h:f64,clockwise:Bool,strip:Bool, }
fn project(q:Projection,s:Strip,data:List<f64>,i:u32)->r.Point {
    let y=quot_or(i,s.width,0);
    let x=i-y*s.width;
    let u=center(f64_from_u32(x),f64_from_u32(s.width));
    let v=center(f64_from_u32(s.start+y),f64_from_u32(s.height));
    if q.kind=="field" { return affine(u,v,q.a,q.b); }
    if q.kind=="polar" { return polar(u,v,q.w,q.h,q.a.x,q.a.y,q.b.x,q.b.y,q.a.z,q.clockwise,q.strip); }
    if q.kind=="displace" {
        let j=i*s.channels;
        return displacement(u,v,data.at_or(j,0f64),data.at_or(j+s.channels-1,0f64),q.a.x,q.a.y,q.b.x,q.b.y,q.a.z);
    }
    let j=if s.start>0 { i+s.width } else { i };
    let left=if x>0 { j-1 } else { j };
    let right=if x+1<s.width { j+1 } else { j };
    let top=if y+s.start>0 { j-s.width } else { j };
    let bottom=if y+s.start+1<s.height { j+s.width } else { j };
    return refract(u,v,q.w,q.h,data.at_or(left,0f64),data.at_or(right,0f64),
        data.at_or(top,0f64),data.at_or(bottom,0f64),q.a.x,q.a.y,q.a.z);
}
pub fn coordinates(q:Projection,s:Strip,data:List<f64>)->List<f64> {
    let ticks:Buffer<u32>=buffer_fill(s.count*s.width,0);
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    var failure:u32=0;
    for tick in ticks.freeze() {
        let p=project(q,s,data,i);
        if failure==0 {
            if p.z<0f64 { failure=1; }
            else { if !(m.abs(p.x)<=1e9f64 && m.abs(p.y)<=1e9f64) { failure=2; } }
        }
        out=out.push(p.x);
        out=out.push(p.y);
        if q.kind=="polar" || (q.kind=="displace" && q.a.z>=0f64) { out=out.push(p.z); }
        i=i+1;
    }
    if failure==1 { return [-1f64]; }
    if failure==2 { return []; }
    return out.freeze();
}
pub fn bilinear(a:f64,b:f64,c:f64,d:f64,u:f64,v:f64)->f64 {
    let top=a+(b-a)*u;
    let low=c+(d-c)*u;
    return top+(low-top)*v;
}
pub fn advect(x:f64,y:f64,dx:f64,dy:f64,w:f64,h:f64)->r.Point {
    return r.point((x+dx)/w,(y+dy)/h,1f64);
}
pub fn offset(x:f64,y:f64,k:f64,confidence:f64,threshold:f64)->r.Point {
    if confidence<threshold { return r.zero(); }
    return r.point(k*x,k*y,0f64);
}
