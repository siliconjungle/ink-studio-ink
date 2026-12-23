// Generated from pu38-material-phases by scripts/raising/portagents.mjs
module StudioPhaseMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn flow(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
return number.multiply(web_local_0,number.add(number.multiply(web_local_1,number.subtract(web_local_2,web_local_3)),number.divide(number.multiply(web_local_4,choose((web_local_4>=f64_from_bits(0)),web_local_2,web_local_3)),web_local_5)));
}
pub fn moved(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
return number.multiply(web_local_0,numeric.min(numeric.min(f64_from_bits(4607182418800017408),number.divide(web_local_1,web_local_2)),number.divide(number.subtract(web_local_3,web_local_4),web_local_5)));
}
pub fn energy(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.divide(number.multiply(web_local_0,web_local_1),number.add(web_local_2,web_local_3));
}
pub fn exchange(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.multiply(number.subtract(web_local_0,web_local_1),number.negate(numeric.expm1(number.multiply(number.negate(web_local_2),web_local_3))));
}
