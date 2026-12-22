module Studio.JsMath;

import "geometry_math.ink" as geometry;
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
pub fn atan2(y:f64,x:f64)->f64 {
    if is_nan(x)||is_nan(y) {return nan();}
    let pi=3.141592653589793f64;
    if y==0f64 {
        if negative(x) {return if negative(y) {-pi} else {pi};}
        return y;
    }
    if !is_finite(y)&&!is_finite(x) {return geometry.atan2(sign(y),sign(x));}
    if !is_finite(x) && x>0f64 {return 0f64*sign(y);}
    return geometry.atan2(y,x);
}
pub fn atan(x:f64)->f64 {return atan2(x,1f64);}
pub fn acos(x:f64)->f64 {
    return if abs(x)>1f64||is_nan(x) {nan()} else {geometry.acos(x)};
}
pub fn asin(x:f64)->f64 { return atan2(x,sqrt((1f64-x)*(1f64+x))); }

// Split ln(2) keeps the reduced argument accurate near an integer octave.
pub fn exp(x:f64)->f64 {
    if is_nan(x) {return x;}
    if x>709.782712893384f64 {return infinity();}
    if x<(-745.1332191019411f64) {return 0f64;}
    let k=number.round(x*1.4426950408889634f64);
    let exponent=number.int32(k);
    let reduced=(x-k*0.6931471803691238f64)-k*0.00000000019082149292705877f64;
    var sum:f64=1f64;
    for i in 0..15 {sum=1f64+reduced*sum/f64_from_u32(15-i);}
    if exponent==1024 {return (sum*2f64)*number.power_two(1023);}
    if exponent<(-1022) {return (sum*number.power_two(exponent+54))*number.power_two(-54);}
    return sum*number.power_two(exponent);
}
pub fn log(x:f64)->f64 {
    if x==0f64 {return -infinity();}
    if x<0f64 {return nan();}
    if !is_finite(x) {return x;}
    let small=x<number.power_two(-1022);
    let scaled=if small {x*number.power_two(54)} else {x};
    let raw=number.parts(f64_bits(scaled)).exponent+52;
    let man=scaled/number.power_two(raw);
    let lower=man>1.4142135623730951f64;
    let m=if lower {man*0.5f64} else {man};
    let k=f64_from_i32(raw)+(if lower {1f64} else {0f64})-(if small {54f64} else {0f64});
    let t=(m-1f64)/(m+1f64);
    var sum:f64=0f64;
    for i in 0..12 {sum=1f64/f64_from_u32(23-2*i)+t*t*sum;}
    return k*0.6931471803691238f64+(2f64*t*sum+k*0.00000000019082149292705877f64);
}
pub fn log2(x:f64)->f64 {return log(x)*1.4426950408889634f64;}
pub fn pow(x:f64,y:f64)->f64 {
    if y==0f64 {return 1f64;}
    if is_nan(x)||is_nan(y)||(!is_finite(y)&&abs(x)==1f64) {return nan();}
    if x<0f64&&is_finite(x)&&is_finite(y)&&trunc(y)!=y {return nan();}
    let mag=exp(log(abs(x))*y);
    return if negative(x)&&number.remainder(abs(y),2f64)==1f64 {-mag} else {mag};
}
