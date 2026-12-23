module StudioPortfieldAffine;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
pub fn multiply(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return [number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_1,1))),number.add(number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,3),vectors.atNumber(web_local_1,1))),number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,2)),number.multiply(vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_1,3))),number.add(number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,2)),number.multiply(vectors.atNumber(web_local_0,3),vectors.atNumber(web_local_1,3))),number.add(number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,4)),number.multiply(vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_1,5))),vectors.atNumber(web_local_0,4)),number.add(number.add(number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,4)),number.multiply(vectors.atNumber(web_local_0,3),vectors.atNumber(web_local_1,5))),vectors.atNumber(web_local_0,5))];
}
pub fn point(web_local_0:List<f64>,web_local_1:List<f64>)->List<f64> {
return [number.add(number.add(number.multiply(vectors.atNumber(web_local_0,0),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,2),vectors.atNumber(web_local_1,1))),vectors.atNumber(web_local_0,4)),number.add(number.add(number.multiply(vectors.atNumber(web_local_0,1),vectors.atNumber(web_local_1,0)),number.multiply(vectors.atNumber(web_local_0,3),vectors.atNumber(web_local_1,1))),vectors.atNumber(web_local_0,5))];
}
record Shape_crossing_0 {x:f64,direction:f64,dx:f64,dy:f64,y:f64,}
pub fn crossing(web_local_0:Shape_crossing_0,web_local_1:f64)->List<f64> {
return [number.add((web_local_0).x,number.multiply(number.divide(number.subtract(web_local_1,(web_local_0).y),(web_local_0).dy),(web_local_0).dx)),(web_local_0).direction];
}
