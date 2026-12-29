module Studio.DioramaMarksTest;
import "../src/diorama_marks.ink" as marks;
import "../src/portauthor_data_text.ink" as parser;
import "std:json" as j;

fn read(s:String)->j.Json {return parser.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn test_sweep_pose_and_response_limits_include_four_but_reject_bad_opacity()->Bool {
    let ok=read("{\"poses\":[{\"point\":[1,2,3],\"pressure\":4}],\"brush\":{\"kind\":\"sphere\",\"radius\":1},\"pressureResponse\":{\"width\":[0,4]},\"step\":0.0001}");
    let bad=read("{\"poses\":[{}],\"pressureResponse\":{\"opacity\":[0,1.01]}}");
    let second=read("{\"poses\":[{\"point\":[0,0,0]},{\"point\":[0,0,0],\"extra\":0}]}");
    return marks.sweep(ok)=="" && marks.sweep(bad)=="Pressure response needs [at zero, at one] ranges for width (0–4) or opacity (0–1)" &&
        marks.sweep(second)=="Sweep pose 1 needs a finite point, optional quaternion and pressure from 0 to 4";
}
fn test_stroke_pressure_matches_world_or_surface_point_count()->Bool {
    let a=read("{\"kind\":\"stroke\",\"points\":[[0,1,2],[0,1,3]],\"pressure\":[1,0],\"taper\":[0.4,0.8]}");
    let b=read("{\"kind\":\"stroke\",\"points\":[[0,1,2]],\"pressure\":[1.1]}");
    let c=read("{\"kind\":\"stroke\",\"points\":[[0,1,2]],\"axis\":[0,0,0]}");
    return marks.drawing(a)=="" && marks.drawing(b)=="Pressure needs one value per point and taper needs two values, all from 0 to 1" &&
        marks.drawing(c)=="Stroke depth axis needs a nonzero 3D vector";
}
fn test_fill_axes_and_ruled_guide_need_distinct_directions()->Bool {
    let f=read("{\"kind\":\"fill\",\"rings\":[[[0,0],[0,1],[1,0]]],\"frame\":{\"v\":[2,0,0]}}");
    let g=read("{\"poses\":[{\"point\":[0,0,0]}],\"path\":\"ruled\"}");
    return marks.drawing(f)=="A drawing frame needs a finite origin and independent u and v axes" &&
        marks.sweep(g)=="A ruled stroke needs distinct first and last points";
}
