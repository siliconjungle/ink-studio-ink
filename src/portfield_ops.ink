module StudioPortfieldOps;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
pub fn channel_add(web_local_0:f64,web_local_1:f64)->f64 {
return number.add(web_local_0,web_local_1);
}
pub fn channel_subtract(web_local_0:f64,web_local_1:f64)->f64 {
return number.subtract(web_local_0,web_local_1);
}
pub fn channel_multiply(web_local_0:f64,web_local_1:f64)->f64 {
return number.multiply(web_local_0,web_local_1);
}
pub fn channel_divide(web_local_0:f64,web_local_1:f64)->f64 {
return number.divide(web_local_0,web_local_1);
}
pub fn channel_difference(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.abs(number.subtract(web_local_0,web_local_1));
}
pub fn channel_power(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.pow(web_local_0,web_local_1);
}
pub fn channel_greater(web_local_0:f64,web_local_1:f64)->f64 {
return choose((web_local_0>web_local_1),f64_from_bits(4607182418800017408),f64_from_bits(0));
}
pub fn channel_less(web_local_0:f64,web_local_1:f64)->f64 {
return choose((web_local_0<web_local_1),f64_from_bits(4607182418800017408),f64_from_bits(0));
}
pub fn channel_equal(web_local_0:f64,web_local_1:f64)->f64 {
return choose((web_local_0==web_local_1),f64_from_bits(4607182418800017408),f64_from_bits(0));
}
pub fn blend_multiply(web_local_0:f64,web_local_1:f64)->f64 {
return number.multiply(web_local_0,web_local_1);
}
pub fn blend_screen(web_local_0:f64,web_local_1:f64)->f64 {
return number.subtract(number.add(web_local_0,web_local_1),number.multiply(web_local_0,web_local_1));
}
pub fn blend_overlay(web_local_0:f64,web_local_1:f64)->f64 {
return choose((web_local_0<f64_from_bits(4602678819172646912)),number.multiply(number.multiply(f64_from_bits(4611686018427387904),web_local_0),web_local_1),number.subtract(f64_from_bits(4607182418800017408),number.multiply(number.multiply(f64_from_bits(4611686018427387904),number.subtract(f64_from_bits(4607182418800017408),web_local_0)),number.subtract(f64_from_bits(4607182418800017408),web_local_1))));
}
pub fn blend_copy(web_local_0:f64,web_local_1:f64)->f64 {
return web_local_1;
}
pub fn blend_softLight(web_local_0:f64,web_local_1:f64)->f64 {
return choose((web_local_1<=f64_from_bits(4602678819172646912)),number.subtract(web_local_0,number.multiply(number.multiply(number.subtract(f64_from_bits(4607182418800017408),number.multiply(f64_from_bits(4611686018427387904),web_local_1)),web_local_0),number.subtract(f64_from_bits(4607182418800017408),web_local_0))),number.add(web_local_0,number.multiply(number.subtract(number.multiply(f64_from_bits(4611686018427387904),web_local_1),f64_from_bits(4607182418800017408)),number.subtract(choose((web_local_0<=f64_from_bits(4598175219545276416)),number.multiply(number.add(number.multiply(number.subtract(number.multiply(f64_from_bits(4625196817309499392),web_local_0),f64_from_bits(4622945017495814144)),web_local_0),f64_from_bits(4616189618054758400)),web_local_0),sqrt(web_local_0)),web_local_0))));
}
pub fn blend_add(web_local_0:f64,web_local_1:f64)->f64 {
return number.add(web_local_0,web_local_1);
}
pub fn blend_subtract(web_local_0:f64,web_local_1:f64)->f64 {
return number.subtract(web_local_0,web_local_1);
}
pub fn blend_difference(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.abs(number.subtract(web_local_0,web_local_1));
}
pub fn blend_exclusion(web_local_0:f64,web_local_1:f64)->f64 {
return number.subtract(number.add(web_local_0,web_local_1),number.multiply(number.multiply(f64_from_bits(4611686018427387904),web_local_0),web_local_1));
}
pub fn height_RasterHeightWeight(web_local_0:f64,web_local_1:f64)->f64 {
let web_local_2:f64=choose(number.truthy(web_local_1),numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),number.add(f64_from_bits(4602678819172646912),number.divide(number.multiply(f64_from_bits(4602678819172646912),web_local_0),web_local_1)))),choose((web_local_0>=f64_from_bits(0)),f64_from_bits(4607182418800017408),f64_from_bits(0)));
return number.multiply(number.multiply(web_local_2,web_local_2),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_2)));
}
