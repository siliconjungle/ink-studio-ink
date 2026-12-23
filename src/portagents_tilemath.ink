// Generated from pu36-navigation-tiles by scripts/raising/portagents.mjs
module StudioTileMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn keyOf(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.multiply(web_local_1,web_local_2),web_local_0);
}
pub fn xAt(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64)->f64 {
return choose((web_local_0==number.subtract(web_local_1,f64_from_bits(4607182418800017408))),web_local_2,number.add(web_local_3,number.multiply(web_local_0,web_local_4)));
}
pub fn zAt(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64)->f64 {
return choose((web_local_0==number.subtract(web_local_1,f64_from_bits(4607182418800017408))),web_local_2,number.add(web_local_3,number.multiply(web_local_0,web_local_4)));
}
