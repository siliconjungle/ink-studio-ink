module StudioLensCaustic;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_math.ink" as g;
import "rig.ink" as r;

pub fn period(time:f64,d:f64)->f64 {return n.remainder(n.remainder(time,d)+d,d);}
pub fn unit(x:f64,y:f64,z:f64)->r.Point {return g.divide(r.point(x,y,z),m.hypot_all([x,y,z]));}
record Beam {ray:r.Point,transmission:f64,}
fn miss()->Beam {return Beam{ray:r.zero(),transmission:0f64};}
pub fn refract(ray:r.Point,normal:r.Point,n0:f64,n1:f64)->Beam {
    let cosine=m.max(0f64,m.min(1f64,-r.dot(ray,normal)));
    if cosine==0f64 {return miss();}
    let ratio=n0/n1;
    let squared=1f64-ratio*ratio*(1f64-cosine*cosine);
    if squared<=0f64 {return miss();}
    let outgoing=sqrt(squared);
    let k=ratio*cosine-outgoing;
    let rs=(n0*cosine-n1*outgoing)/(n0*cosine+n1*outgoing);
    let rp=(n1*cosine-n0*outgoing)/(n1*cosine+n0*outgoing);
    return Beam{ray:r.add(r.scale(ray,ratio),r.scale(normal,k)),transmission:1f64-(rs*rs+rp*rp)/2f64};
}
pub fn exitPoint(x:f64,y:f64,z:f64,d:f64,dir:r.Point)->r.Point {
    return r.point(x+dir.x/dir.z*(d-z),y+dir.y/dir.z*(d-z),d);
}
pub fn focus(p:r.Point,depth:f64,beam:Beam,transmission:f64)->r.Point {
    let far=(depth-p.z)/beam.ray.z;
    return r.point(p.x+far*beam.ray.x,p.y+far*beam.ray.y,transmission*beam.transmission);
}
pub fn coverage(x:f64,y:f64,w:f64,h:f64,ellipse:Bool)->Bool {
    if g.abs(x)>w || g.abs(y)>h {return false;}
    let a=x/w;
    let b=y/h;
    return !ellipse || a*a+b*b<=1f64;
}
pub fn image(focus:f64,angle:f64,width:f64,height:f64,w:f64,h:f64,nx:f64,ny:f64)->r.Point {
    let imageH=2f64*focus*m.tan(angle*3.141592653589793f64/180f64);
    let imageW=imageH*width/height;
    return r.point(imageW,imageH,w*h*width*height/(nx*ny*imageW*imageH));
}
pub fn weight(value:f64,open:f64,z:f64,point:Bool)->f64 {
    return value*open*(if point {m.pow(z,3f64)} else {1f64});
}
record Pose {cos:f64,sin:f64,px:f64,py:f64,}
pub fn pose(angle:f64,x:f64,y:f64)->Pose {
    let a=n.remainder(angle,6.283185307179586f64);
    let c=m.cos(a);
    let s=m.sin(a);
    return Pose{cos:c,sin:s,px:-x*c-y*s,py:x*s-y*c};
}
pub fn sample(index:f64,count:f64,size:f64)->f64 {return ((index+0.5f64)/count-0.5f64)*size;}
record Deposit {index:f64,amount:f64,}
pub fn deposit(hit:r.Point,amount:f64,pose:Pose,ox:f64,oy:f64,image:r.Point,w:f64,h:f64)->List<Deposit> {
    let u=(0.5f64+(ox+hit.x*pose.cos-hit.y*pose.sin)/image.x)*w-0.5f64;
    let v=(0.5f64-(oy+hit.x*pose.sin+hit.y*pose.cos)/image.y)*h-0.5f64;
    let ix=floor(u);
    let iy=floor(v);
    let du=u-ix;
    let dv=v-iy;
    var out:Buffer<Deposit>=Buffer.empty();
    for j in 0..2 {
        for i in 0..2 {
            let col=ix+f64_from_u32(i);
            let row=iy+f64_from_u32(j);
            if col>=0f64 && col<w && row>=0f64 && row<h {
                let x=if i==1 {du} else {1f64-du};
                let y=if j==1 {dv} else {1f64-dv};
                out=out.push(Deposit{index:(row*w+col)*3f64,amount:amount*hit.z*x*y});
            }
        }
    }
    return out.freeze();
}
pub fn weights(radius:f64)->List<f64> {
    var output:Buffer<f64>=Buffer.empty();
    var total:f64=0f64;
    for i in 0..25 {
        let offset=f64_from_u32(i)-radius;
        if offset<=radius {
            let x=offset/(radius*0.5f64);
            let value=m.exp(-0.5f64*(x*x));
            output=output.push(value);
            total=total+value;
        }
    }
    var scaled:Buffer<f64>=Buffer.empty();
    for value in output.freeze() {scaled=scaled.push(value/total);}
    return scaled.freeze();
}
// Work one scanline at a time so image size does not determine ABI
// allocation size. Each line is a sequence of interleaved RGB triples.
fn convolve(values:List<f64>,index:f64,kernel:List<f64>,radius:f64)->f64 {
    var result:f64=0f64;
    var offset:f64=index-radius*3f64;
    for k in kernel {
        if offset>=0f64 {result=result+k*values.at_or(n.uint32(offset),0f64);}
        offset=offset+3f64;
    }
    return result;
}
pub fn blurLine(values:List<f64>,kernel:List<f64>,radius:f64)->List<f64> {
    var result:Buffer<f64>=Buffer.empty();
    var index:f64=0f64;
    for value in values {
        result=result.push(convolve(values,index,kernel,radius));
        index=index+1f64;
    }
    return result.freeze();
}
record Interval {lo:f64,hi:f64,mid:f64,remaining:f64,}
pub fn start(back:f64,limit:f64,flat:Bool,sag:f64)->Interval {
    let lo=back-limit;
    let hi=back+limit;
    let mid=if flat {back+sag} else {(lo+hi)/2f64};
    return Interval{lo:lo,hi:hi,mid:mid,remaining:if flat {0f64} else {13f64}};
}
pub fn refine(state:Interval,back:f64,sag:f64)->Interval {
    let low=state.mid<back+sag;
    let lo=if low {state.mid} else {state.lo};
    let hi=if low {state.hi} else {state.mid};
    return Interval{lo:lo,hi:hi,mid:(lo+hi)/2f64,remaining:state.remaining-1f64};
}
fn clamped(x:f64,size:f64)->f64 {return m.max(-size,m.min(size,x));}
pub fn stencil(x:f64,y:f64,w:f64,h:f64)->List<r.Point> {
    let dx=w*1e-4f64;
    let dy=h*1e-4f64;
    let a=clamped(x+dx,w/2f64);
    let b=clamped(x-dx,w/2f64);
    let c=clamped(y+dy,h/2f64);
    let d=clamped(y-dy,h/2f64);
    return [r.point(a,y,a-b),r.point(b,y,0f64),r.point(x,c,c-d),r.point(x,d,0f64)];
}
pub fn surface(a:f64,b:f64,c:f64,d:f64,dx:f64,dy:f64)->r.Point {
    return unit((a-b)/dx,(c-d)/dy,-1f64);
}
pub fn incident(p:r.Point,pose:Pose,point:Bool)->r.Point {
    if point {return unit(p.x-pose.px,p.y-pose.py,p.z);}
    return r.point(0f64,0f64,1f64);
}
pub fn accumulate(rgb:r.Point,tint:r.Point,q:f64,channel:f64)->r.Point {
    if channel<0f64 {return r.add(rgb,r.scale(tint,q));}
    if channel==0f64 {return r.point(rgb.x+q*tint.x,rgb.y,rgb.z);}
    if channel==1f64 {return r.point(rgb.x,rgb.y+q*tint.y,rgb.z);}
    return r.point(rgb.x,rgb.y,rgb.z+q*tint.z);
}
pub fn expose(q:f64,exposure:f64)->f64 {return n.round(255f64*(-m.expm1(-q*exposure)));}
