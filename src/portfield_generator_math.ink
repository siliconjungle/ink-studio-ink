module StudioPortfieldGeneratorMath;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
pub fn wrap(web_local_0:f64,web_local_1:f64)->f64 {
return number.remainder(number.add(number.remainder(web_local_0,web_local_1),web_local_1),web_local_1);
}
pub fn unit(web_local_0:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_0));
}
pub fn hash(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
let web_local_3:f64=number.bit_xor(numeric.imul(number.bit_xor(web_local_0,web_local_2),f64_from_bits(4724687762995806208)),numeric.imul(number.add(web_local_1,web_local_2),f64_from_bits(4738889023680937984)));
let web_local_4:f64=numeric.imul(number.bit_xor(web_local_3,number.unsigned_right(web_local_3,f64_from_bits(4625196817309499392))),f64_from_bits(4724687762995806208));
return number.divide(number.unsigned_right(number.bit_xor(web_local_4,number.unsigned_right(web_local_4,f64_from_bits(4625196817309499392))),f64_from_bits(0)),f64_from_bits(4751297606875873280));
}
