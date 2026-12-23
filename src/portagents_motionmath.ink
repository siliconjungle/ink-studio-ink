// Generated from puin-motion-sound by scripts/raising/portagents.mjs
module StudioMotionMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn mapRange(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:String,web_local_6:f64)->f64 {
let web_local_7:f64=numeric.min(f64_from_bits(4607182418800017408),numeric.max(f64_from_bits(0),number.divide(number.subtract(web_local_0,web_local_1),number.subtract(web_local_2,web_local_1))));
let web_local_8:f64=choose((web_local_5=="smoothstep"),number.multiply(number.multiply(web_local_7,web_local_7),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_7))),choose((web_local_5=="power"),numeric.pow(web_local_7,web_local_6),web_local_7));
return number.add(web_local_3,number.multiply(number.subtract(web_local_4,web_local_3),web_local_8));
}
pub fn smooth(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
return choose((web_local_2==f64_from_bits(0)),web_local_1,number.add(web_local_0,number.multiply(number.subtract(web_local_1,web_local_0),number.negate(numeric.expm1(number.divide(number.negate(number.subtract(web_local_3,web_local_4)),number.multiply(web_local_5,web_local_2)))))));
}
pub fn interpolate(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64)->f64 {
return number.add(web_local_0,number.divide(number.multiply(number.subtract(web_local_1,web_local_0),number.subtract(web_local_2,web_local_3)),number.subtract(web_local_4,web_local_3)));
}
