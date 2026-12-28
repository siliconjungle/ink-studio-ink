module StudioGeometryMath;

import "rig.ink" as r;
import "js_number.ink" as number;

// The script API stores three-dimensional vectors and row-major matrices in
// arrays. Keep the same binary64 values in the rig's native point types.
pub fn add(a:r.Point,b:r.Point)->r.Point { return r.add(a,b); }
pub fn sub(a:r.Point,b:r.Point)->r.Point { return r.sub(a,b); }
pub fn mul(a:r.Point,s:f64)->r.Point { return r.scale(a,s); }
pub fn dot(a:r.Point,b:r.Point)->f64 { return r.dot(a,b); }
pub fn cross(a:r.Point,b:r.Point)->r.Point { return r.cross(a,b); }
fn abs(x:f64)->f64 { return number.absolute(x); }
fn unsigned(x:f64)->u32 { return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0); }
fn divide(p:r.Point,k:f64)->r.Point { return r.point(p.x/k,p.y/k,p.z/k); }
fn largest(a:r.Point)->f64 { return r.max(abs(a.x),r.max(abs(a.y),abs(a.z))); }
pub fn len(a:r.Point)->f64 {
    // Math.hypot gives infinity precedence over NaN, even when a
    // component came from subtracting two finite positions in dist.
    let x=abs(a.x);
    let y=abs(a.y);
    let z=abs(a.z);
    if !is_finite(x)||!is_finite(y)||!is_finite(z) {
        let inf=f64_from_bits(9218868437227405312);
        if x==inf||y==inf||z==inf { return inf; }
        return f64_from_bits(9221120237041090560);
    }
    let h=r.max(x,r.max(y,z));
    if h==0f64 { return 0f64; }
    let b=divide(a,h);
    let u=b.x*b.x;
    let v=b.y*b.y;
    let sum=u+v;
    return h*sqrt(sum+(b.z*b.z-((sum-u)-v)));
}
pub fn norm(a:r.Point,f:r.Point)->r.Point {
    let s=len(a);
    if !(s>1e-9f64) { return f; }
    return divide(a,s);
}
fn unit(a:r.Point)->r.Point { return norm(a,r.point(0f64,1f64,0f64)); }
pub fn lerp(a:r.Point,b:r.Point,t:f64)->r.Point { return r.add(a,r.scale(r.sub(b,a),t)); }
pub fn mad(a:r.Point,b:r.Point,s:f64)->r.Point { return r.add(a,r.scale(b,s)); }
pub fn dist(a:r.Point,b:r.Point)->f64 { return len(r.sub(a,b)); }
pub fn perp(a:r.Point)->r.Point {
    let axis=if abs(a.y)<0.9f64 { r.point(0f64,1f64,0f64) } else { r.point(1f64,0f64,0f64) };
    return unit(r.cross(axis,a));
}

pub fn clamp(x:f64,a:f64,b:f64)->f64 {
    if x<a { return a; }
    if x>b { return b; }
    return x;
}
pub fn frac(x:f64)->f64 { return x-floor(x); }
pub fn mix(a:f64,b:f64,t:f64)->f64 { return r.mix(a,b,t); }
pub fn tau()->f64 { return r.tau(); }
fn mod(x:f64,period:f64)->f64 { return x-period*floor(x/period); }

// Binary64 sine, cosine and medium argument reduction adapted from
// libm 0.2.16, k_sin.rs, k_cos.rs and rem_pio2.rs. The 2/pi constants
// below are from rem_pio2_large.rs.
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
// Developed at SunSoft and SunPro, Sun Microsystems, Inc. businesses.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
fn sinKernel(x:f64,y:f64,direct:Bool)->f64 {
    let z=x*x;
    let s= -1.66666666666666324348e-01f64;
    let a=8.33333333332248946124e-03f64+z*(-1.98412698298579493134e-04f64+z*2.75573137070700676789e-06f64);
    let b= -2.50507602534068634195e-08f64+z*1.58969099521155010221e-10f64;
    let coeff=a+z*(z*z)*b;
    let v=z*x;
    if direct { return x+v*(s+z*coeff); }
    return x-((z*(0.5f64*y-v*coeff)-y)-v*s);
}
fn cosKernel(x:f64,y:f64)->f64 {
    let z=x*x;
    let w=z*z;
    let a=4.16666666666666019037e-02f64+z*(-1.38888888888741095749e-03f64+z*2.48015872894767294178e-05f64);
    let b= -2.75573143513906633035e-07f64+z*(2.08757232129817482790e-09f64-z*1.13596475577881948265e-11f64);
    let coeff=z*a+w*w*b;
    let leading=1f64-0.5f64*z;
    return leading+((1f64-leading-0.5f64*z)+(z*coeff-x*y));
}
// A seed or a scaled world coordinate may span the entire binary64
// exponent range. Multiply the three significand limbs by only the window
// of 2/pi that can reach the quadrant and the first nine fractional limbs.
fn twoOverPi()->List<u32> {
    return [
        0,0,0,10680707,7228996,1387004,2578385,16069853,
        12639074,9804092,4427841,16666979,11263675,12935607,2387514,4345298,
        14681673,3074569,13734428,16653803,1880361,10960616,8533493,3062596,
        8710556,7349940,6258241,3772886,3769171,3798172,8675211,12450088,
        3874808,9961438,366607,15675153,9132554,7151469,3571407,2607881,
        12013382,4155038,6285869,7677882,13102053,15825725,473591,9065106,
        15363067,6271263,9264392,5636912,4652155,7056368,13614112];
}
record Limbs { carry:f64,shift:f64,integer:f64,head:f64,tail:f64, }
fn limb(words:List<u32>,input:r.Point,start:u32,scale:f64,index:u32,state:Limbs)->Limbs {
    let radix=16777216f64;
    let slot=start+index;
    let sum=state.carry+input.x*f64_from_u32(words.at_or(slot,0))+input.y*f64_from_u32(words.at_or(slot+1,0))
        +input.z*f64_from_u32(words.at_or(slot+2,0));
    let carry=floor(sum/radix);
    let wide=(sum-carry*radix)*scale+state.shift;
    let shifted=floor(wide/radix);
    let digit=wide-shifted*radix;
    return Limbs{carry:carry,shift:shifted,integer:digit,
        head:if index==1 { digit } else { state.head },tail:if index>1 { (digit+state.tail)/radix } else { state.tail }};
}
fn wideTrig(angle:f64,offset:f64)->f64 {
    let words=twoOverPi();
    let bits=f64_bits(abs(angle));
    let exponent=f64_from_u64(wrapping_shr(bits,52))-1075f64;
    let base=floor(exponent/24f64);
    let start=unsigned(base+2f64);
    let scale=f64_from_u32(wrapping_shl(1,unsigned(exponent-base*24f64)));
    let a=f64_from_u64(bits & 16777215);
    let b=f64_from_u64(wrapping_shr(bits,24) & 16777215);
    let c=16f64+f64_from_u64(wrapping_shr(bits,48) & 15);
    let radix=16777216f64;
    let startValue=Limbs{carry:0f64,shift:0f64,integer:0f64,head:0f64,tail:0f64};
    let steps:List<u32>=[9,8,7,6,5,4,3,2,1,0];
    let reduced=foldl(steps,startValue,
        fn(i)=>fn(state)=>limb(words,r.point(a,b,c),start,scale,i,state));
    let head=reduced.head;
    let tail=reduced.tail;
    let integer=reduced.integer;
    let k=if head>=8388608f64 { 1f64 } else { 0f64 };
    let sign=if angle<0f64 { -1f64 } else { 1f64 };
    let quadrant=mod((integer+k)*sign+offset,4f64);
    let hi=(head/radix-k)*sign;
    let lo=tail/radix*sign;
    let first=hi*1.5707962512969970703125f64;
    let rest=hi*7.549789954891882e-8f64+lo*1.5707963267948966f64;
    let x=first+rest;
    let y=(first-x)+rest;
    let value=if quadrant==1f64 || quadrant==3f64 { cosKernel(x,y) } else { sinKernel(x,y,false) };
    return if quadrant>=2f64 { -value } else { value };
}
fn trig(angle:f64,offset:f64)->f64 {
    // The wide reducer assumes a finite significand. An infinity has the
    // same fraction bits as a power of two and must not enter that path.
    if !is_finite(angle) {return angle-angle;}
    if angle==0f64&&offset==0f64 {return angle;}
    if abs(angle)>1000000f64 { return wideTrig(angle,offset); }
    let k=floor(angle*0.6366197723675814f64+0.5f64);
    let head=angle-k*1.5707963267341256f64;
    let tail=k*6.077100506303966e-11f64;
    let base=head-tail;
    let small=k*2.0222662487959506e-21f64-((head-base)-tail);
    let x=base-small;
    let y=(base-x)-small;
    let quadrant=mod(k+offset,4f64);
    let cosine=quadrant==1f64 || quadrant==3f64;
    let value=if cosine { cosKernel(x,y) } else { sinKernel(x,y,k==0f64) };
    return if quadrant>=2f64 { -value } else { value };
}
pub fn sin(x:f64)->f64 { return trig(x,0f64); }
pub fn cos(x:f64)->f64 { return trig(x,1f64); }
fn halfTan(x:f64)->f64 { return x/(1f64+sqrt(1f64+x*x)); }
pub fn atan2(y:f64,x:f64)->f64 {
    let a=abs(x);
    let b=abs(y);
    if a==0f64 && b==0f64 { return 0f64; }
    let t=halfTan(halfTan(halfTan(r.min(a,b)/r.max(a,b))));
    var v:f64=0f64;
    for i in 0..10 { v=1f64/f64_from_u32(19-i*2)-v*t*t; }
    let angle=8f64*t*v;
    let acute=if a>=b { angle } else { r.pi()*0.5f64-angle };
    let rad=if x<0f64 { r.pi()-acute } else { acute };
    return if y<0f64 { -rad } else { rad };
}
pub fn acos(value:f64)->f64 {
    let x=clamp(value,-1f64,1f64);
    return atan2(sqrt((1f64-x)*(1f64+x)),x);
}

pub fn id()->r.Matrix { return r.identity(); }
pub fn rot(axis:r.Point,angle:f64)->r.Matrix {
    let c=cos(angle);
    let s=sin(angle);
    let t=1f64-c;
    let x=axis.x;
    let y=axis.y;
    let z=axis.z;
    return r.axes(
        r.point(t*x*x+c,t*x*y-s*z,t*x*z+s*y),
        r.point(t*x*y+s*z,t*y*y+c,t*y*z-s*x),
        r.point(t*x*z-s*y,t*y*z+s*x,t*z*z+c));
}
pub fn multiply(a:r.Matrix,b:r.Matrix)->r.Matrix { return r.multiply(a,b); }
pub fn app(m:r.Matrix,v:r.Point)->r.Point { return r.apply(m,v); }
pub fn tr(m:r.Matrix)->r.Matrix { return r.transpose(m); }
pub fn cols(a:r.Point,b:r.Point,c:r.Point)->r.Matrix { return tr(r.axes(a,b,c)); }
pub fn det(m:r.Matrix)->f64 { return r.dot(m.x,r.cross(m.y,m.z)); }
pub fn inv(m:r.Matrix)->r.Matrix {
    let d=det(m);
    let divisor=if d==0f64 { 1e-12f64 } else { d };
    return cols(divide(r.cross(m.y,m.z),divisor),divide(r.cross(m.z,m.x),divisor),divide(r.cross(m.x,m.y),divisor));
}
fn f32Point(p:r.Point)->r.Point {
    return r.point(f64_from_f32(f32_from_f64(p.x)),f64_from_f32(f32_from_f64(p.y)),f64_from_f32(f32_from_f64(p.z)));
}
fn polarStorage(m:r.Matrix,single:Bool)->r.Matrix {
    return if single { r.axes(f32Point(m.x),f32Point(m.y),f32Point(m.z)) } else { m };
}
fn polarSteps(m:r.Matrix,single:Bool)->r.Matrix {
    // A.slice() keeps the input array's element type, including before the first inverse.
    var a:r.Matrix=polarStorage(m,single);
    for i in 0..6 {
        let t=tr(inv(a));
        let next=r.axes(mul(add(a.x,t.x),0.5f64),mul(add(a.y,t.y),0.5f64),mul(add(a.z,t.z),0.5f64));
        a=polarStorage(next,single);
    }
    return a;
}
pub fn polar(m:r.Matrix)->r.Matrix { return polarSteps(m,false); }
pub fn polar32(m:r.Matrix)->r.Matrix { return polarSteps(m,true); }
record Turn { matrix:r.Matrix,done:Bool, }
fn refine(a:r.Matrix,step:Turn)->Turn {
    if step.done { return step; }
    let t=tr(step.matrix);
    let denom=abs(dot(t.x,a.x)+dot(t.y,a.y)+dot(t.z,a.z))+1e-9f64;
    let w=divide(add(add(cross(t.x,a.x),cross(t.y,a.y)),cross(t.z,a.z)),denom);
    let size=len(w);
    if size<1e-9f64 { return Turn{matrix:step.matrix,done:true}; }
    return Turn{matrix:multiply(rot(mul(w,1f64/size),size),step.matrix),done:false};
}
pub fn turnOf(m:r.Matrix,guess:r.Matrix,iterations:u32)->r.Matrix {
    let a=tr(m);
    let start=Turn{matrix:guess,done:false};
    let count=if iterations==0 { 8 } else { iterations };
    return repeat_until(count,start,fn(step)=>step.done,fn(i)=>fn(step)=>refine(a,step)).matrix;
}
fn skew(m:r.Matrix)->r.Point { return r.point(m.z.y-m.y.z,m.x.z-m.z.x,m.y.x-m.x.y); }
fn trace(m:r.Matrix)->f64 { return m.x.x+m.y.y+m.z.z; }
fn dominant(m:r.Matrix)->u32 {
    if m.x.x>=m.y.y && m.x.x>=m.z.z { return 0; }
    return if m.y.y>=m.z.z { 1 } else { 2 };
}
record Rotation { axis:r.Point,angle:f64, }
pub fn axisAngle(m:r.Matrix)->Rotation {
    let c=clamp((trace(m)-1f64)*0.5f64,-1f64,1f64);
    let angle=acos(c);
    if angle<1e-7f64 { return Rotation{axis:r.point(1f64,0f64,0f64),angle:0f64}; }
    let v=skew(m);
    if c> -0.9999f64 { return Rotation{axis:unit(v),angle:angle}; }
    let i=dominant(m);
    let axis=if i==0 { add(m.x,tr(m).x) } else { if i==1 { add(m.y,tr(m).y) } else { add(m.z,tr(m).z) } };
    let diagonal=if i==0 { r.point(c,0f64,0f64) } else { if i==1 { r.point(0f64,c,0f64) } else { r.point(0f64,0f64,c) } };
    let direction=mad(axis,diagonal,-2f64);
    return Rotation{axis:unit(if dot(direction,v)<0f64 { mul(direction,-1f64) } else { direction }),angle:angle};
}
pub fn aim(u:r.Point,v:r.Point)->r.Matrix {
    let w=cross(u,v);
    let k=1f64/(1f64+r.max(-0.98f64,dot(u,v)));
    let x=w.x;
    let y=w.y;
    let z=w.z;
    return r.axes(
        r.point(1f64-k*(y*y+z*z),-z+k*x*y,y+k*x*z),
        r.point(z+k*x*y,1f64-k*(x*x+z*z),-x+k*y*z),
        r.point(-y+k*x*z,x+k*y*z,1f64-k*(x*x+y*y)));
}
pub fn stretch(d:r.Point,s:f64,keep:Bool)->r.Matrix {
    let q=if keep { 1f64/sqrt(r.max(0.05f64,s)) } else { 1f64 };
    let k=s-q;
    return r.axes(mad(r.point(q,0f64,0f64),d,k*d.x),
        mad(r.point(0f64,q,0f64),d,k*d.y),mad(r.point(0f64,0f64,q),d,k*d.z));
}

// The state is explicit so separate stages never consume one another's draws.
record Draw { state:u32,value:f64, }
pub fn seed(value:u32)->u32 { return if value==0 { 2654435769 } else { value }; }
pub fn rnd(value:u32)->Draw {
    let a=value^wrapping_shl(value,13);
    let b=a^wrapping_shr(a,17);
    let c=b^wrapping_shl(b,5);
    return Draw{state:c,value:f64_from_u32(c)/4294967296f64};
}
fn defaultCoordinate(x:f64)->f64 {return if is_nan(x)||x==0f64 {0f64} else {x};}
pub fn hash(a:f64,b:f64,c:f64)->f64 {
    let phase=a*127.1f64+defaultCoordinate(b)*311.7f64+defaultCoordinate(c)*74.7f64;
    return frac(sin(phase)*43758.5453f64);
}
fn cube(x:f64)->f64 { return x*x*x; }
fn bounce(x:f64)->f64 {
    let k=7.5625f64;
    let d=2.75f64;
    if x<1f64/d { return k*x*x; }
    if x<2f64/d { let a=x-1.5f64/d; return k*a*a+0.75f64; }
    if x<2.5f64/d { let a=x-2.25f64/d; return k*a*a+0.9375f64; }
    let a=x-2.625f64/d;
    return k*a*a+0.984375f64;
}
pub fn ease(kind:String,value:f64)->f64 {
    let x=r.sat(value);
    if kind=="linear" { return x; }
    if kind=="in" { return x*x; }
    if kind=="out" { return 1f64-(1f64-x)*(1f64-x); }
    if kind=="in3" { return cube(x); }
    if kind=="out3" { return 1f64-cube(1f64-x); }
    if kind=="inout3" { return if x<0.5f64 { 4f64*x*x*x } else { 1f64-cube(2f64-2f64*x)*0.5f64 }; }
    if kind=="back" {
        let s=x-1f64;
        return 1f64+2.70158f64*cube(s)+1.70158f64*s*s;
    }
    if kind=="elastic" {
        if x==0f64 || x==1f64 { return x; }
        return 1f64+r.exp_negative(-6.931471805599453f64*x)*sin((x*10f64-0.75f64)*(r.tau()/3f64));
    }
    if kind=="bounce" { return bounce(x); }
    if kind=="step" { return if x<1f64 { 0f64 } else { 1f64 }; }
    return r.smooth(x);
}
pub fn wobble(t:f64,cycles:f64)->f64 {
    if !(t>0f64&&t<1f64) { return 0f64; }
    let decay=1f64-t;
    return sin(r.tau()*cycles*t)*(decay*decay);
}
record Key { time:f64,value:f64,curve:String, }
pub fn kf(p:f64,first:Key,keys:List<Key>)->f64 {
    var previous:Key=first;
    var value:f64=first.value;
    var found:Bool=false;
    for key in keys {
        if !found {
            if p<=key.time {
                let width=key.time-previous.time;
                let progress=(p-previous.time)/(if width==0f64 { 1f64 } else { width });
                value=mix(previous.value,key.value,ease(key.curve,progress));
                found=true;
            } else {
                previous=key;
                value=key.value;
            }
        }
    }
    return value;
}
record Spring { x:f64,v:f64, }
fn integrate(s:Spring,target:f64,k:f64,friction:f64,dt:f64)->Spring {
    let v=s.v+(k*(target-s.x)-friction*s.v)*dt;
    return Spring{x:s.x+v*dt,v:v};
}
// KIT.spring for a scalar with an optional kick immediately before step.
// Keep the common frame-sized update free of temporary vector allocations.
pub fn spring_scalar(start:Spring,kick:f64,target:f64,stiff:f64,damp:f64,dt:f64)->Spring {
    let k=if stiff==0f64 {60f64} else {stiff};
    let n=r.max(1f64,-floor(-dt/0.008f64));
    let h=dt/n;
    let friction=2f64*damp*sqrt(k);
    var state:Spring=Spring{x:start.x,v:start.v+kick};
    let count=unsigned(n);
    if count>1024 {
        let steps=buffer_fill(count,0).freeze();
        return foldl(steps,state,fn(j)=>fn(s)=>integrate(s,target,k,friction,h));
    }
    var i:u32=0;
    while i<count limit 1024 {
        state=integrate(state,target,k,friction,h);
        i=i+1;
    }
    return state;
}
// Scalar and vector initialization use the same falsy stiffness default.
// A supplied damping of zero is intentional (undamped).
record VectorSpring {x:List<f64>,v:List<f64>,stiff:f64,damp:f64,}
pub fn vector_spring(x:List<f64>,stiff:f64,damp:Option<f64>)->VectorSpring {
    return VectorSpring{x:x,v:x.map(fn(a)=>0f64),stiff:choose(stiff==0f64,60f64,stiff),
        damp:damp.fold(fn(d)=>d,fn(unit)=>0.5f64)};
}
pub fn spring(x:List<f64>,v:List<f64>,goal:List<f64>,stiff:f64,damp:f64,dt:f64)->List<Spring> {
    return x.map_indexed(fn(i)=>fn(at)=>spring_scalar(Spring{x:at,v:v.at_or(i,0f64)},0f64,
        goal.at_or(i,0f64),stiff,damp,dt));
}
pub fn vector_step(s:VectorSpring,goal:List<f64>,dt:f64)->VectorSpring {
    let axes=spring(s.x,s.v,goal,s.stiff,s.damp,dt);
    return VectorSpring{..s,x:axes.map(fn(q)=>q.x),v:axes.map(fn(q)=>q.v)};
}
pub fn vector_kick(s:VectorSpring,dv:List<f64>)->VectorSpring {
    return VectorSpring{..s,v:kick(s.v,dv)};
}
pub fn kick(v:List<f64>,dv:List<f64>)->List<f64> {
    return v.map_indexed(fn(i)=>fn(value)=>value+dv.at_or(i,0f64));
}
pub fn settle(age:f64,duration:f64,speed:f64,damping:f64)->f64 {
    let u=age/duration;
    if age<0f64 || u>=1f64 { return 0f64; }
    return cos(age*speed*r.tau())*r.exp_negative(-u*damping)*(1f64-u);
}
