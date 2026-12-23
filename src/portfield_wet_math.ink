module StudioPortfieldWetMath;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
pub fn center(web_local_0:f64,web_local_1:f64,web_local_2:List<f64>,web_local_3:f64,web_local_4:f64)->List<f64> {
return [number.add(vectors.atNumber(web_local_2,0),number.multiply(number.add(web_local_0,f64_from_bits(4602678819172646912)),web_local_3)),number.add(vectors.atNumber(web_local_2,2),number.multiply(number.add(web_local_1,f64_from_bits(4602678819172646912)),web_local_4))];
}
pub fn edge(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:f64,web_local_4:f64,web_local_5:List<f64>,web_local_6:List<f64>,web_local_7:f64,web_local_8:f64)->List<List<f64>> {
return [[numeric.min(vectors.atNumber(web_local_6,0),number.add(vectors.atNumber(web_local_5,0),number.multiply(web_local_0,web_local_7))),web_local_4,numeric.min(vectors.atNumber(web_local_6,1),number.add(vectors.atNumber(web_local_5,1),number.multiply(web_local_1,web_local_8)))],[numeric.min(vectors.atNumber(web_local_6,0),number.add(vectors.atNumber(web_local_5,0),number.multiply(web_local_2,web_local_7))),web_local_4,numeric.min(vectors.atNumber(web_local_6,1),number.add(vectors.atNumber(web_local_5,1),number.multiply(web_local_3,web_local_8)))]];
}
