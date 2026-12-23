// Generated from pu61-logistics-flow by scripts/raising/portagents.mjs
module StudioFlowMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn close(web_local_0:f64,web_local_1:f64)->Bool {
return (numeric.abs(number.subtract(web_local_0,web_local_1))<=numeric.max(f64_from_bits(4427486594234968593),number.multiply(numeric.abs(web_local_1),f64_from_bits(4487126258331716666))));
}
pub fn rounded(web_local_0:f64,web_local_1:f64)->Bool {
return (numeric.abs(number.subtract(web_local_0,web_local_1))<=number.multiply(number.multiply(f64_from_bits(4629700416936869888),f64_from_bits(4372995238176751616)),numeric.max(numeric.abs(web_local_0),numeric.abs(web_local_1))));
}
pub fn residual(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
return number.add(number.subtract(number.add(number.subtract(number.subtract(web_local_0,web_local_1),web_local_2),web_local_3),web_local_4),web_local_5);
}
