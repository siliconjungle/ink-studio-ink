module StudioSplatPreview;
import "rig.ink" as r;
import "geometry_math.ink" as m;
import "js_math.ink" as math;

record Camera {view:r.Matrix,offset:r.Point,width:f64,height:f64,focal:f64,ortho:Bool,near:f64,far:f64,}
record Projection {visible:Bool,width:f64,height:f64,pixelsPerWorld:f64,}
record Frame {lo:r.Point,hi:r.Point,depth:f64,valid:Bool,}
fn transform(c:Camera,p:r.Point)->r.Point {
    let q=m.add(r.apply(c.view,p),c.offset);
    return r.point(q.x,q.y,-q.z);
}
fn corner(a:r.Point,b:r.Point,i:u32)->r.Point {
    return r.point(if (i&1)==0 {a.x} else {b.x},if (i&2)==0 {a.y} else {b.y},if (i&4)==0 {a.z} else {b.z});
}
fn include(f:Frame,c:Camera,p:r.Point)->Frame {
    let depth=if c.ortho {1f64} else {p.z};
    let x=p.x*c.focal/depth;
    let y=p.y*c.focal/depth;
    let lo=r.point(r.min(x,f.lo.x),r.min(y,f.lo.y),0f64);
    let hi=r.point(r.max(x,f.hi.x),r.max(y,f.hi.y),0f64);
    return Frame{lo:lo,hi:hi,depth:r.max(f.depth,p.z),valid:true};
}
fn clip(f:Frame,c:Camera,p:r.Point,q:r.Point,z:f64)->Frame {
    if (p.z<z&&q.z>z)||(p.z>z&&q.z<z) {
        let v=m.lerp(p,q,(z-p.z)/(q.z-p.z));
        return include(f,c,r.point(v.x,v.y,z));
    }
    return f;
}
fn outline(c:Camera,a:r.Point,b:r.Point)->Frame {
    let inf=f64_from_bits(9218868437227405312);
    let hi=r.point(inf,inf,0f64);
    var f:Frame=Frame{lo:hi,hi:m.mul(hi,-1f64),depth:0f64,valid:false};
    for i in 0..8 {
        let p=transform(c,corner(a,b,i));
        if p.z>=c.near&&p.z<=c.far {f=include(f,c,p);}
        let bits:List<u32>=[1,2,4];
        for bit in bits {
            if (i&bit)==0 {
                let q=transform(c,corner(a,b,i+bit));
                f=clip(f,c,p,q,c.near);
                f=clip(f,c,p,q,c.far);
            }
        }
    }
    return f;
}
fn axis(c:Camera,p:r.Point,dir:r.Point)->r.Point {
    let v=r.apply(c.view,dir);
    let depth=r.max(c.near,p.z);
    return if c.ortho {r.point(v.x,v.y,0f64)} else {r.point(v.x+p.x/depth*v.z,v.y+p.y/depth*v.z,0f64)};
}
fn scale(c:Camera,p:r.Point,first:r.Point,second:r.Point)->f64 {
    let u=axis(c,p,first);
    let v=axis(c,p,second);
    let a=m.dot(u,u);
    let b=m.dot(u,v);
    let d=m.dot(v,v);
    let tangent=sqrt((a+d+m.len(r.point(a-d,2f64*b,0f64)))/2f64);
    return if tangent==0f64 {0f64} else {m.abs(u.x*v.y-u.y*v.x)/tangent};
}
pub fn project(c:Camera,a:r.Point,b:r.Point,basis:Bool,u:r.Point,v:r.Point)->Projection {
    let f=outline(c,a,b);
    if !f.valid {return Projection{visible:false,width:0f64,height:0f64,pixelsPerWorld:0f64};}
    let width=f.hi.x-f.lo.x;
    let height=f.hi.y-f.lo.y;
    let horizontal=f.lo.x<c.width/2f64&&f.hi.x> -c.width/2f64&&width>0f64;
    let vertical=f.lo.y<c.height/2f64&&f.hi.y> -c.height/2f64&&height>0f64;
    let density=c.focal/(if c.ortho {1f64} else {f.depth});
    let factor=if basis {scale(c,transform(c,m.lerp(a,b,0.5f64)),u,v)} else {1f64};
    return Projection{visible:horizontal&&vertical,width:width,height:height,pixelsPerWorld:density*factor};
}
record Tier {feature:f64,work:f64,}
record Level {index:u32,featurePixels:f64,size:Bool,work:Bool,pixels:Bool,}
pub fn inspect(tiers:List<Tier>,density:f64,minPixels:f64,minWorld:f64,budget:f64)->Level {
    var i:u32=0;
    var result:Level=Level{index:0,featurePixels:0f64,size:false,work:false,pixels:false};
    for t in tiers {
        if !result.size&&!result.work&&!result.pixels {
            let size=i>0&&t.feature<minWorld;
            let work=i>0&&t.work>budget;
            let pixels=i>0&&t.feature*density<minPixels;
            if size||work||pixels {
                result=Level{index:result.index,featurePixels:result.featurePixels,size:size,work:work,pixels:pixels};
            } else {result=Level{index:i,featurePixels:t.feature*density,size:false,work:false,pixels:false};}
        }
        i=i+1;
    }
    return result;
}
pub fn art(width:f64,height:f64,size:f64)->List<f64> {return [ceil(width/size),ceil(height/size)];}
pub fn focal(height:f64,tangent:f64,distance:f64)->f64 {return height/(2f64*tangent*distance);}
pub fn menger(i:f64,gap:f64,scale:f64)->List<f64> {
    let n=i+1f64;
    let samples=math.pow(3f64,n);
    return [n,samples,2f64*gap*scale/math.pow(3f64,i),math.pow(samples,3f64)*n];
}
