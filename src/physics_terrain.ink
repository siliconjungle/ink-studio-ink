module StudioPhysicsTerrain;

import "rig.ink" as r;
import "geometry_math.ink" as g;

record Lattice { salt:u32, gradients:List<List<f64>>, }
record Sample { value:f64, gradient:List<f64>, }
fn indices(n:u32)->List<u32> { return buffer_fill(n,0).freeze().map_indexed(fn(i)=>fn(v)=>i); }
fn at(values:List<f64>,i:u32)->f64 { return values.at_or(i,0f64); }
fn zeros(n:u32)->List<f64> { return buffer_fill(n,0f64).freeze(); }
fn total(v:List<f64>)->f64 { return foldl(v,0f64,fn(x)=>fn(t)=>t+x); }
fn word(x:f64)->u32 { return g.unsigned(g.mod(x,4294967296f64)); }
fn mix(seed:u32,n:u32)->u32 {
    let h=(seed^n)*2654435761;
    return h^wrapping_shr(h,16);
}
fn finish(seed:u32)->u32 {
    let a=(seed^wrapping_shr(seed,16))*2146121005;
    let b=(a^wrapping_shr(a,15))*2221713035;
    return b^wrapping_shr(b,16);
}
fn sign(index:u32,axis:u32,skip:u32,len:f64)->f64 {
    if axis==skip {return 0f64;}
    let bit=if axis>skip {axis-1} else {axis};
    return if (wrapping_shr(index,bit)&1)==1 {1f64/len} else {-1f64/len};
}
fn direction(index:u32,n:u32)->List<f64> {
    if n==2 {
        let angle=f64_from_u32(index)*r.tau()/8f64;
        return [g.cos(angle),g.sin(angle)];
    }
    let skip=wrapping_shr(index,n-1);
    let size=sqrt(f64_from_u32(n-1));
    return indices(n).map(fn(i)=>sign(index,i,skip,size));
}
pub fn lattice(seed:u32,n:u32)->Lattice {
    let count=if n==2 {8} else {wrapping_shl(n,n-1)};
    let salt=finish(mix(mix(seed,n),1387033273));
    return Lattice{salt:salt,gradients:indices(count).map(fn(i)=>direction(i,n))};
}
fn gradient(table:Lattice,coordinates:List<f64>)->List<f64> {
    let h=finish(foldl(coordinates,table.salt,fn(x)=>fn(s)=>mix(s,word(x))));
    let i=g.unsigned(g.mod(f64_from_u32(h),f64_from_u32(length(table.gradients))));
    return table.gradients.at_or(i,[]);
}
fn rank(first:List<f64>,axis:u32)->u32 {
    let v=at(first,axis);
    return foldl(indices(length(first)),0,fn(i)=>fn(n)=>
        if at(first,i)>v || (at(first,i)==v && i<axis) {n+1} else {n});
}
fn corner_step(rank:u32,k:u32)->f64 {return if rank<k {1f64} else {0f64};}
fn simplex_corner(old:Sample,k:u32,table:Lattice,unskew:f64,cell:List<f64>,first:List<f64>,ranks:List<u32>)->Sample {
    let corner=ranks.map(fn(i)=>corner_step(i,k));
    let relative=first.map_indexed(fn(i)=>fn(x)=>x-at(corner,i)+f64_from_u32(k)*unskew);
    let e=foldl(relative,0.5f64,fn(x)=>fn(t)=>t-x*x);
    if e<=0f64 {return old;}
    let grad=gradient(table,cell.map_indexed(fn(i)=>fn(x)=>x+at(corner,i)));
    let dot=total(grad.map_indexed(fn(i)=>fn(x)=>x*at(relative,i)));
    let e3=e*e*e;
    let e4=e3*e;
    let dv=old.gradient.map_indexed(fn(i)=>fn(v)=>v+(e4*at(grad,i)-8f64*e3*dot*at(relative,i)));
    return Sample{value:old.value+e4*dot,gradient:dv};
}
pub fn simplex(table:Lattice,p:List<f64>)->Sample {
    let n=length(p);
    let d=f64_from_u32(n);
    let root=sqrt(d+1f64);
    let unskew=(1f64-1f64/root)/d;
    let offset=total(p)*((root-1f64)/d);
    let cell=p.map(fn(x)=>floor(x+offset));
    let shift=total(cell)*unskew;
    let first=p.map_indexed(fn(i)=>fn(x)=>x-at(cell,i)+shift);
    let ranks=indices(n).map(fn(i)=>rank(first,i));
    let seed=Sample{value:0f64,gradient:zeros(n)};
    let sample=foldl(indices(n+1),seed,fn(k)=>fn(old)=>simplex_corner(old,k,table,unskew,cell,first,ranks));
    let amplitude=if n==2 {88f64} else {if n==3 {111f64} else {126f64}};
    return Sample{value:sample.value*amplitude,gradient:sample.gradient.map(fn(x)=>x*amplitude)};
}

fn repeat_axis(x:f64,period:f64)->f64 { return if period>0f64 {g.mod(x,period)} else {x}; }
fn fade(t:f64)->f64 {return t*t*t*(t*(6f64*t-15f64)+10f64);}
fn slope(t:f64)->f64 {return 30f64*t*t*((t-1f64)*(t-1f64));}
fn on(k:u32,axis:u32)->Bool {return (wrapping_shr(k,axis)&1)==1;}
fn weight_change(i:u32,k:u32,axes:List<u32>,blend:List<f64>,s:List<f64>)->f64 {
    let start=if on(k,i) {at(s,i)} else {-at(s,i)};
    return foldl(axes,start,fn(j)=>fn(x)=>if i==j {x} else {x*at(blend,j)});
}
record Periodic {cell:List<f64>,relative:List<f64>,periods:List<f64>,fade:List<f64>,slope:List<f64>,}
fn periodic_corner(old:Sample,k:u32,table:Lattice,q:Periodic)->Sample {
    let axes=indices(length(q.cell));
    let side=axes.map(fn(i)=>f64_from_u32(wrapping_shr(k,i)&1));
    let point=q.cell.map_indexed(fn(i)=>fn(x)=>repeat_axis(x+at(side,i),at(q.periods,i)));
    let grad=gradient(table,point);
    let blend=q.fade.map_indexed(fn(i)=>fn(f)=>if on(k,i) {f} else {1f64-f});
    let dot=total(grad.map_indexed(fn(i)=>fn(component)=>component*(at(q.relative,i)-at(side,i))));
    let w=foldl(blend,1f64,fn(x)=>fn(t)=>x*t);
    let dv=old.gradient.map_indexed(fn(i)=>fn(v)=>v+(at(grad,i)*w+dot*weight_change(i,k,axes,blend,q.slope)));
    return Sample{value:old.value+dot*w,gradient:dv};
}
pub fn periodic(table:Lattice,p:List<f64>,periods:List<f64>)->Sample {
    let n=length(p);
    let relative=p.map(fn(x)=>x-floor(x));
    let q=Periodic{cell:p.map(fn(x)=>floor(x)),relative:relative,periods:periods,
        fade:relative.map(fn(x)=>fade(x)),slope:relative.map(fn(x)=>slope(x))};
    let seed=Sample{value:0f64,gradient:zeros(n)};
    return foldl(indices(wrapping_shl(1,n)),seed,fn(k)=>fn(old)=>periodic_corner(old,k,table,q));
}

record Basin { height:f64,raw:f64,distance:f64,wet:Bool,affected:Bool, }
pub fn basin(h:f64,d:f64,level:f64,shore:f64,depth:f64)->Basin {
    let height=h-r.smooth(-d/shore)*r.max(0f64,h-level+depth);
    return Basin{height:height,raw:h,distance:d,wet:d<0f64 && height<level-0.000001f64,affected:height<h-0.00000001f64};
}
record Weights {weights:List<f64>,remainder:f64,}
pub fn biomes(values:List<f64>,fallback:u32)->Weights {
    let sum=total(values);
    let vacancy=r.max(0f64,1f64-sum);
    let multiplier=r.max(1f64,sum);
    let mixed=values.map_indexed(fn(i)=>fn(x)=>(if i==fallback {x+vacancy} else {x})/multiplier);
    return Weights{weights:mixed,remainder:if fallback>=length(values) {vacancy} else {0f64}};
}
