// Generated from puhy-modal-mesh by scripts/raising/portagents.mjs
module StudioModalMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn tau(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.divide(number.subtract(web_local_1,web_local_0),number.multiply(f64_from_bits(4611686018427387904),web_local_2));
}
pub fn relative(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.divide(sqrt(number.divide(web_local_0,web_local_1)),web_local_2);
}
pub fn frequency(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.divide(number.multiply(sqrt(number.multiply(web_local_1,web_local_0)),web_local_2),number.multiply(f64_from_bits(4611686018427387904),f64_from_bits(4614256656552045848)));
}
pub fn threshold(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.max(f64_from_bits(4427486594234968593),number.multiply(number.multiply(web_local_1,web_local_0),f64_from_bits(4620693217682128896)));
}
pub fn rotateX(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.subtract(number.multiply(web_local_2,web_local_0),number.multiply(web_local_3,web_local_1));
}
pub fn rotateY(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(number.multiply(web_local_3,web_local_0),number.multiply(web_local_2,web_local_1));
}
pub fn coefficientT(web_local_0:f64)->f64 {
return number.divide(choose((web_local_0<f64_from_bits(0)),number.negate(f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)),number.add(numeric.abs(web_local_0),numeric.hypot_all([f64_from_bits(4607182418800017408),web_local_0])));
}
pub fn coefficientC(web_local_0:f64)->f64 {
return number.divide(f64_from_bits(4607182418800017408),numeric.hypot_all([f64_from_bits(4607182418800017408),web_local_0]));
}
pub fn coefficientS(web_local_0:f64,web_local_1:f64)->f64 {
return number.multiply(web_local_0,web_local_1);
}
