module StudioPortfieldSample;
import "rig.ink" as r;
import "noise.ink" as noise;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "geometry_profile.ink" as g;

record Range {lo:f64,hi:f64,}
fn search(s:Range,min:f64,span:f64,count:f64,x:f64,inclusive:Bool)->Range {
    let mid=s.lo+floor((s.hi-s.lo)/2f64);
    let center=min+span*((mid+0.5f64)/count);
    if center<x || inclusive && center==x {return Range{..s,lo:mid+1f64};}
    return Range{..s,hi:mid};
}
pub fn boundary(min:f64,max:f64,count:f64,x:f64,inclusive:Bool)->f64 {
    return repeat_until(54,Range{lo:0f64,hi:count},fn(s)=>s.lo>=s.hi,
        fn(i)=>fn(s)=>search(s,min,max-min,count,x,inclusive)).lo;
}
pub fn seed(chars:List<u32>,initial:u32)->u32 {
    let h=foldl(chars,initial,fn(c)=>fn(v)=>(v^c)*16777619);
    return if h==0 {1} else {h};
}
pub fn random(key:u32,i:u32)->f64 {return f64_from_u32(noise.random_word(key,i))/4294967296f64;}
pub fn span(lo:f64,hi:f64,o:f64,s:f64,j:f64)->Range {
    return Range{lo:ceil((lo-o)/s-j/2f64),hi:floor((hi-o)/s+j/2f64)};
}
pub fn cell(index:f64,first:List<f64>,counts:List<f64>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    var k:f64=index;
    var i:u32=0;
    for size in counts {
        out=out.push(first.at_or(i,0f64)+n.remainder(k,size));
        k=floor(k/size);
        i=i+1;
    }
    return out.freeze();
}
pub fn scatter(cell:List<f64>,o:List<f64>,s:List<f64>,j:f64,key:u32)->List<f64> {
    return cell.map_indexed(fn(i)=>fn(x)=>o.at_or(i,0f64)+(x+(random(key,i)-0.5f64)*j)*s.at_or(i,0f64));
}
pub fn length3(p:r.Point)->f64 {return m.hypot_all([p.x,p.y,p.z]);}
pub fn dist(a:r.Point,b:r.Point)->f64 {return length3(r.sub(a,b));}
pub fn area(a:r.Point,b:r.Point,c:r.Point)->f64 {return 0.5f64*length3(r.cross(r.sub(b,a),r.sub(c,a)));}
pub fn stratum(i:u32,count:f64,total:f64,key:u32)->f64 {return (f64_from_u32(i)+random(key,3*i))*total/count;}
record Hit {p:r.Point,weights:r.Point,}
pub fn triangle(a:r.Point,b:r.Point,c:r.Point,key:u32,i:u32)->Hit {
    let s=sqrt(random(key,3*i+1));
    let t=random(key,3*i+2);
    let w=r.point(1f64-s,s*(1f64-t),s*t);
    return Hit{weights:w,p:r.add(r.add(r.add(r.zero(),r.scale(a,w.x)),r.scale(b,w.y)),r.scale(c,w.z))};
}
fn sagitta(a:r.Point,b:r.Point,p:r.Point)->f64 {
    let line=r.sub(b,a);
    let q=r.dot(line,line);
    if q<1e-20f64 {return 0f64;}
    let delta=r.sub(p,a);
    return 8f64*length3(r.add(delta,r.scale(line,-r.dot(line,delta)/q)))/q;
}
fn width(a:r.Point,b:r.Point,c:r.Point,d:r.Point,l:r.Point,h:r.Point,p:r.Point)->f64 {
    return m.max(m.max(dist(a,b),dist(d,c)),m.max(2f64*dist(l,p),2f64*dist(p,h)));
}
pub fn split(a:r.Point,b:r.Point,c:r.Point,d:r.Point,l:r.Point,h:r.Point,u:r.Point,v:r.Point,p:r.Point,s:f64,k:f64)->u32 {
    let du=width(a,b,c,d,l,h,p);
    let dv=width(a,d,c,b,u,v,p);
    let cu=dist(p,r.scale(r.add(l,h),0.5f64));
    let cv=dist(p,r.scale(r.add(u,v),0.5f64));
    let bend=if k==0f64 {0f64} else {m.max(sagitta(l,h,p),sagitta(u,v,p))};
    let target=s/m.min(8f64,1f64+k*s*bend);
    let x=du>target || cu>s*0.12f64;
    let y=dv>target || cv>s*0.12f64;
    if x && (!y || du+cu>=dv+cv) {return 1;}
    return if x || y {2} else {0};
}
pub fn jitter(mid:f64,a:f64,b:f64,k:f64,key:u32,i:u32)->f64 {return mid+(random(key,i)-0.5f64)*k*(b-a);}
pub fn axis(a:f64,b:f64,i:f64,size:f64)->f64 {return a+(b-a)*i/size;}
pub fn grid(lo:f64,hi:f64,s:f64)->f64 {return ceil((hi-lo)/s);}
pub fn centroid(cells:List<r.Point>,points:List<g.UV>)->List<r.Point> {
    var sums:Buffer<r.Point>=buffer_fill(length(points),r.zero());
    for cell in cells {
        var best:f64=f64_from_bits(9218868437227405312);
        var index:u32=0;
        var owner:u32=0;
        for point in points {
            let x=cell.x-point.x;
            let y=cell.y-point.y;
            let q=x*x+y*y;
            if q<best {best=q;owner=index;}
            index=index+1;
        }
        let old=sums.at_or(owner,r.zero());
        sums=sums.set(owner,r.add(old,r.point(cell.x*cell.z,cell.y*cell.z,cell.z)));
    }
    return sums.freeze();
}
pub fn move(x:f64,y:f64,sum:r.Point,k:f64)->g.UV {
    return g.uv(x+(sum.x/sum.z-x)*k,y+(sum.y/sum.z-y)*k);
}
pub fn unit(p:r.Point)->r.Point {
    let h=length3(p);
    if h==0f64 {return r.zero();}
    return r.point(p.x/h,p.y/h,p.z/h);
}
pub fn sub(a:r.Point,b:r.Point)->r.Point {return r.sub(a,b);}
pub fn cross(a:r.Point,b:r.Point)->r.Point {return r.cross(a,b);}
pub fn plane(p:r.Point,normal:r.Point)->r.Point {return unit(r.add(p,r.scale(normal,-r.dot(p,normal))));}
pub fn patchArea(a:r.Point,b:r.Point,c:r.Point,d:r.Point)->f64 {
    let cb=r.sub(c,b);
    return 0.5f64*(length3(r.cross(r.sub(a,b),cb))+length3(r.cross(cb,r.sub(d,b))));
}
fn tau()->f64 {return 6.283185307179586f64;}
pub fn sphereArea(rad:f64)->f64 {return 2f64*tau()*rad*rad;}
pub fn coord(id:f64,phase:f64,capacity:f64)->g.UV {
    let t=n.remainder(phase,tau())/tau()+id*((3f64-sqrt(5f64))/2f64);
    return g.uv(t-floor(t),(id+0.5f64)/capacity);
}
record Sample {point:r.Point,normal:r.Point,tangent:r.Point,}
pub fn sphere(origin:r.Point,pole:r.Point,right:r.Point,around:r.Point,radius:f64,u:f64,v:f64)->Sample {
    let ring=2f64*sqrt(v*(1f64-v));
    let c=m.cos(u*tau());
    let s=m.sin(u*tau());
    let normal=r.add(r.add(r.scale(pole,1f64-2f64*v),r.scale(right,ring*c)),r.scale(around,ring*s));
    return Sample{normal:normal,point:r.add(origin,r.scale(normal,radius)),tangent:r.add(r.scale(around,c),r.scale(right,-s))};
}
pub fn segment(cdf:List<f64>,progress:f64)->g.UV {
    let mass=cdf.at_or(length(cdf)-1,0f64);
    var lo:u32=0;
    var hi:u32=length(cdf)-1;
    for i in g.indices(9) {
        if lo+1<hi {
            let mid=quot_or(lo+hi,2,0);
            if cdf.at_or(mid,0f64)/mass<=progress {lo=mid;} else {hi=mid;}
        }
    }
    let a=cdf.at_or(lo,0f64);
    return g.uv(f64_from_u32(lo),r.sat((progress*mass-a)/(cdf.at_or(hi,0f64)-a)));
}
pub fn spacing(mass:f64,capacity:f64,weight:f64)->f64 {return sqrt(mass/capacity)/sqrt(weight);}
