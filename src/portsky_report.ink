module StudioDioramaReport;
import "js_vectors.ink" as vectors;
import "js_math.ink" as numeric;
import "js_number.ink" as number;
record Shape_reportRow_0 {level:String,path:String,problem:String,hint:String,}
pub fn reportRow(web_local_0:Shape_reportRow_0)->String {
return string_concat(string_concat(string_concat(string_concat(choose(((web_local_0).level=="error"),"error    ","warning  "),(if ((web_local_0).path!="") {(web_local_0).path} else {"(the whole thing)"})),": "),(web_local_0).problem),choose(((web_local_0).hint!=""),string_concat("\n           ",(web_local_0).hint),""));
}
