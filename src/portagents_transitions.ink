// Generated from pu9-world-interactions by scripts/raising/portagents.mjs
module StudioAgentTransitions;
import "js_number.ink" as number;
import "js_math.ink" as numeric;
record Shape_hit_0 {remaining:f64,}
record Shape_hit_1 {remaining:f64,changed:Bool,broken:Bool,}
pub fn hit(web_local_0:Shape_hit_0,web_local_1:f64)->Shape_hit_1 {
let web_local_2:f64=numeric.max(f64_from_bits(0),number.subtract((web_local_0).remaining,web_local_1));
return Shape_hit_1{remaining:web_local_2,changed:(web_local_2!=(web_local_0).remaining),broken:(web_local_2==f64_from_bits(0))};
}
record Shape_press_0 {active:Bool,}
record Shape_press_1 {active:Bool,timed:Bool,}
pub fn press(web_local_0:Shape_press_0,web_local_1:f64)->Shape_press_1 {
let web_local_2:Bool=((web_local_1>f64_from_bits(0))||!((web_local_0).active));
return Shape_press_1{active:web_local_2,timed:(web_local_1>f64_from_bits(0))};
}
