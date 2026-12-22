module Studio.JsMath;

import "js_number.ink" as number;
import "js_trig.ink" as trig;

pub fn abs(x:f64)->f64 {return f64_from_bits(f64_bits(x) & 9223372036854775807);}
fn nan()->f64 { return f64_from_bits(9221120237041090560); }
fn infinity()->f64 { return f64_from_bits(9218868437227405312); }
fn negative(x:f64)->Bool { return f64_bits(x)>=9223372036854775808; }
pub fn min(a:f64,b:f64)->f64 {
    if is_nan(a)||is_nan(b) { return nan(); }
    return if a<b || (a==b && negative(a)) {a} else {b};
}
pub fn max(a:f64,b:f64)->f64 {
    if is_nan(a)||is_nan(b) { return nan(); }
    return if a>b || (a==b && !negative(a)) {a} else {b};
}
pub fn sign(x:f64)->f64 {
    if is_nan(x)||x==0f64 {return x;}
    return if x<0f64 {-1f64} else {1f64};
}
pub fn hypot(x:f64,y:f64)->f64 {
    if abs(x)==infinity()||abs(y)==infinity() {return infinity();}
    let a=max(abs(x),abs(y));
    if a==0f64 {return 0f64;}
    let b=min(abs(x),abs(y))/a;
    return a*sqrt(1f64+b*b);
}
pub fn sin(x:f64)->f64 {return trig.sin(x);}
pub fn cos(x:f64)->f64 {return trig.cos(x);}
pub fn tan(x:f64)->f64 {return trig.tan(x);}
pub fn atan2(y:f64,x:f64)->f64 {return trig.atan2(y,x);}
pub fn atan(x:f64)->f64 {return trig.atan(x);}
pub fn asin(x:f64)->f64 {return trig.asin(x);}
pub fn acos(x:f64)->f64 {return trig.acos(x);}

// The reduced arguments and polynomials below use the fdlibm constants in
// V8 (nodejs/node v22.22.1, deps/v8/src/base/ieee754.cc).
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
// Developed at SunSoft, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
fn ln2_hi()->f64 {return 6.93147180369123816490e-1f64;}
fn ln2_lo()->f64 {return 1.90821492927058770002e-10f64;}
fn fused(a:f64,b:f64,c:f64)->f64 {return trig.fused(a,b,c);}
fn scale(y:f64,k:i32)->f64 {
    if k==1024 {return (y*2f64)*number.power_two(1023);}
    if k<(-1021) {return (y*number.power_two(k+1000))*number.power_two(-1000);}
    return y*number.power_two(k);
}
record Octave {k:i32,x:f64,hi:f64,lo:f64,}
fn octave(x:f64)->Octave {
    let high=trig.high(x);
    if high<=0x3fd62e42 {return Octave{k:0,x:x,hi:x,lo:0f64};}
    let dir=sign(x);
    let n=if high<0x3ff0a2b2 {dir} else {trunc(fused(1.442695040888963387f64,x,0.5f64*dir))};
    let hi=x-n*ln2_hi();
    let lo=n*ln2_lo();
    return Octave{k:number.int32(n),x:hi-lo,hi:hi,lo:lo};
}
fn exponential(z:f64)->f64 {
    let p=fused(z,4.13813679705723846039e-8f64,-1.65339022054652515390e-6f64);
    let q=fused(z,fused(z,p,6.61375632143793436117e-5f64),-2.77777777770155933842e-3f64);
    return fused(z,q,1.66666666666666019037e-1f64);
}
pub fn exp(x:f64)->f64 {
    if is_nan(x) {return x;}
    if x>709.782712893384f64 {return infinity();}
    if x<(-745.1332191019411f64) {return 0f64;}
    if trig.high(x)<0x3e300000 {return 1f64+x;}
    if x==1f64 {return 2.718281828459045f64;}
    let a=octave(x);
    let z=a.x*a.x;
    let c=fused(-z,exponential(z),a.x);
    if a.k==0 {return 1f64-(a.x*c/(c-2f64)-a.x);}
    return scale(1f64-((a.lo-a.x*c/(2f64-c))-a.hi),a.k);
}
fn minus_one(x:f64)->f64 {
    let z=x*(0.5f64*x);
    let a=fused(z,-2.01099218183624371326e-7f64,4.00821782732936239552e-6f64);
    let b=fused(z,fused(z,a,-7.93650757867487942473e-5f64),1.58730158725481460165e-3f64);
    let p=fused(z,fused(z,b,-3.33333333333331316428e-2f64),1f64);
    let t=fused(-p,0.5f64*x,3f64);
    return z*((p-t)/fused(-x,t,6f64));
}
pub fn expm1(x:f64)->f64 {
    if is_nan(x)||trig.high(x)<0x3c900000 {return x;}
    if x>709.782712893384f64 {return infinity();}
    if x<0f64&&trig.high(x)>=0x4043687a {return -1f64;}
    let a=octave(x);
    let u=a.x;
    let q=u*(0.5f64*u);
    let err=minus_one(u);
    if a.k==0 {return u-fused(u,err,-q);}
    let residual=(a.hi-u)-a.lo;
    let e=fused(u,err-residual,-residual)-q;
    if a.k==(-1) {return 0.5f64*(u-e)-0.5f64;}
    if a.k==1 {return if u<(-0.25f64) {-2f64*(e-(u+0.5f64))} else {1f64+2f64*(u-e)};}
    if a.k<0||a.k>56 {return scale(1f64-(e-u),a.k)-1f64;}
    let tiny=number.power_two(-a.k);
    let y=if a.k<20 {(1f64-tiny)-(e-u)} else {(u-(e+tiny))+1f64};
    return scale(y,a.k);
}

// Split the significand near sqrt(2) without losing subnormal inputs.
record Normal {k:f64,m:f64,bits:u64,}
fn normal(x:f64)->Normal {
    let small=x<number.power_two(-1022);
    let a=if small {x*number.power_two(54)} else {x};
    let raw=trig.high(a);
    let exponent=f64_from_u64(wrapping_shr(raw,20))-1023f64-(if small {54f64} else {0f64});
    let m=f64_from_bits((f64_bits(a)&4503599627370495)|4607182418800017408);
    return Normal{k:exponent,m:m,bits:raw&1048575};
}
fn norm_log(x:f64)->Normal {
    let a=normal(x);
    return if a.bits>=0x6a09c {Normal{k:a.k+1f64,m:a.m*0.5f64,bits:a.bits}} else {a};
}
fn log_series(z:f64,linear:Bool)->f64 {
    let a=6.666666666666735130e-1f64;
    let b=3.999999999940941908e-1f64;
    let c=2.857142874366239149e-1f64;
    let d=2.222219843214978396e-1f64;
    let e=1.818357216161805012e-1f64;
    let f=1.531383769920937332e-1f64;
    let g=1.479819860511658591e-1f64;
    if linear {return z*fused(z,fused(z,fused(z,fused(z,fused(z,fused(z,g,f),e),d),c),b),a);}
    let w=z*z;
    let p=w*fused(w,fused(w,f,d),b);
    let q=z*fused(w,fused(w,fused(w,g,e),c),a);
    return p+q;
}
pub fn log(x:f64)->f64 {
    if x==0f64 {return -infinity();}
    if x<0f64 {return nan();}
    if !is_finite(x) {return x;}
    let n=norm_log(x);
    let f=n.m-1f64;
    let hi=n.k*ln2_hi();
    let lo=n.k*ln2_lo();
    if ((n.bits+2)&1048575)<3 {
        if f==0f64 {return hi+lo;}
        let v=f*f*fused(-0.33333333333333333f64,f,0.5f64);
        return if n.k==0f64 {f-v} else {hi-((v-lo)-f)};
    }
    let s=f/(2f64+f);
    let p=log_series(s*s,false);
    if n.bits>=0x6147a&&n.bits<=0x6b851 {
        let h=0.5f64*f*f;
        return if n.k==0f64 {f-fused(-s,h+p,h)} else {hi-((h-fused(s,h+p,lo))-f)};
    }
    return if n.k==0f64 {fused(-s,f-p,f)} else {hi-(fused(s,f-p,-lo)-f)};
}
pub fn log2(x:f64)->f64 {
    if x<=0f64||!is_finite(x) {return log(x);}
    let n=norm_log(x);
    let f=n.m-1f64;
    let h=0.5f64*f*f;
    let s=f/(2f64+f);
    let p=s*(h+log_series(s*s,false));
    let hi=trig.chop(f-h);
    let lo=(f-hi)-h+p;
    let base=1.44269504072144627571f64;
    let v=hi*base;
    let w=fused(lo+hi,1.67517131648865118353e-10f64,lo*base);
    let sum=n.k+v;
    return (w+((n.k-sum)+v))+sum;
}
pub fn log10(x:f64)->f64 {
    if x<=0f64||!is_finite(x) {return log(x);}
    let n=normal(x);
    let h=if n.k<0f64 {n.m*0.5f64} else {n.m};
    let k=if n.k<0f64 {n.k+1f64} else {n.k};
    let small=fused(k,3.69423907715893078616e-13f64,4.34294481903251816668e-1f64*log(h));
    return small+k*3.01029995663611771306e-1f64;
}
record Shift {k:f64,f:f64,correction:f64,tiny:Bool,}
fn shifted(x:f64)->Shift {
    let h=trig.high(x);
    if (x>=0f64&&h<0x3fda827a)||(x<0f64&&h<=0x3fd2bec4) {
        return Shift{k:0f64,f:x,correction:0f64,tiny:false};
    }
    let u=if x>=9007199254740992f64 {x} else {1f64+x};
    let n=normal(u);
    let c=if n.k>0f64 {1f64-(u-x)} else {x-(u-1f64)};
    let error=if x>=9007199254740992f64 {0f64} else {c/u};
    if n.bits<0x6a09e {return Shift{k:n.k,f:n.m-1f64,correction:error,tiny:n.bits==0};}
    return Shift{k:n.k+1f64,f:0.5f64*n.m-1f64,correction:error,tiny:n.bits>1048572};
}
pub fn log1p(x:f64)->f64 {
    if x==(-1f64) {return -infinity();}
    if x<(-1f64) {return nan();}
    if !is_finite(x)||trig.high(x)<0x3c900000 {return x;}
    if trig.high(x)<0x3e200000 {return x-x*x*0.5f64;}
    let n=shifted(x);
    let f=n.f;
    let h=0.5f64*f*f;
    let hi=n.k*ln2_hi();
    let lo=fused(n.k,ln2_lo(),n.correction);
    if n.tiny {
        if f==0f64 {return hi+lo;}
        let v=h*fused(-0.6666666666666666f64,f,1f64);
        return if n.k==0f64 {f-v} else {hi-((v-lo)-f)};
    }
    let s=f/(2f64+f);
    let p=log_series(s*s,true);
    return if n.k==0f64 {f-fused(-s,h+p,h)} else {hi-((h-fused(s,h+p,lo))-f)};
}
fn third(x:u64)->u64 {return u64_from_f64(floor(f64_from_u64(x)/3f64)).fold(fn(n)=>n,fn(unit)=>0);}
pub fn cbrt(x:f64)->f64 {
    if x==0f64||!is_finite(x) {return x;}
    let a=abs(x);
    let raw=trig.high(a);
    let start=if raw<0x00100000 {third(trig.high(a*number.power_two(54)))+696219795} else {third(raw)+715094163};
    let seed=f64_from_bits(wrapping_shl(start,32));
    let q=seed*seed*(seed/a);
    let p=fused(q,fused(q,1.62142972010535446614f64,-1.88497979543377169875f64),1.87595182427177009643f64);
    let t=seed*fused(q*q*q,fused(q,0.145996192886612446982f64,-0.758397934778766047437f64),p);
    let h=f64_from_bits((f64_bits(t)+2147483648)&18446744072635809792);
    let u=a/(h*h);
    return trig.signed(fused(h,(u-h)/(2f64*h+u),h),x);
}
// Keep log2(x) split until after multiplication by y. Computing pow via
// exp(y*log(x)) loses an entire octave for large y close to x=1.
record Pair {hi:f64,lo:f64,}
fn pair(u:f64,v:f64)->Pair {
    let hi=trig.chop(u+v);
    return Pair{hi:hi,lo:v-(hi-u)};
}
fn near_one(x:f64)->Pair {
    let t=x-1f64;
    let w=t*t*fused(-t,0.33333333333333333f64-t*0.25f64,0.5f64);
    return pair(t*1.44269502162933349609f64,fused(t,1.92596299112661746887e-8f64,-w*1.442695040888963387f64));
}
fn power_series(z:f64)->f64 {
    let a=fused(z,2.06975017800338417784e-1f64,2.30660745775561754067e-1f64);
    let b=fused(z,fused(z,a,2.72728123808534006489e-1f64),3.33333329818377432918e-1f64);
    let c=fused(z,fused(z,b,4.28571428578550184252e-1f64),5.99999999999994648725e-1f64);
    return z*z*c;
}
fn log_product(x:f64,middle:Bool)->Pair {
    let base=if middle {1.5f64} else {1f64};
    let delta=x-base;
    let inv=1f64/(x+base);
    let s=delta*inv;
    let hi=trig.chop(s);
    let bits=(wrapping_shr(trig.high(x),1)|0x20000000)+0x80000+(if middle {0x40000} else {0});
    let head=f64_from_bits(wrapping_shl(bits,32));
    let tail=x-(head-base);
    let lo=inv*fused(-hi,tail,delta-hi*head);
    let square=hi*hi;
    let residual=fused(lo,hi+s,power_series(s*s));
    let p=trig.chop(3f64+square+residual);
    let q=residual-((p-3f64)-square);
    return pair(hi*p,fused(lo,p,q*s));
}
fn power_log(x:f64)->Pair {
    let n=normal(x);
    let middle=n.bits>0x3988e&&n.bits<0xbb67a;
    let extra=n.bits>=0xbb67a;
    let exponent=n.k+(if extra {1f64} else {0f64});
    let p=log_product(if extra {n.m*0.5f64} else {n.m},middle);
    let offset=if middle {5.84962487220764160156e-1f64} else {0f64};
    let correction=if middle {1.35003920212974897128e-8f64} else {0f64};
    let a=9.61796700954437255859e-1f64*p.hi;
    let b=fused(-7.02846165095275826516e-9f64,p.hi,p.lo*9.61796693925975554329e-1f64)+correction;
    let hi=trig.chop(((a+b)+offset)+exponent);
    return Pair{hi:hi,lo:b-(((hi-exponent)-offset)-a)};
}
fn power_exp(hi:f64,lo:f64)->f64 {
    let t=trig.chop(lo+hi);
    let u=t*6.93147182464599609375e-1f64;
    let v=fused(lo-(t-hi),6.93147180559945286227e-1f64,-t*1.90465429995776804525e-9f64);
    let z=u+v;
    let w=v-(z-u);
    let p=fused(-z*z,exponential(z*z),z);
    let q=z*p/((p-2f64)-fused(z,w,w));
    return 1f64-(q-z);
}
fn power_magnitude(a:f64,y:f64)->f64 {
    let large=trig.high(y)>0x41e00000;
    if large&&(trig.high(y)>0x43f00000||trig.high(a)<0x3fefffff||trig.high(a)>0x3ff00000) {
        return if (a>1f64)==(y>0f64) {infinity()} else {0f64};
    }
    let p=if large {near_one(a)} else {power_log(a)};
    let head=trig.chop(y);
    let lo=fused(y-head,p.hi,y*p.lo);
    let hi=head*p.hi;
    let sum=lo+hi;
    if sum>1024f64||(sum==1024f64&&lo+8.0085662595372944372e-17f64>sum-hi) {return infinity();}
    if sum<(-1075f64)||(sum==(-1075f64)&&lo<=sum-hi) {return 0f64;}
    let n=if trig.high(sum)>0x3fe00000 {trig.signed(floor(abs(sum)+0.5f64),sum)} else {0f64};
    return scale(power_exp(hi-n,lo),number.int32(n));
}
pub fn pow(x:f64,y:f64)->f64 {
    if y==0f64 {return 1f64;}
    if is_nan(x)||is_nan(y) {return nan();}
    let a=abs(x);
    if !is_finite(y) {
        if a==1f64 {return nan();}
        return if (a>1f64)==(y>0f64) {infinity()} else {0f64};
    }
    if y==1f64 {return x;}
    if y==(-1f64) {return 1f64/x;}
    if y==2f64 {return x*x;}
    if y==0.5f64&&!negative(x) {return sqrt(x);}
    if x<0f64&&is_finite(x)&&trunc(y)!=y {return nan();}
    let odd=negative(x)&&abs(y)<9007199254740992f64&&number.remainder(abs(y),2f64)==1f64;
    if a==0f64||a==1f64||!is_finite(x) {
        let value=if y<0f64 {1f64/a} else {a};
        return if odd {-value} else {value};
    }
    let value=power_magnitude(a,y);
    return if odd {-value} else {value};
}

// Math.hypot scales once for the complete vector. Repeated binary hypot
// changes rounding and can overflow while the input components are finite.
pub fn hypot_all(values:List<f64>)->f64 {
    var largest:f64=0f64;
    var infinite:Bool=false;
    for x in values {
        if abs(x)==infinity() {infinite=true;}
        largest=max(largest,abs(x));
    }
    if infinite {return infinity();}
    if largest==0f64||is_nan(largest) {return largest;}
    var total:f64=0f64;
    var error:f64=0f64;
    for x in values {
        let v=x/largest;
        let term=v*v-error;
        let next=total+term;
        error=(next-total)-term;
        total=next;
    }
    return sqrt(total)*largest;
}
pub fn fround(x:f64)->f64 {return f64_from_f32(f32_from_f64(x));}
pub fn imul(a:f64,b:f64)->f64 {
    let product=word_widen_u32_to_u64(number.uint32(a))*word_widen_u32_to_u64(number.uint32(b));
    return f64_from_i32(number.int32(f64_from_u32(word_narrow_u64_to_u32(product))));
}
fn half_exp(x:f64)->f64 {
    if x<709.7822265625f64 {return 0.5f64*exp(x);}
    if x>710.4758600739439f64 {return infinity();}
    let w=exp(0.5f64*x);
    return (0.5f64*w)*w;
}
pub fn cosh(x:f64)->f64 {
    let t=abs(x);
    if trig.high(t)<0x3fd62e43 {
        let u=expm1(t);
        let w=1f64+u;
        if trig.high(t)<0x3c800000 {return w;}
        return 1f64+u*u/(w+w);
    }
    if t<22f64 {let e=exp(t);return 0.5f64*e+0.5f64/e;}
    return half_exp(t);
}
pub fn sinh(x:f64)->f64 {
    if !is_finite(x)||trig.high(x)<0x3e300000 {return x;}
    let a=abs(x);
    if a>=22f64 {return trig.signed(half_exp(a),x);}
    let t=expm1(a);
    let v=if a<1f64 {2f64*t-t*t/(t+1f64)} else {t+t/(t+1f64)};
    return trig.signed(0.5f64*v,x);
}
pub fn tanh(x:f64)->f64 {
    if is_nan(x)||trig.high(x)<0x3e300000 {return x;}
    let a=abs(x);
    if a>=22f64 {return sign(x);}
    if a>=1f64 {return trig.signed(1f64-2f64/(expm1(2f64*a)+2f64),x);}
    let t=expm1(-2f64*a);
    return trig.signed(-t/(t+2f64),x);
}
pub fn acosh(x:f64)->f64 {
    if x<1f64 {return nan();}
    if trig.high(x)>=0x41b00000 {return log(x)+0.6931471805599453f64;}
    if x==1f64 {return 0f64;}
    if trig.high(x)>0x40000000 {return log(2f64*x-1f64/(x+sqrt(x*x-1f64)));}
    let t=x-1f64;
    return log1p(t+sqrt(2f64*t+t*t));
}
pub fn asinh(x:f64)->f64 {
    if !is_finite(x)||trig.high(x)<0x3e300000 {return x;}
    let a=abs(x);
    if trig.high(x)>0x41b00000 {return trig.signed(log(a)+0.6931471805599453f64,x);}
    if trig.high(x)>0x40000000 {return trig.signed(log(2f64*a+1f64/(sqrt(x*x+1f64)+a)),x);}
    let t=x*x;
    return trig.signed(log1p(a+t/(1f64+sqrt(1f64+t))),x);
}
pub fn atanh(x:f64)->f64 {
    let a=abs(x);
    if a>1f64 {return nan();}
    if a==1f64 {return trig.signed(infinity(),x);}
    if trig.high(x)<0x3e300000 {return x;}
    let t=2f64*a;
    let q=if a<0.5f64 {t+t*a/(1f64-a)} else {t/(1f64-a)};
    return trig.signed(0.5f64*log1p(q),x);
}
pub fn clz32(x:f64)->f64 {
    let word=number.uint32(x);
    var count:u32=32;
    for i in 0..32 {
        if wrapping_shr(word,i)!=0 {count=31-i;}
    }
    return f64_from_u32(count);
}
