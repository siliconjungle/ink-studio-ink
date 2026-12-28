module Studio.JsNumber;

// Ordinary Ink definitions. Numeric execution is not F64 proof admission.
fn add(a:f64,b:f64)->f64 { return a+b; }
fn subtract(a:f64,b:f64)->f64 { return a-b; }
fn multiply(a:f64,b:f64)->f64 { return a*b; }
fn divide(a:f64,b:f64)->f64 { return a/b; }
fn negate(a:f64)->f64 { return -a; }
// Taking the sign bit through u64 for every component allocates BigInts on
// the JavaScript target. Only NaN needs the bit path to preserve its payload.
pub fn absolute(x:f64)->f64 {
    if x>0f64 { return x; }
    if x<0f64 { return -x; }
    if x==0f64 { return 0f64; }
    return f64_from_bits(f64_bits(x) & 9223372036854775807);
}
fn truthy(a:f64)->Bool { return !is_nan(a) && a!=0f64; }
fn strict_equal(a:f64,b:f64)->Bool { return a==b; }
fn same_value(a:f64,b:f64)->Bool {
    return if is_nan(a) {is_nan(b)} else {f64_bits(a)==f64_bits(b)};
}
fn same_value_zero(a:f64,b:f64)->Bool {
    return if is_nan(a) {is_nan(b)} else {a==b};
}
fn round_finite(a:f64)->f64 {
    let lower=floor(a);
    return if a>=-0.5f64 && a<0f64 {f64_from_bits(9223372036854775808)} else {
        if a-lower<0.5f64 {lower} else {lower+1f64}
    };
}
fn round(a:f64)->f64 {
    return if !is_finite(a) || a==0f64 {a} else {round_finite(a)};
}

fn uint32(a:f64)->u32 {
    let integral=trunc(a);
    let quotient=trunc(integral/4294967296f64);
    let remainder=integral-quotient*4294967296f64;
    let positive=if remainder<0f64 {remainder+4294967296f64} else {remainder};
    return if !is_finite(a) || a==0f64 {0} else {
        u32_from_f64(positive).fold(fn(value)=>value,fn(unit)=>0)
    };
}
fn int32(a:f64)->i32 {
    let word=uint32(a);
    let signed=if word>=2147483648 {f64_from_u32(word)-4294967296f64} else {f64_from_u32(word)};
    return i32_from_f64(signed).fold(fn(value)=>value,fn(unit)=>0);
}

record Parts { significand:u64, exponent:i32, }
fn parts(magnitude:u64)->Parts {
    let encoded=word_narrow_u64_to_u32(wrapping_shr(magnitude,52));
    let exponent=i32_from_f64(f64_from_u32(encoded)).fold(fn(value)=>value,fn(unit)=>0);
    let fraction=magnitude & 4503599627370495;
    return Parts{significand:if encoded==0 {fraction} else {fraction+4503599627370496},
        exponent:if encoded==0 {-1074} else {exponent-1075}};
}
fn power_two(exponent:i32)->f64 {
    let encoded=u64_from_f64(f64_from_i32(exponent+1023)).fold(fn(value)=>value,fn(unit)=>0);
    let subnormal=u32_from_f64(f64_from_i32(exponent+1074)).fold(fn(value)=>value,fn(unit)=>0);
    return if exponent>=-1022 {f64_from_bits(wrapping_shl(encoded,52))} else {
        f64_from_bits(wrapping_shl(1,subnormal))
    };
}
fn finite_remainder(a:f64,b:f64)->f64 {
    let sign=f64_bits(a) & 9223372036854775808;
    let x=parts(f64_bits(a) & 9223372036854775807);
    let y=parts(f64_bits(b) & 9223372036854775807);
    let count=u32_from_f64(f64_from_i32(x.exponent-y.exponent)).fold(fn(value)=>value,fn(unit)=>0);
    let initial=rem_or(x.significand,y.significand,0);
    let remainder=repeat_until(count,initial,fn(value)=>value==0,
        fn(index)=>fn(value)=>rem_or(value*2,y.significand,0));
    let value=f64_from_u64(remainder)*power_two(y.exponent);
    return f64_from_bits(f64_bits(value) | sign);
}
// Exact binary significand arithmetic avoids the rounded x-trunc(x/y)*y
// formula, including overflowing quotients and subnormal divisors.
fn remainder(a:f64,b:f64)->f64 {
    let x=absolute(a);
    let y=absolute(b);
    return if is_nan(a) || is_nan(b) || !is_finite(a) || b==0f64 {f64_from_bits(9221120237041090560)} else {
        if !is_finite(b) || a==0f64 || x<y {a} else {finite_remainder(a,b)}
    };
}

// Bitwise operators coerce both operands before the operation. Only >>> has
// an unsigned result. Large and negative shifts use the low five bits.
fn signed(word:u32)->f64 {
    return f64_from_i32(int32(f64_from_u32(word)));
}
pub fn bit_and(a:f64,b:f64)->f64 { return signed(uint32(a) & uint32(b)); }
pub fn bit_or(a:f64,b:f64)->f64 { return signed(uint32(a) | uint32(b)); }
pub fn bit_xor(a:f64,b:f64)->f64 { return signed(uint32(a) ^ uint32(b)); }
pub fn complement(a:f64)->f64 { return signed(uint32(a) ^ 4294967295); }
pub fn left(a:f64,b:f64)->f64 { return signed(wrapping_shl(uint32(a),uint32(b) & 31)); }
pub fn unsigned_right(a:f64,b:f64)->f64 { return f64_from_u32(wrapping_shr(uint32(a),uint32(b) & 31)); }
pub fn right(a:f64,b:f64)->f64 {
    let shift=uint32(b) & 31;
    let word=uint32(a);
    let moved=wrapping_shr(word,shift);
    if word<2147483648 || shift==0 {return f64_from_u32(moved);}
    return signed(moved | wrapping_shl(4294967295,32-shift));
}
