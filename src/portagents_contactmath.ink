// Generated from p27-surface-contacts by scripts/raising/portagents.mjs
module StudioContactMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn compare(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.subtract(number.subtract(number.add(web_local_0,web_local_1),web_local_2),web_local_3);
}
pub fn fraction(web_local_0:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_0));
}
pub fn grazing(web_local_0:f64,web_local_1:f64)->Bool {
return (numeric.min(numeric.min(web_local_0,web_local_1),number.subtract(number.subtract(f64_from_bits(4607182418800017408),web_local_0),web_local_1))<=f64_from_bits(4487126258331716666));
}
pub fn coord(web_local_0:f64)->f64 {
return number.round(number.divide(web_local_0,f64_from_bits(4532020583610935537)));
}
