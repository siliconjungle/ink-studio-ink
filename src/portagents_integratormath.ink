// Generated from puhi-state-integrators by scripts/raising/portagents.mjs
module StudioIntegratorMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn stage(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(web_local_0,number.multiply(number.multiply(web_local_1,web_local_2),web_local_3));
}
pub fn combine(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
return number.add(web_local_0,number.multiply(web_local_1,number.add(number.add(number.divide(number.add(web_local_2,web_local_5),f64_from_bits(4618441417868443648)),number.divide(web_local_3,f64_from_bits(4613937818241073152))),number.divide(web_local_4,f64_from_bits(4613937818241073152)))));
}
pub fn velocity(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(web_local_0,number.multiply(web_local_1,web_local_2));
}
pub fn position(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(web_local_0,number.multiply(web_local_1,web_local_2));
}
pub fn scale(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(web_local_0,number.multiply(web_local_1,numeric.max(numeric.abs(web_local_2),numeric.abs(web_local_3))));
}
pub fn correction(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return choose((is_finite(web_local_0)),number.divide(web_local_0,f64_from_bits(4624633867356078080)),number.subtract(number.divide(web_local_1,f64_from_bits(4624633867356078080)),number.divide(web_local_2,f64_from_bits(4624633867356078080))));
}
pub fn roundoff(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.multiply(number.multiply(f64_from_bits(4611686018427387904),f64_from_bits(4372995238176751616)),numeric.max(numeric.max(numeric.abs(web_local_0),numeric.abs(web_local_1)),web_local_2));
}
