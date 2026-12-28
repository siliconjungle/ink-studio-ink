module Studio.JsNumberTests;
import "../src/js_number.ink" as number;
import "../src/js_math.ink" as math;

// Exercise the exact sign mask used by the former vector and trig routines,
// including payloads that cannot be constructed as a decimal f64 literal.
fn sign_pair(bits:u64)->Bool {
    let a=f64_from_bits(bits);
    let b=f64_from_bits(bits | 9223372036854775808);
    return f64_bits(number.absolute(a))==bits && f64_bits(number.absolute(b))==bits &&
        f64_bits(math.abs(a))==bits && f64_bits(math.abs(b))==bits;
}
fn test_signed_zeros_subnormals_and_finite_boundaries()->Bool {
    return sign_pair(0) && sign_pair(1) && sign_pair(4503599627370495) &&
        sign_pair(4503599627370496) && sign_pair(4607182418800017408) &&
        sign_pair(9218868437227405311);
}
fn test_infinity_and_nan_payloads()->Bool {
    return sign_pair(9218868437227405312) && sign_pair(9218868437227405313) &&
        sign_pair(9221120237041090561) && sign_pair(9223372036854775807);
}
fn test_remainder_preserves_dividend_sign()->Bool {
    return f64_bits(number.remainder(-2f64,1f64))==9223372036854775808 &&
        number.remainder(-7.5f64,-3f64)== -1.5f64 &&
        f64_bits(number.remainder(f64_from_bits(9223372036854775809),-1f64))==9223372036854775809;
}
