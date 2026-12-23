module StudioCloudRaised;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
// cloud-recipes hash
pub fn hash(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
let web_local_3:f64=number.bit_xor(number.bit_xor(numeric.imul(web_local_0,f64_from_bits(4735067061577842688)),numeric.imul(web_local_1,f64_from_bits(4738889023697715200))),numeric.imul(web_local_2,f64_from_bits(4741788453442682880)));
return number.divide(number.unsigned_right(numeric.imul(number.bit_xor(web_local_3,number.unsigned_right(web_local_3,f64_from_bits(4623507967449235456))),f64_from_bits(4743130880514457600)),f64_from_bits(0)),f64_from_bits(4751297606875873280));
}
// cloud-recipes noise
pub fn noise_aux_118_number(web_local_8:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_8));
}
pub fn noise_aux_205_number_number_number(web_local_5:f64,web_local_6:f64,web_local_7:f64)->f64 {
let web_local_9:f64=noise_aux_118_number(number.divide(number.subtract(web_local_7,web_local_5),number.subtract(web_local_6,web_local_5)));
return number.multiply(number.multiply(web_local_9,web_local_9),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_9)));
}
pub fn noise_aux_1296_number_number_number(web_local_12:f64,web_local_13:f64,web_local_14:f64)->f64 {
let web_local_15:f64=number.bit_xor(number.bit_xor(numeric.imul(web_local_12,f64_from_bits(4735067061577842688)),numeric.imul(web_local_13,f64_from_bits(4738889023697715200))),numeric.imul(web_local_14,f64_from_bits(4741788453442682880)));
return number.divide(number.unsigned_right(numeric.imul(number.bit_xor(web_local_15,number.unsigned_right(web_local_15,f64_from_bits(4623507967449235456))),f64_from_bits(4743130880514457600)),f64_from_bits(0)),f64_from_bits(4751297606875873280));
}
pub fn noise_aux_166_number_number_number(web_local_16:f64,web_local_17:f64,web_local_18:f64)->f64 {
return number.add(web_local_16,number.multiply(number.subtract(web_local_17,web_local_16),web_local_18));
}
pub fn noise(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
let web_local_3:f64=floor(web_local_0);
let web_local_4:f64=floor(web_local_1);
let web_local_10:f64=noise_aux_205_number_number_number(f64_from_bits(0),f64_from_bits(4607182418800017408),number.subtract(web_local_0,web_local_3));
let web_local_11:f64=noise_aux_205_number_number_number(f64_from_bits(0),f64_from_bits(4607182418800017408),number.subtract(web_local_1,web_local_4));
return noise_aux_166_number_number_number(noise_aux_166_number_number_number(noise_aux_1296_number_number_number(web_local_3,web_local_4,web_local_2),noise_aux_1296_number_number_number(number.add(web_local_3,f64_from_bits(4607182418800017408)),web_local_4,web_local_2),web_local_10),noise_aux_166_number_number_number(noise_aux_1296_number_number_number(web_local_3,number.add(web_local_4,f64_from_bits(4607182418800017408)),web_local_2),noise_aux_1296_number_number_number(number.add(web_local_3,f64_from_bits(4607182418800017408)),number.add(web_local_4,f64_from_bits(4607182418800017408)),web_local_2),web_local_10),web_local_11);
}
// cloud-recipes layered
pub fn layered_aux_118_number(web_local_11:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_11));
}
pub fn layered_aux_205_number_number_number(web_local_8:f64,web_local_9:f64,web_local_10:f64)->f64 {
let web_local_12:f64=layered_aux_118_number(number.divide(number.subtract(web_local_10,web_local_8),number.subtract(web_local_9,web_local_8)));
return number.multiply(number.multiply(web_local_12,web_local_12),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_12)));
}
pub fn layered_aux_1296_number_number_number(web_local_15:f64,web_local_16:f64,web_local_17:f64)->f64 {
let web_local_18:f64=number.bit_xor(number.bit_xor(numeric.imul(web_local_15,f64_from_bits(4735067061577842688)),numeric.imul(web_local_16,f64_from_bits(4738889023697715200))),numeric.imul(web_local_17,f64_from_bits(4741788453442682880)));
return number.divide(number.unsigned_right(numeric.imul(number.bit_xor(web_local_18,number.unsigned_right(web_local_18,f64_from_bits(4623507967449235456))),f64_from_bits(4743130880514457600)),f64_from_bits(0)),f64_from_bits(4751297606875873280));
}
pub fn layered_aux_166_number_number_number(web_local_19:f64,web_local_20:f64,web_local_21:f64)->f64 {
return number.add(web_local_19,number.multiply(number.subtract(web_local_20,web_local_19),web_local_21));
}
pub fn layered_aux_1482_number_number_number(web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
let web_local_6:f64=floor(web_local_3);
let web_local_7:f64=floor(web_local_4);
let web_local_13:f64=layered_aux_205_number_number_number(f64_from_bits(0),f64_from_bits(4607182418800017408),number.subtract(web_local_3,web_local_6));
let web_local_14:f64=layered_aux_205_number_number_number(f64_from_bits(0),f64_from_bits(4607182418800017408),number.subtract(web_local_4,web_local_7));
return layered_aux_166_number_number_number(layered_aux_166_number_number_number(layered_aux_1296_number_number_number(web_local_6,web_local_7,web_local_5),layered_aux_1296_number_number_number(number.add(web_local_6,f64_from_bits(4607182418800017408)),web_local_7,web_local_5),web_local_13),layered_aux_166_number_number_number(layered_aux_1296_number_number_number(web_local_6,number.add(web_local_7,f64_from_bits(4607182418800017408)),web_local_5),layered_aux_1296_number_number_number(number.add(web_local_6,f64_from_bits(4607182418800017408)),number.add(web_local_7,f64_from_bits(4607182418800017408)),web_local_5),web_local_13),web_local_14);
}
pub fn layered(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.add(number.multiply(f64_from_bits(4603489467105573601),layered_aux_1482_number_number_number(web_local_0,web_local_1,web_local_2)),number.multiply(f64_from_bits(4598715651500560876),layered_aux_1482_number_number_number(number.add(number.multiply(f64_from_bits(4611911198408756429),web_local_0),f64_from_bits(4621312462630892339)),number.subtract(number.multiply(f64_from_bits(4611911198408756429),web_local_1),f64_from_bits(4616639978017495450)),number.add(web_local_2,f64_from_bits(4619567317775286272))))),number.multiply(f64_from_bits(4593851763903000740),layered_aux_1482_number_number_number(number.subtract(number.multiply(f64_from_bits(4616639978017495450),web_local_0),f64_from_bits(4619229547803233485)),number.add(number.multiply(f64_from_bits(4616639978017495450),web_local_1),f64_from_bits(4612361558371493478)),number.add(web_local_2,f64_from_bits(4627167142146473984)))));
}
// cloud-field smooth
pub fn smooth_aux_839_number(web_local_3:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_3));
}
pub fn smooth(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
let web_local_4:f64=smooth_aux_839_number(number.divide(number.subtract(web_local_2,web_local_0),number.subtract(web_local_1,web_local_0)));
return number.multiply(number.multiply(web_local_4,web_local_4),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_4)));
}
// cloud-field integral
pub fn integral(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
if (web_local_2<=web_local_0) {
return f64_from_bits(0);
}
if (web_local_2>=web_local_1) {
return number.subtract(web_local_2,number.multiply(number.add(web_local_0,web_local_1),f64_from_bits(4602678819172646912)));
}
let web_local_3:f64=number.divide(number.subtract(web_local_2,web_local_0),number.subtract(web_local_1,web_local_0));
return number.multiply(number.multiply(number.multiply(number.multiply(number.subtract(web_local_1,web_local_0),web_local_3),web_local_3),web_local_3),number.subtract(f64_from_bits(4607182418800017408),number.multiply(web_local_3,f64_from_bits(4602678819172646912))));
}
// cloud-field topOf
pub fn topOf(web_local_0:f64)->f64 {
return number.add(f64_from_bits(4598175219545276416),number.multiply(number.multiply(f64_from_bits(4604930618986332160),web_local_0),number.subtract(f64_from_bits(4608443426695681147),number.multiply(f64_from_bits(4598715651500560876),web_local_0))));
}
// cloud-field wrap
pub fn wrap(web_local_0:f64,web_local_1:f64)->f64 {
return number.remainder(number.add(number.remainder(web_local_0,web_local_1),web_local_1),web_local_1);
}
// cloud-detail angles
pub fn angles(web_local_0:f64,web_local_1:f64,web_local_2:f64)->List<f64> {
return [numeric.atan2(web_local_0,web_local_2),numeric.atan2(web_local_1,numeric.hypot_all([web_local_0,web_local_2]))];
}
// cloud-detail basis
record Shape_basis_0 {normal:List<f64>,right:List<f64>,up:List<f64>,}
pub fn basis(web_local_0:f64,web_local_1:f64)->Shape_basis_0 {
let web_local_2:f64=numeric.sin(web_local_0);
let web_local_3:f64=numeric.cos(web_local_0);
let web_local_4:f64=numeric.sin(web_local_1);
let web_local_5:f64=numeric.cos(web_local_1);
return Shape_basis_0{normal:[number.multiply(web_local_2,web_local_5),web_local_4,number.multiply(web_local_3,web_local_5)],right:[web_local_3,f64_from_bits(0),number.negate(web_local_2)],up:[number.multiply(number.negate(web_local_2),web_local_4),web_local_5,number.multiply(number.negate(web_local_3),web_local_4)]};
}
