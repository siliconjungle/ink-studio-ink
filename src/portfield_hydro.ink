module StudioPortfieldHydro;
import "geometry_profile.ink" as g;
import "geometry_math.ink" as v;
import "rig.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Grid {x:f64,z:f64,w:u32,h:u32,cell:f64,}
fn f(i:u32)->f64 {return f64_from_u32(i);}
fn at(p:List<f64>,i:u32)->f64 {return p.at_or(i,0f64);}
fn col(c:Grid,i:u32)->u32 {return rem_or(i,c.w,0);}
fn row(c:Grid,i:u32)->u32 {return n.uint32(floor(f(i)/f(c.w)));}
fn point(c:Grid,i:u32)->List<f64> {return [c.x+f(col(c,i))*c.cell,c.z+f(row(c,i))*c.cell];}
pub fn points(c:Grid)->List<List<f64>> {return g.indices(c.w*c.h).map(fn(i)=>point(c,i));}
fn span(c:Grid,i:u32,j:u32)->f64 {
    return if col(c,i)!=col(c,j) && row(c,i)!=row(c,j) {c.cell*1.4142135623730951f64} else {c.cell};
}
fn unit(x:f64)->f64 {return m.min(1f64,m.max(0f64,x));}
record Tap {ids:List<u32>,x:f64,z:f64,}
pub fn tap(c:Grid,x:f64,z:f64)->Tap {
    let s=(x-c.x)/c.cell;
    let t=(z-c.z)/c.cell;
    if !is_finite(s) || !is_finite(t) || s< -1e-8f64 || t< -1e-8f64 || s>f(c.w-1)+1e-8f64 || t>f(c.h-1)+1e-8f64 {
        return Tap{ids:[],x:0f64,z:0f64};
    }
    let i=m.min(f(c.w-2),m.max(0f64,floor(s)));
    let j=m.min(f(c.h-2),m.max(0f64,floor(t)));
    let a=n.uint32(j)*c.w+n.uint32(i);
    return Tap{ids:[a,a+1,a+c.w,a+c.w+1],x:unit(s-i),z:unit(t-j)};
}
pub fn bilinear(q:Tap,p:List<f64>)->f64 {
    let lo=at(p,0)+(at(p,1)-at(p,0))*q.x;
    let hi=at(p,2)+(at(p,3)-at(p,2))*q.x;
    return lo+(hi-lo)*q.z;
}
record Erosion {strength:f64,areaExponent:f64,slopeExponent:f64,areaUnit:f64,maxDepth:f64,steps:u32,}
record Bed {elevation:f64,depth:f64,}
pub fn candidates(lakes:List<Bool>,receiver:List<f64>,areas:List<f64>,minimum:f64)->List<Bool> {
    return lakes.map_indexed(fn(i)=>fn(lake)=>!lake && at(receiver,i)>=0f64 && at(areas,i)>=minimum);
}
fn bed(rows:List<Bed>,i:u32)->Bed {return rows.at_or(i,Bed{elevation:0f64,depth:0f64});}
fn erode(c:Grid,e:Erosion,rows:List<Bed>,i:u32,j:u32,area:f64)->Bed {
    let old=bed(rows,i);
    let drop=old.elevation-bed(rows,j).elevation;
    if drop<=0f64 || e.strength==0f64 {return old;}
    let slope=drop/span(c,i,j);
    let rate=e.strength/f(e.steps)*m.pow(area/e.areaUnit,e.areaExponent)*m.pow(slope,e.slopeExponent);
    let delta=m.min(rate,m.min(drop,m.max(0f64,e.maxDepth-old.depth)));
    return Bed{elevation:old.elevation-delta,depth:old.depth+delta};
}
fn step(c:Grid,e:Erosion,rows:List<Bed>,receiver:List<f64>,areas:List<f64>,valid:List<Bool>)->List<Bed> {
    return rows.map_indexed(fn(i)=>fn(b)=>if valid.at_or(i,false) {erode(c,e,rows,i,n.uint32(at(receiver,i)),at(areas,i))} else {b});
}
pub fn incise(c:Grid,e:Erosion,heights:List<f64>,receiver:List<f64>,areas:List<f64>,valid:List<Bool>)->List<Bed> {
    let start=heights.map(fn(x)=>Bed{elevation:x,depth:0f64});
    return foldl(g.indices(e.steps),start,fn(i)=>fn(rows)=>step(c,e,rows,receiver,areas,valid));
}
record Climate {sun:r.Point,humidity:f64,rain:f64,uplift:f64,temperature:f64,lapse:f64,insolation:f64,gain:f64,waterRange:f64,}
record Wind {dx:f64,dz:f64,span:f64,order:List<u32>,}
fn alignment(d:List<f64>,w:List<f64>)->f64 {return (at(d,0)*at(w,0)+at(d,1)*at(w,1))/m.hypot(at(d,0),at(d,1));}
fn address(c:Grid,x:f64,z:f64)->u32 {
    if x<0f64 || z<0f64 || x>=f(c.w) || z>=f(c.h) {return c.w*c.h;}
    return n.uint32(z)*c.w+n.uint32(x);
}
fn sweep(c:Grid,i:u32,dx:f64,dz:f64)->u32 {
    let x=col(c,i);
    let z=row(c,i);
    let j=if dx<0f64 {c.w-1-x} else {x};
    let k=if dz<0f64 {c.h-1-z} else {z};
    return k*c.w+j;
}
pub fn wind(c:Grid,w:List<f64>)->Wind {
    let dirs=[[-1f64,-1f64],[0f64,-1f64],[1f64,-1f64],[-1f64,0f64],[1f64,0f64],[-1f64,1f64],[0f64,1f64],[1f64,1f64]];
    let best=foldl(dirs,[-1f64,-1f64],fn(b)=>fn(a)=>if alignment(a,w)>=alignment(b,w) {a} else {b});
    let dx=at(best,0);
    let dz=at(best,1);
    return Wind{dx:dx,dz:dz,span:m.hypot(dx,dz)*c.cell,order:g.indices(c.w*c.h).map(fn(i)=>sweep(c,i,dx,dz))};
}
fn normal(p:r.Point)->r.Point {return v.norm(p,r.point(0f64,1f64,0f64));}
fn light(c:Grid,h:List<f64>,x:u32,z:u32,sun:r.Point)->f64 {
    let x0=if x==0 {0} else {x-1};
    let x1=if x+1>=c.w {x} else {x+1};
    let z0=if z==0 {0} else {z-1};
    let z1=if z+1>=c.h {z} else {z+1};
    let sx=(at(h,z*c.w+x1)-at(h,z*c.w+x0))/(f(x1-x0)*c.cell);
    let sz=(at(h,z1*c.w+x)-at(h,z0*c.w+x))/(f(z1-z0)*c.cell);
    return m.max(0f64,r.dot(normal(r.point(-sx,1f64,-sz)),sun));
}
record Weather {precipitation:f64,vapor:f64,moisture:f64,temperature:f64,exposure:f64,waterProximity:f64,}
fn air(e:Climate,span:f64,incoming:f64,rise:f64,h:f64,light:f64,d:f64,wet:f64)->Weather {
    let proximity=m.exp(-m.max(0f64,d)/e.waterRange);
    let recharge=1f64-m.exp(-span*e.gain*proximity);
    let available=incoming+(1f64-incoming)*recharge;
    let loss=1f64-m.exp(-span*(e.rain+e.uplift*m.max(0f64,rise/span)));
    let rain=available*loss;
    let vapor=available-rain;
    let moisture=unit(rain*1.4f64+vapor*0.28f64+proximity*0.42f64+wet*0.22f64);
    return Weather{precipitation:rain,vapor:vapor,moisture:moisture,temperature:e.temperature-h*e.lapse+light*e.insolation,exposure:light,waterProximity:proximity};
}
pub fn habitat(c:Grid,e:Climate,w:Wind,h:List<f64>,wet:List<f64>,distances:List<f64>)->List<Weather> {
    let start=Weather{precipitation:0f64,vapor:e.humidity,moisture:0f64,temperature:0f64,exposure:0f64,waterProximity:0f64};
    let sun=normal(e.sun);
    var out:Buffer<Weather>=buffer_fill(c.w*c.h,start);
    for k in g.indices(length(w.order)) {
        let i=w.order.at_or(k,0);
        let x=col(c,i);
        let z=row(c,i);
        let prior=address(c,f(x)-w.dx,f(z)-w.dz);
        let incoming=out.at_or(prior,start).vapor;
        let rise=at(h,i)-h.at_or(prior,at(h,i));
        out=out.set(i,air(e,w.span,incoming,rise,at(h,i),light(c,h,x,z,sun),at(distances,k),at(wet,i)));
    }
    return out.freeze();
}
