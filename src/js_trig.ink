module Studio.JsTrig;
import "geometry_math.ink" as g;
import "rig.ink" as r;

// Coefficients and reduction formulae adapted from fdlibm as used by V8
// (nodejs/node v22.22.1, deps/v8/src/base/ieee754.cc).
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
// Developed at SunSoft, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
//
// Keep the evaluation order, including the tiny remainder beyond x. One
// bit of sine becomes a visible particle jump after hash amplification.
fn high(v:f64)->u64 {return wrapping_shr(f64_bits(v),32) & 2147483647;}
fn chop(v:f64)->f64 {return f64_from_bits(f64_bits(v) & 18446744069414584320);}
// The pinned arm64 V8 library contracts polynomial multiply-adds.
// Recover the two rounding errors explicitly so the same Ink arithmetic
// works on backends without a fused instruction. All operands here are
// reduced, hence safe for a binary64 Dekker split.
fn split(a:f64)->f64 {
    let t=134217729f64*a;
    return t-(t-a);
}
fn fused(a:f64,b:f64,c:f64)->f64 {
    let p=a*b;
    let sum=p+c;
    let x=split(a);
    let y=split(b);
    let dx=a-x;
    let dy=b-y;
    let residual=(((x*y-p)+x*dy)+dx*y)+dx*dy;
    let t=sum-p;
    let error=(p-(sum-t))+(c-t);
    return sum+(residual+error);
}
fn sine(x:f64,y:f64,headOnly:Bool)->f64 {
    if high(x)<0x3e400000 {return x;}
    let z=x*x;
    let v=z*x;
    let c= -1.66666666666666324348e-1f64;
    let t=fused(z,1.58969099521155010221e-10f64,-2.50507602534068634195e-8f64);
    let s=fused(z,fused(z,t,2.75573137070700676789e-6f64),-1.98412698298579493134e-4f64);
    let p=fused(z,s,8.33333333332248946124e-3f64);
    if headOnly {return fused(v,fused(z,p,c),x);}
    let tail=fused(z,0.5f64*y-v*p,-y);
    return x-fused(-v,c,tail);
}
fn cosine(x:f64,y:f64)->f64 {
    let h=high(x);
    if h<0x3e400000 {return 1f64;}
    let z=x*x;
    let a=fused(z,-1.13596475577881948265e-11f64,2.08757232129817482790e-9f64);
    let b=fused(z,fused(z,a,-2.75573143513906633035e-7f64),2.48015872894767294178e-5f64);
    let p=z*fused(z,fused(z,b,-1.38888888888741095749e-3f64),4.16666666666666019037e-2f64);
    let tail=fused(z,p,-x*y);
    if h<0x3fd33333 {return 1f64-(0.5f64*z-tail);}
    let q=if h>0x3fe90000 {0.28125f64} else {chop(g.abs(x)*0.25f64)};
    return (1f64-q)-((0.5f64*z-q)-tail);
}
record Reduced {q:f64,x:f64,y:f64,}
fn reduced(q:f64,head:f64,tail:f64)->Reduced {
    let x=head-tail;
    return Reduced{q:q,x:x,y:(head-x)-tail};
}

// For very large values use a window of the base-2^24 expansion of 2/pi.
// Unlike ordinary multiplication this retains the quadrant at every exponent.
fn wide(a:f64)->Reduced {
    let bits=f64_bits(a);
    let exponent=f64_from_u64(wrapping_shr(bits,52))-1075f64;
    let base=floor(exponent/24f64);
    let start=g.unsigned(base+2f64);
    let scale=f64_from_u32(wrapping_shl(1,g.unsigned(exponent-base*24f64)));
    let v=r.point(f64_from_u64(bits & 16777215),f64_from_u64(wrapping_shr(bits,24) & 16777215),
        16f64+f64_from_u64(wrapping_shr(bits,48) & 15));
    let digits=g.twoOverPi();
    var state:g.Limbs=g.Limbs{carry:0f64,shift:0f64,integer:0f64,head:0f64,tail:0f64};
    var parts:Buffer<f64>=Buffer.empty();
    for i in 0..10 {
        state=g.limb(digits,v,start,scale,9-i,state);
        parts=parts.push(state.integer);
    }
    let round=if state.head>=8388608f64 {1f64} else {0f64};
    let words=parts.freeze();
    return assemble(words,state.head,state.integer,round);
}
fn assemble(words:List<f64>,head:f64,whole:f64,round:f64)->Reduced {
    let b=1f64/16777216f64;
    let h=head*b-round;
    let l=words.at_or(7,0f64)*b*b;
    let t=words.at_or(6,0f64)*b*b*b;
    let u=(words.at_or(5,0f64)+words.at_or(4,0f64)*b)*b*b*b*b;
    let c=1.5707962512969970703125f64;
    let d=7.54978941586159635335e-8f64;
    let e=5.39030252995776476554e-15f64;
    let f=3.28200341580791294123e-22f64;
    let p=h*c;
    let q=h*d+l*c;
    let s=h*e+l*d+t*c;
    let low=h*f+l*e+t*d+u*c;
    let x=p+(q+(s+low));
    return Reduced{q:whole+round,x:x,y:(((p-x)+q)+s)+low};
}
fn reduce(a:f64)->Reduced {
    let h=high(a);
    if h<=0x3fe921fb {return Reduced{q:0f64,x:a,y:0f64};}
    if h>0x413921fb {return wide(a);}
    let n=if h<0x4002d97c {1f64} else {floor(a*0.6366197723675814f64+0.5f64)};
    let p=a-n*1.57079632673412561417f64;
    let q=n*6.07710050650619224932e-11f64;
    if h<0x4002d97c {
        if h==0x3ff921fb {return reduced(n,p-6.07710050630396597660e-11f64,2.02226624879595063154e-21f64);}
        return reduced(n,p,q);
    }
    let exp=wrapping_shr(h,20);
    if exp<=wrapping_shr(high(p-q),20)+16 {return reduced(n,p,q);}
    let t=n*6.07710050630396597660e-11f64;
    let x=p-t;
    let y=n*2.02226624879595063154e-21f64-((p-x)-t);
    if exp<=wrapping_shr(high(x-y),20)+49 {return reduced(n,x,y);}
    let u=n*2.02226624871116645580e-21f64;
    let z=x-u;
    return reduced(n,z,n*8.47842766036889956997e-32f64-((x-z)-u));
}
fn wave(a:f64,offset:f64)->f64 {
    let d=reduce(a);
    let q=g.mod(d.q+offset,4f64);
    let v=if q==1f64 || q==3f64 {cosine(d.x,d.y)} else {sine(d.x,d.y,high(a)<=0x3fe921fb)};
    return if q>=2f64 {-v} else {v};
}
pub fn sin(x:f64)->f64 {
    if x==0f64 {return x;}
    if !is_finite(x) {return x-x;}
    let v=wave(g.abs(x),0f64);
    return if x<0f64 {-v} else {v};
}
pub fn cos(x:f64)->f64 {
    if !is_finite(x) {return x-x;}
    return wave(g.abs(x),1f64);
}
