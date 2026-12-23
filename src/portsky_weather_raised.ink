module StudioWeatherRaised;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
// wind-field
pub fn clamp(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return numeric.max(web_local_1,numeric.min(web_local_2,web_local_0));
}
// wind-field
pub fn smooth(web_local_0:f64)->f64 {
return number.multiply(number.multiply(web_local_0,web_local_0),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_0)));
}
// weather-front
pub fn mix(web_local_0:f64,web_local_1:f64,web_local_2:f64)->f64 {
return number.add(web_local_0,number.multiply(number.subtract(web_local_1,web_local_0),web_local_2));
}
// airflow.frame
record Shape_flex_0 {velocity:List<f64>,flex:List<f64>,}
pub fn flex(web_local_0:List<f64>)->Shape_flex_0 {
let web_local_1:List<f64>=web_local_0;
let web_local_2:f64=number.divide(f64_from_bits(4607182418800017408),number.add(f64_from_bits(4607182418800017408),numeric.hypot_all([vectors.atNumber(web_local_1,0),vectors.atNumber(web_local_1,1)])));
return Shape_flex_0{velocity:[vectors.atNumber(web_local_1,0),vectors.atNumber(web_local_1,1)],flex:[number.multiply(vectors.atNumber(web_local_1,0),web_local_2),number.multiply(vectors.atNumber(web_local_1,1),web_local_2)]};
}
