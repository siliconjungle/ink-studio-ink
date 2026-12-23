module Studio.JsTrig;
import "js_number.ink" as number;

fn pi()->f64 {return 3.141592653589793f64;}
fn max(a:f64,b:f64)->f64 {return if a>b {a} else {b};}
fn abs(x:f64)->f64 { return f64_from_bits(f64_bits(x) & 9223372036854775807); }
fn unsigned(x:f64)->u32 { return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0); }
fn frac(x:f64)->f64 { return x-floor(x); }
fn mod(x:f64,period:f64)->f64 { return x-period*floor(x/period); }

// 2/pi limbs from libm 0.2.16, rem_pio2_large.rs.
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
// Developed at SunSoft and SunPro, Sun Microsystems, Inc. businesses.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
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


// Coefficients and reduction formulae adapted from fdlibm as used by V8
// (nodejs/node v22.22.1, deps/v8/src/base/ieee754.cc).
// Copyright (C) 1993 by Sun Microsystems, Inc. All rights reserved.
// Developed at SunSoft, a Sun Microsystems, Inc. business.
// Permission to use, copy, modify, and distribute this software is freely
// granted, provided that this notice is preserved.
//
// Keep the evaluation order, including the tiny remainder beyond x. One bit of sine
// can change downstream branch decisions.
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
    let q=if h>0x3fe90000 {0.28125f64} else {chop(abs(x)*0.25f64)};
    return (1f64-q)-((0.5f64*z-q)-tail);
}
record Reduced {q:f64,x:f64,y:f64,}
fn reduced(q:f64,head:f64,tail:f64)->Reduced {
    let x=head-tail;
    return Reduced{q:q,x:x,y:(head-x)-tail};
}

// Multiply only the window of 2/pi that can influence the quadrant.
// Base 2^24 keeps all three partial products and carries exact in f64.
record Window {q:List<f64>,unit:f64,}
record Fraction {whole:f64,negative:Bool,values:List<f64>,more:u32,}
fn window(a:f64)->Window {
    let bits=f64_bits(a);
    let exp=f64_from_u64(wrapping_shr(bits,52))-1046f64;
    let high=8388608f64+f64_from_u64(wrapping_shr(bits,29)&8388607);
    let mid=f64_from_u64(wrapping_shr(bits,5)&16777215);
    let low=f64_from_u64(bits&31)*524288f64;
    let base=max(0f64,floor((exp-3f64)/24f64));
    let unit=number.power_two(number.int32(exp-24f64*(base+1f64)));
    let start=unsigned(base);
    let table=twoOverPi();
    var out:Buffer<f64>=Buffer.empty();
    for i in 0..9 {
        let j=start+i;
        let x=high*f64_from_u32(table.at_or(j+3,0));
        let y=mid*f64_from_u32(table.at_or(j+2,0));
        let z=low*f64_from_u32(table.at_or(j+1,0));
        out=out.push(x+y+z);
    }
    return Window{q:out.freeze(),unit:unit};
}
record Digits {words:List<f64>,whole:f64,head:f64,neg:Bool,}
fn digits(w:Window,count:u32)->Digits {
    let b=16777216f64;
    var carry:f64=0f64;
    var words:Buffer<f64>=Buffer.empty();
    for j in 0..8 {
        if j<count {
            let value=w.q.at_or(count-j,0f64)+carry;
            carry=floor(value/b);
            words=words.push(value-b*carry);
        }
    }
    let d=words.freeze();
    let scaled=(w.q.at_or(0,0f64)+carry)*w.unit;
    let top=d.at_or(count-1,0f64)*w.unit/b;
    let whole=floor(scaled)+floor(top);
    let h=frac(scaled);
    let neg=h+frac(top)>=0.5f64;
    return Digits{words:d,whole:whole,head:h,neg:neg};
}
fn complement(raw:Digits,unit:f64)->Digits {
    let b=16777216f64;
    var carry:f64=0f64;
    var out:Buffer<f64>=Buffer.empty();
    for d in raw.words {
        if d!=0f64||carry!=0f64 {
            out=out.push(b-d-carry);
            carry=1f64;
        } else {out=out.push(0f64);}
    }
    let h=if unit<1f64 {1f64-raw.head-carry*unit} else {0f64};
    return Digits{words:out.freeze(),whole:raw.whole+1f64,head:h,neg:true};
}
fn fraction(w:Window,count:u32)->Fraction {
    let raw=digits(w,count);
    let d=if raw.neg {complement(raw,w.unit)} else {raw};
    let b=16777216f64;
    var values:Buffer<f64>=Buffer.empty();
    if d.head!=0f64 {
        if d.head/w.unit>=b {
            let head=floor(d.head/(b*w.unit))*b*w.unit;
            values=values.push(head).push(d.head-head);
        } else {values=values.push(d.head);}
    }
    var more:u32=if d.head==0f64 {1} else {0};
    var weight:f64=w.unit;
    for j in 0..8 {
        if j<count {
            weight=weight/b;
            let v=d.words.at_or(count-1-j,0f64)*weight;
            let x=if j==0 {frac(v)} else {v};
            if x!=0f64||values.len()>0 {
                values=values.push(x);
            } else {
                if more<4 {more=more+1;}
            }
        }
    }
    return Fraction{whole:d.whole,negative:d.neg,values:values.freeze(),more:more};
}
// Accumulate the short convolution twice. The small-to-large sum gives
// the rounded argument. Undoing it in the opposite order gives the tail.
fn multiply_pi(values:List<f64>)->List<f64> {
    let terms:List<f64>=[1.57079625129699707031f64,7.54978941586159635335e-8f64,
        5.39030252995776476554e-15f64,3.28200341580791294123e-22f64,1.27065575308067607349e-29f64];
    var out:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for value in values {
        var sum:f64=0f64;
        for j in 0..5 {
            if j<=i {sum=sum+terms.at_or(j,0f64)*values.at_or(i-j,0f64);}
        }
        out=out.push(sum);
        i=i+1;
    }
    return out.freeze();
}
fn wide(a:f64)->Reduced {
    let w=window(a);
    let f=fraction(w,4);
    let d=if f.more==0 {f} else {fraction(w,4+f.more)};
    let terms=multiply_pi(d.values);
    var high:f64=0f64;
    var i:u32=length(terms);
    for term in terms {
        i=i-1;
        high=high+terms.at_or(i,0f64);
    }
    var low:f64=terms.at_or(0,0f64)-high;
    for term in terms {
        if i>0 {low=low+term;}
        i=i+1;
    }
    return Reduced{q:d.whole,x:if d.negative {-high} else {high},y:if d.negative {-low} else {low}};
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
    let q=mod(d.q+offset,4f64);
    let v=if q==1f64 || q==3f64 {cosine(d.x,d.y)} else {sine(d.x,d.y,high(a)<=0x3fe921fb)};
    return if q>=2f64 {-v} else {v};
}
pub fn sin(x:f64)->f64 {
    if x==0f64 {return x;}
    if !is_finite(x) {return x-x;}
    let v=wave(abs(x),0f64);
    return if x<0f64 {-v} else {v};
}
pub fn cos(x:f64)->f64 {
    if !is_finite(x) {return x-x;}
    return wave(abs(x),1f64);
}

fn half_pi()->f64 {return 1.57079632679489655800f64;}
fn half_tail()->f64 {return 6.12323399573676603587e-17f64;}
fn signed(v:f64,sign:f64)->f64 {return if f64_bits(sign)>=9223372036854775808 {-v} else {v};}
fn inverse_series(t:f64)->f64 {
    let p=fused(t,3.47933107596021167570e-5f64,7.91534994289814532176e-4f64);
    let u=fused(t,fused(t,p,-4.00555345006794114027e-2f64),2.01212532134862925881e-1f64);
    let a=fused(t,fused(t,u,-3.25565818622400915405e-1f64),1.66666666666666657415e-1f64);
    let q=fused(t,7.70381505559019352791e-2f64,-6.88283971605453293030e-1f64);
    let v=fused(t,fused(t,q,2.02094576023350569471f64),-2.40339491173441421878f64);
    return (t*a)/fused(t,v,1f64);
}
pub fn acos(x:f64)->f64 {
    if !(abs(x)<=1f64) {return f64_from_bits(9221120237041090560);}
    if x==1f64 {return 0f64;}
    if high(x)<=0x3c600000 {return half_pi();}
    if high(x)<0x3fe00000 {return half_pi()-(x-fused(-x,inverse_series(x*x),half_tail()));}
    let t=(1f64-abs(x))*0.5f64;
    let s=sqrt(t);
    let p=inverse_series(t);
    if x<0f64 {return pi()-2f64*(s+fused(p,s,-half_tail()));}
    let hi=chop(s);
    let low=(t-hi*hi)/(s+hi);
    return 2f64*(hi+fused(p,s,low));
}
pub fn asin(x:f64)->f64 {
    let h=high(x);
    if !(abs(x)<=1f64) {return f64_from_bits(9221120237041090560);}
    if h<0x3e400000 {return x;}
    if h<0x3fe00000 {return fused(x,inverse_series(x*x),x);}
    let t=(1f64-abs(x))*0.5f64;
    let s=sqrt(t);
    let p=inverse_series(t);
    if h>=0x3fef3333 {return signed(half_pi()-(2f64*fused(s,p,s)-half_tail()),x);}
    let hi=chop(s);
    let low=(t-hi*hi)/(s+hi);
    let q=fused(2f64*s,p,2f64*low-half_tail());
    return signed(half_pi()*0.5f64-(q-(half_pi()*0.5f64-2f64*hi)),x);
}
fn atan_core(x:f64,hi:f64,lo:f64)->f64 {
    let z=x*x;
    let w=z*z;
    let a=fused(w,1.62858201153657823623e-2f64,4.97687799461593236017e-2f64);
    let b=fused(w,fused(w,a,6.66107313738753120669e-2f64),9.09088713343650656196e-2f64);
    let c=fused(w,fused(w,b,1.42857142725034663711e-1f64),3.33333333333329318027e-1f64);
    let d=fused(w,-3.65315727442169155270e-2f64,-5.83357013379057348645e-2f64);
    let e=fused(w,fused(w,d,-7.69187620504482999495e-2f64),-1.11111104054623557880e-1f64);
    let p=z*c+w*fused(w,e,-1.99999999998764832476e-1f64);
    if hi==0f64 {return fused(-x,p,x);}
    return hi-(fused(x,p,-lo)-x);
}
fn atan_positive(x:f64)->f64 {
    if x>=18446744073709551616f64 {return half_pi();}
    if x<0.4375f64 {return atan_core(x,0f64,0f64);}
    if x<0.6875f64 {return atan_core((2f64*x-1f64)/(2f64+x),4.63647609000806093515e-1f64,2.26987774529616870924e-17f64);}
    if x<1.1875f64 {return atan_core((x-1f64)/(x+1f64),half_pi()*0.5f64,half_tail()*0.5f64);}
    if x<2.4375f64 {return atan_core((x-1.5f64)/fused(1.5f64,x,1f64),9.82793723247329054082e-1f64,1.39033110312309984516e-17f64);}
    return atan_core(-1f64/x,half_pi(),half_tail());
}
pub fn atan(x:f64)->f64 {
    if is_nan(x)||high(x)<0x3e400000 {return x;}
    return signed(atan_positive(abs(x)),x);
}
pub fn atan2(y:f64,x:f64)->f64 {
    if is_nan(x)||is_nan(y) {return x+y;}
    let left=f64_bits(x)>=9223372036854775808;
    if y==0f64 {return if left {signed(pi(),y)} else {y};}
    if x==0f64 {return signed(half_pi(),y);}
    if !is_finite(x) {
        if !is_finite(y) {return signed(if left {pi()*0.75f64} else {pi()*0.25f64},y);}
        return signed(if left {pi()} else {0f64},y);
    }
    let diff=f64_from_u64(high(y))-f64_from_u64(high(x));
    if !is_finite(y)||diff>=63963136f64 {return signed(half_pi(),y);}
    let z=if left&&diff<(-62914560f64) {0f64} else {atan(abs(y/x))};
    return signed(if left {pi()-(z-2f64*half_tail())} else {z},y);
}
fn reciprocal(x:f64,tail:f64)->f64 {
    let sum=x+tail;
    if sum==0f64 {return 1f64/abs(sum);}
    let hi=chop(sum);
    let lo=tail-(hi-x);
    let inv=-1f64/sum;
    let t=chop(inv);
    return fused(inv,fused(t,lo,1f64+t*hi),t);
}
fn tan_poly(x:f64,y:f64)->f64 {
    let z=x*x;
    let w=z*z;
    let a=fused(w,-1.85586374855275456654e-5f64,7.81794442939557092300e-5f64);
    let b=fused(w,fused(w,a,5.88041240820264096874e-4f64),3.59207910759131235356e-3f64);
    let c=fused(w,fused(w,b,2.18694882948595424599e-2f64),1.33333333333201242699e-1f64);
    let d=fused(w,2.59073051863633712884e-5f64,7.14072491382608190305e-5f64);
    let e=fused(w,fused(w,d,2.46463134818469906812e-4f64),1.45620945432529025516e-3f64);
    let f=fused(w,fused(w,e,8.86323982359930005737e-3f64),5.39682539762260521377e-2f64);
    let s=z*x;
    return fused(3.33333333333334091986e-1f64,s,fused(z,fused(s,c+z*f,y),y));
}
fn tangent(a:f64,b:f64,inv:Bool)->f64 {
    if high(a)<0x3e300000 {return if inv {reciprocal(a,b)} else {a};}
    if high(a)>=0x3fe59428 {
        let x=(half_pi()*0.5f64-abs(a))+(half_tail()*0.5f64-signed(b,a));
        let p=tan_poly(x,0f64);
        let w=x+p;
        let v=if inv {-1f64} else {1f64};
        return signed(v-2f64*(x-(w*w/(w+v)-p)),a);
    }
    let p=tan_poly(a,b);
    return if inv {reciprocal(a,p)} else {a+p};
}
pub fn tan(x:f64)->f64 {
    if !is_finite(x) {return x-x;}
    let d=reduce(abs(x));
    return signed(tangent(d.x,d.y,mod(d.q,2f64)!=0f64),x);
}
