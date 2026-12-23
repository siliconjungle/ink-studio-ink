// Generated from puiwa-mouth-alignment by scripts/raising/portagents.mjs
module StudioAcousticMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
pub fn pause(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.multiply(web_local_0,f64_from_bits(4612586738352862003)),number.multiply(number.multiply(f64_from_bits(4597814931575086776),web_local_2),web_local_0));
}
pub fn vowel(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.add(number.multiply(f64_from_bits(4606281698874543309),number.subtract(f64_from_bits(4607182418800017408),web_local_0)),number.multiply(f64_from_bits(4603039107142836552),number.subtract(f64_from_bits(4607182418800017408),web_local_2))),number.multiply(f64_from_bits(4601778099247172813),web_local_1));
}
pub fn fricative(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.add(number.multiply(f64_from_bits(4604750475001237340),number.subtract(f64_from_bits(4607182418800017408),web_local_1)),number.multiply(f64_from_bits(4599075939470750515),web_local_2)),number.multiply(f64_from_bits(4601778099247172813),numeric.max(f64_from_bits(0),number.subtract(f64_from_bits(4597094355634707497),web_local_0))));
}
pub fn stop(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.multiply(number.multiply(f64_from_bits(4602949035150289142),web_local_2),web_local_0),number.multiply(f64_from_bits(4600156803381319434),numeric.max(f64_from_bits(0),number.subtract(web_local_0,f64_from_bits(4602678819172646912)))));
}
pub fn sonorant(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(number.add(number.multiply(f64_from_bits(4601778099247172813),number.subtract(f64_from_bits(4607182418800017408),web_local_2)),number.multiply(f64_from_bits(4599976659396224614),number.subtract(f64_from_bits(4607182418800017408),web_local_0))),number.multiply(f64_from_bits(4598355363530371236),web_local_1));
}
pub fn db(web_local_0:f64)->f64 {
return number.multiply(f64_from_bits(4626322717216342016),numeric.log10(numeric.max(f64_from_bits(4472406533629990549),web_local_0)));
}
pub fn deviation(web_local_0:f64,web_local_1:f64)->f64 {
return number.divide(number.subtract(web_local_0,web_local_1),number.add(web_local_1,f64_from_bits(4611686018427387904)));
}
pub fn cost(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64)->f64 {
return number.add(number.subtract(number.add(web_local_0,web_local_1),web_local_2),number.multiply(number.multiply(f64_from_bits(4608533498688228557),web_local_3),web_local_3));
}
pub fn threshold(web_local_0:f64,web_local_1:f64)->f64 {
return numeric.max(f64_from_bits(4554169646866313825),numeric.min(number.multiply(web_local_0,f64_from_bits(4592590756007337001)),number.multiply(web_local_1,f64_from_bits(4593311331947716280))));
}
pub fn hop(web_local_0:f64)->f64 {
return number.round(number.multiply(web_local_0,f64_from_bits(4576918229304087675)));
}
pub fn stride(web_local_0:f64)->f64 {
return numeric.max(f64_from_bits(4607182418800017408),floor(number.divide(web_local_0,f64_from_bits(4665518107723300864))));
}
pub fn center(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.round(number.divide(number.multiply(number.add(web_local_0,f64_from_bits(4602678819172646912)),web_local_1),web_local_2));
}
pub fn reach(web_local_0:f64,web_local_1:f64)->f64 {
return number.round(number.divide(number.multiply(f64_from_bits(4576918229304087675),web_local_0),web_local_1));
}
