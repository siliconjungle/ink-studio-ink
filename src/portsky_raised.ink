module StudioSkyRaised;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
// sky-environment mix
pub fn mix(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(web_local_0,number.multiply(number.subtract(web_local_1,web_local_0),web_local_2));
}
// sky-environment mod
pub fn mod(web_local_0:f64,web_local_1:f64)->f64 {
let web_local_2:f64=number.remainder(web_local_0,web_local_1);
return choose((web_local_2<f64_from_bits(0)),number.add(web_local_2,web_local_1),web_local_2);
}
// sky-environment airTransmission
record Shape_airTransmission_0 {contrast:f64,density:f64,}
pub fn airTransmission(web_local_0:Shape_airTransmission_0,web_local_1:f64)->f64 {
return number.add((web_local_0).contrast,number.multiply(number.subtract(f64_from_bits(4607182418800017408),(web_local_0).contrast),numeric.exp(number.multiply(number.negate((web_local_0).density),numeric.max(f64_from_bits(0),web_local_1)))));
}
// celestial-tracks direction
pub fn direction(web_local_0:f64,web_local_1:f64)->List<f64> {
return [number.multiply(numeric.sin(web_local_0),numeric.cos(web_local_1)),numeric.sin(web_local_1),number.multiply(numeric.cos(web_local_0),numeric.cos(web_local_1))];
}
// celestial-tracks smooth
pub fn smooth(web_local_0:f64)->f64 {
return number.multiply(number.multiply(web_local_0,web_local_0),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_0)));
}
// atmosphere-depth-bands envelope
pub fn envelope_aux_418_number(web_local_6:f64)->f64 {
return numeric.max(f64_from_bits(0),numeric.min(f64_from_bits(4607182418800017408),web_local_6));
}
pub fn envelope_aux_467_number(web_local_5:f64)->f64 {
let web_local_7:f64=envelope_aux_418_number(web_local_5);
return number.multiply(number.multiply(web_local_7,web_local_7),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_7)));
}
pub fn envelope(web_local_0:f64,web_local_1:List<f64>,web_local_2:List<f64>)->f64 {
let web_local_3:List<f64>=web_local_1;
let web_local_4:List<f64>=web_local_2;
return number.multiply(choose(number.truthy(vectors.atNumber(web_local_4,0)),envelope_aux_467_number(number.divide(number.subtract(web_local_0,vectors.atNumber(web_local_3,0)),vectors.atNumber(web_local_4,0))),f64_from_bits(4607182418800017408)),choose(number.truthy(vectors.atNumber(web_local_4,1)),envelope_aux_467_number(number.divide(number.subtract(vectors.atNumber(web_local_3,1),web_local_0),vectors.atNumber(web_local_4,1))),f64_from_bits(4607182418800017408)));
}
