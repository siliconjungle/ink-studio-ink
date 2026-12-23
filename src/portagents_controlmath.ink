// Generated from puh8-model-changes by scripts/raising/portagents.mjs
module StudioControlMath;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
record Shape_valueAt_0 {sample:f64,end:f64,from:f64,value:f64,curve:String,}
pub fn valueAt(web_local_0:Shape_valueAt_0,web_local_1:f64)->f64 {
if (web_local_1>=(web_local_0).end) {
return (web_local_0).value;
}
let web_local_2:f64=number.divide(number.subtract(web_local_1,(web_local_0).sample),number.subtract((web_local_0).end,(web_local_0).sample));
let web_local_3:f64=choose(((web_local_0).curve=="smoothstep"),number.multiply(number.multiply(web_local_2,web_local_2),number.subtract(f64_from_bits(4613937818241073152),number.multiply(f64_from_bits(4611686018427387904),web_local_2))),web_local_2);
return number.add(number.multiply(number.subtract(f64_from_bits(4607182418800017408),web_local_3),(web_local_0).from),number.multiply(web_local_3,(web_local_0).value));
}
record Shape_blend_0 {sample:f64,}
pub fn blend(web_local_0:f64,web_local_1:f64,web_local_2:Shape_blend_0,web_local_3:f64,web_local_4:f64,web_local_5:f64)->f64 {
let web_local_6:f64=number.divide(number.subtract(number.add(web_local_0,web_local_1),(web_local_2).sample),web_local_3);
return number.add(number.multiply(number.subtract(f64_from_bits(4607182418800017408),web_local_6),web_local_4),number.multiply(web_local_6,web_local_5));
}
