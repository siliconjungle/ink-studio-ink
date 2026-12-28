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

// p39-noise-fields.js. Keep validation outside the lattice loops. The
// typed period list distinguishes an unwrapped axis from a zero period.
record Field {dimension:u32,table:Lattice,periods:List<f64>,}
fn validSeed(dimension:u32,seed:f64)->Bool {
    return dimension>=2 && dimension<=4 && is_finite(seed) && seed==floor(seed) && g.abs(seed)<=4294967295f64;
}
pub fn simplexField(dimension:u32,seed:f64)->Result<Field,String> {
    if !validSeed(dimension,seed) {return Err("Noise needs two to four dimensions and a 32-bit seed");}
    return Ok(Field{dimension:dimension,table:lattice(word(seed),dimension),periods:[]});
}
fn validPeriod(p:f64)->Bool {return is_finite(p) && floor(p)==p && p>=1f64 && p<=1000000000f64;}
// KIT.procedural.fields.periodic
pub fn periodicField(dimension:u32,seed:f64,periods:List<Option<f64>>)->Result<Field,String> {
    let f=simplexField(dimension,seed)?;
    var valid:Bool=length(periods)==dimension;
    for p in periods {if !p.fold(fn(x)=>validPeriod(x),fn(unit)=>true) {valid=false;}}
    if !valid {return Err("Periodic lattice needs positive integer periods or null per axis");}
    return Ok(Field{..f,periods:periods.map(fn(p)=>p.fold(fn(x)=>x,fn(unit)=>0f64))});
}
pub fn sample(field:Field,p:List<f64>)->Result<Sample,String> {
    var valid:Bool=length(p)==field.dimension;
    for x in p {if !is_finite(x) || g.abs(x)>1000000000000f64 {valid=false;}}
    if !valid {return Err("Noise needs finite coordinates matching its dimension");}
    if length(field.periods)==0 {return Ok(simplex(field.table,p));}
    return Ok(periodic(field.table,p,field.periods));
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

// Scalar, allocation-free 2D value path for a prepared lattice. The
// generic simplex() above additionally returns the complete derivative.
// Keep the same signed integer hash and break equal fractions on x.
// src/kit/p39-noise-fields.js
pub fn plane_salt(seed:u32)->u32 {return finish(mix(mix(seed,2),1387033273));}
fn plane_dot(i:u32,x:f64,y:f64)->f64 {
    let axis=i&3;
    let unit=0.7071067811865475244f64;
    let a=if axis==0 {x} else {if axis==1 {(x+y)*unit} else {if axis==2 {y} else {(y-x)*unit}}};
    return if (i&4)==0 {a} else {-a};
}
fn plane_corner(salt:u32,i:f64,j:f64,x:f64,y:f64)->f64 {
    let e=0.5f64-x*x-y*y;
    if e<=0f64 {return 0f64;}
    let bits=finish(mix(mix(salt,word(i)),word(j)));
    return e*e*e*e*plane_dot(bits,x,y);
}
// KIT.procedural.fields.simplex
pub fn plane_value(salt:u32,x:f64,y:f64)->f64 {
    let skew=(x+y)*0.3660254037844386f64;
    let i=floor(x+skew);
    let j=floor(y+skew);
    let u=0.21132486540518708f64;
    let x0=x-i+(i+j)*u;
    let y0=y-j+(i+j)*u;
    let a=if x0>=y0 {1f64} else {0f64};
    let b=1f64-a;
    let p=plane_corner(salt,i,j,x0,y0);
    let q=plane_corner(salt,i+a,j+b,x0-a+u,y0-b+u);
    let t=plane_corner(salt,i+1f64,j+1f64,x0-1f64+2f64*u,y0-1f64+2f64*u);
    return 88f64*(p+q+t);
}

// Use the CPU lattice salt directly in a shader. The same eight unit
// directions need no permutation texture or per-evaluation trig.
graphics {
    fn planeMix(seed:u32,n:u32)->u32 {
        let h=(seed^n)*2654435761u;
        return h^(h>>16u);
    }
    fn planeCorner(salt:u32,cell:Vec2<f32>,r0:Vec2<f32>)->f32 {
        let h=planeMix(planeMix(salt,u32(i32(cell.x))),u32(i32(cell.y)));
        let a=(h^(h>>16u))*2146121005u;
        let b=(a^(a>>15u))*2221713035u;
        let id=b^(b>>16u);
        let across=(id&2u)!=0u;
        let cardinal=select(r0.x,r0.y,across);
        let diagonal=(select(r0.x,-r0.x,across)+r0.y)*0.7071067811865475;
        let value=select(cardinal,diagonal,(id&1u)!=0u);
        let e=max(0.0,0.5-dot(r0,r0));
        return e*e*e*e*select(value,-value,(id&4u)!=0u);
    }
    fn planeValue(salt:u32,p:Vec2<f32>)->f32 {
        let cell=floor(p+Vec2<f32>((p.x+p.y)*0.3660254037844386));
        let u=0.21132486540518708;
        let first=p-cell+Vec2<f32>((cell.x+cell.y)*u);
        let step=select(Vec2<f32>(0.0,1.0),Vec2<f32>(1.0,0.0),first.x>=first.y);
        let a=planeCorner(salt,cell,first);
        let b=planeCorner(salt,cell+step,first-step+Vec2<f32>(u));
        let c=planeCorner(salt,cell+Vec2<f32>(1.0),first-Vec2<f32>(1.0-2.0*u));
        return 88.0*(a+b+c);
    }
}
