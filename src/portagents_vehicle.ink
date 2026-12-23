// Generated from pu88-character-controllers by scripts/raising/portagents.mjs
module StudioVehicle;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
record Shape_dynamics_0 {speed:f64,reverseSpeed:f64,braking:f64,acceleration:f64,turnRate:f64,}
record Shape_dynamics_1 {next:f64,cos:f64,sin:f64,}
pub fn dynamics_aux_12_number_number_number(web_local_9:f64,web_local_10:f64,web_local_11:f64)->f64 {
return numeric.max(web_local_10,numeric.min(web_local_11,web_local_9));
}
pub fn dynamics(web_local_0:f64,web_local_1:f64,web_local_2:f64,web_local_3:Shape_dynamics_0,web_local_4:f64,web_local_5:f64)->Shape_dynamics_1 {
let web_local_6:f64=number.multiply(web_local_1,choose((web_local_1<f64_from_bits(0)),(web_local_3).reverseSpeed,(web_local_3).speed));
let web_local_7:Bool=(((web_local_1==f64_from_bits(0))||(number.multiply(web_local_0,web_local_6)<f64_from_bits(0)))||(numeric.abs(web_local_6)<numeric.abs(web_local_0)));
let web_local_8:f64=number.multiply(number.multiply(choose(web_local_7,(web_local_3).braking,(web_local_3).acceleration),web_local_4),web_local_5);
let web_local_12:f64=number.add(web_local_0,dynamics_aux_12_number_number_number(number.subtract(web_local_6,web_local_0),number.negate(web_local_8),web_local_8));
let web_local_13:f64=number.multiply(number.multiply(number.multiply(web_local_2,(web_local_3).turnRate),web_local_5),dynamics_aux_12_number_number_number(number.divide(web_local_12,numeric.max(f64_from_bits(4576918229304087675),number.multiply((web_local_3).speed,f64_from_bits(4599075939470750515)))),number.negate(f64_from_bits(4607182418800017408)),f64_from_bits(4607182418800017408)));
let web_local_14:f64=numeric.cos(web_local_13);
let web_local_15:f64=numeric.sin(web_local_13);
return Shape_dynamics_1{next:web_local_12,cos:web_local_14,sin:web_local_15};
}
