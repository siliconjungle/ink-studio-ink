module StudioPortfieldPlane;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
pub fn add(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return [number.add(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.add(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1))];
}
pub fn mul(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return [number.subtract(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1))),number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,1)),number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,0)))];
}
pub fn scale(web_local_0:List<f64>,web_local_1:f64)->List<f64> {
return [number.multiply(vectors.atNumber(web_local_0,0),web_local_1),number.multiply(vectors.atNumber(web_local_0,1),web_local_1)];
}
pub fn conjugate(web_local_0:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_0,0),number.negate(vectors.atNumber(web_local_0,1))];
}
pub fn unit(web_local_0:f64)->List<f64> {
return [numeric.cos(web_local_0),numeric.sin(web_local_0)];
}
pub fn divide_aux_384_number_2_(web_local_3:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_3,0),number.negate(vectors.atNumber(web_local_3,1))];
}
pub fn divide_aux_265_number_2__number_2_(web_local_4:List<f64>,web_local_5:List<f64>)->List<f64> {
return [number.subtract(number.multiply(vectors.atNumber(web_local_4,0),vectors.atNumber(web_local_5,0)),number.multiply(vectors.atNumber(web_local_4,1),vectors.atNumber(web_local_5,1))),number.add(number.multiply(vectors.atNumber(web_local_4,0),vectors.atNumber(web_local_5,1)),number.multiply(vectors.atNumber(web_local_4,1),vectors.atNumber(web_local_5,0)))];
}
pub fn divide_aux_333_number_2__number(web_local_6:List<f64>,web_local_7:f64)->List<f64> {
return [number.multiply(vectors.atNumber(web_local_6,0),web_local_7),number.multiply(vectors.atNumber(web_local_6,1),web_local_7)];
}
pub fn divide(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
let web_local_2:List<f64>=web_local_1;
return divide_aux_333_number_2__number(divide_aux_265_number_2__number_2_(web_local_0,divide_aux_384_number_2_(web_local_1)),number.divide(f64_from_bits(4607182418800017408),number.add(number.multiply(vectors.atNumber(web_local_2,0),vectors.atNumber(web_local_2,0)),number.multiply(vectors.atNumber(web_local_2,1),vectors.atNumber(web_local_2,1)))));
}
pub fn denominator_aux_384_number_2_(web_local_2:List<f64>)->List<f64> {
return [vectors.atNumber(web_local_2,0),number.negate(vectors.atNumber(web_local_2,1))];
}
pub fn denominator_aux_265_number_2__number_2_(web_local_3:List<f64>,web_local_4:List<f64>)->List<f64> {
return [number.subtract(number.multiply(vectors.atNumber(web_local_3,0),vectors.atNumber(web_local_4,0)),number.multiply(vectors.atNumber(web_local_3,1),vectors.atNumber(web_local_4,1))),number.add(number.multiply(vectors.atNumber(web_local_3,0),vectors.atNumber(web_local_4,1)),number.multiply(vectors.atNumber(web_local_3,1),vectors.atNumber(web_local_4,0)))];
}
pub fn denominator_aux_215_number_2__number_2_(web_local_5:List<f64>,web_local_6:List<f64>)->List<f64> {
return [number.add(vectors.atNumber(web_local_5,0),vectors.atNumber(web_local_6,0)),number.add(vectors.atNumber(web_local_5,1),vectors.atNumber(web_local_6,1))];
}
pub fn denominator(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return denominator_aux_215_number_2__number_2_([f64_from_bits(4607182418800017408),f64_from_bits(0)],denominator_aux_265_number_2__number_2_(denominator_aux_384_number_2_(web_local_0),web_local_1));
}
pub fn sub(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return [number.subtract(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.subtract(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,1))];
}
pub fn cross(web_local_0:List<f64>,web_local_1:List<f64>)->f64 {
return number.subtract(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,1)),number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,0)));
}
pub fn mix(web_local_0:List<f64>,web_local_1:List<f64>,web_local_2:f64)->List<f64> {
return [number.add(vectors.atNumber(web_local_0,0),number.multiply(number.subtract(vectors.atNumber(web_local_1,0),vectors.atNumber(web_local_0,0)),web_local_2)),number.add(vectors.atNumber(web_local_0,1),number.multiply(number.subtract(vectors.atNumber(web_local_1,1),vectors.atNumber(web_local_0,1)),web_local_2))];
}
