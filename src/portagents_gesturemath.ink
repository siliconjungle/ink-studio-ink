// Generated from pui5-gesture-score and pui6-gesture-player by scripts/raising/portagents.mjs
module StudioGestureMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn mix(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return choose(((web_local_0==web_local_1)||(web_local_2==f64_from_bits(0))),web_local_0,choose((web_local_2==f64_from_bits(4607182418800017408)),web_local_1,number.add(number.multiply(web_local_0,number.subtract(f64_from_bits(4607182418800017408),web_local_2)),number.multiply(web_local_1,web_local_2))));
}
pub fn clamp(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return numeric.max(web_local_1,numeric.min(web_local_2,web_local_0));
}
pub fn smooth(web_local_0:f64)->f64 {
return number.multiply(number.multiply(web_local_0,web_local_0),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_0)));
}
pub fn slew(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return choose((numeric.abs(number.subtract(web_local_1,web_local_0))<=web_local_2),web_local_1,number.add(web_local_0,choose((web_local_1>web_local_0),web_local_2,number.negate(web_local_2))));
}
pub fn same(web_local_0:f64,web_local_1:f64,web_local_2:f64)->Bool {
return (numeric.abs(number.subtract(web_local_0,web_local_1))<=web_local_2);
}
pub fn rejoin(web_local_0:f64,web_local_1:f64)->f64 {
return choose((numeric.abs(number.subtract(web_local_0,web_local_1))<=number.multiply(number.multiply(f64_from_bits(4611686018427387904),f64_from_bits(4372995238176751616)),numeric.max(f64_from_bits(4607182418800017408),web_local_0))),web_local_1,floor(web_local_0));
}
