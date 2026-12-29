module Studio.DioramaTraceTest;
import "../src/diorama_trace.ink" as trace;
import "../src/portauthor_data_text.ink" as parser;
import "../src/portauthor_document.ink" as doc;
import "../src/rig.ink" as r;
import "../src/js_math.ink" as math;
import "std:json" as j;

fn read(s:String)->j.Json {return parser.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn near(x:f64,y:f64)->Bool {return math.abs(x-y)<1e-11f64;}
fn joined()->j.Json {
    return read("{\"id\":\"c\",\"solids\":[{\"id\":\"body\",\"kind\":\"ball\",\"at\":[1,0,0],\"r\":1,\"mat\":\"stone\",\"transform\":{\"translation\":[4,0,0]},\"sockets\":{\"tip\":{\"p\":[2,0,0]}},\"modifiers\":[{\"kind\":\"join\",\"id\":\"lug\",\"shape\":{\"kind\":\"ball\",\"r\":0.5,\"at\":[0,0,0],\"transform\":{\"translation\":[-2,0,0]},\"mat\":\"metal\"},\"how\":\"union\"}]}]}");
}
fn sample(t:trace.Trace)->Bool {
    let a=r.point(-2f64,0f64,0f64);
    let b=r.point(1f64,0f64,0f64);
    let n=r.identity().x;
    return trace.distance(t,t.output,a)== -0.5f64 && trace.distance(t,t.output,b)== -1f64 &&
        trace.distance(t,t.output,r.point(5f64,0f64,0f64))==3f64 && trace.materialAt(t,a,n).role=="metal" &&
        trace.materialAt(t,b,n).role=="stone" && doc.get(t.sockets,"tip")==read("{\"p\":[2,0,0]}");
}
fn test_trace_omits_only_the_outer_pose_and_keeps_operand_materials_and_sockets()->Bool {
    return trace.sculptRestTrace(joined(),"body",true).fold(fn(t)=>sample(t),fn(e)=>false);
}
fn snapshots(t:trace.Trace)->Bool {
    let p=r.point(-2f64,0f64,0f64);
    return trace.stage(t,"lug").fold(fn(v)=>trace.distance(t,v.before,p)==2f64&&trace.distance(t,v.after,p)== -0.5f64&&
        v.operand.fold(fn(q)=>trace.distance(t,q,p)== -0.5f64,fn(u)=>false)&&
        v.tool.fold(fn(b)=>b.max==r.point(-1.5f64,0.5f64,0.5f64),fn(u)=>false),fn(u)=>false)&&trace.stage(t,"unknown")==None;
}
fn test_stage_exposes_original_and_modified_fields_with_transformed_tool_bounds()->Bool {
    return trace.sculptRestTrace(joined(),"body",true).fold(fn(t)=>snapshots(t),fn(e)=>false);
}
fn test_a_guide_after_a_mask_retains_the_original_clip_spacing()->Bool {
    let a=read("{\"id\":\"shape\",\"seed\":41,\"groups\":{\"mud\":{\"blend\":0.25}},\"solids\":[{\"kind\":\"ball\",\"at\":[0,1,2],\"r\":1,\"id\":\"cut\",\"res\":0.11,\"modifiers\":[{\"id\":\"op0\",\"kind\":\"mask\",\"mode\":\"cut\",\"shape\":{\"kind\":\"ball\",\"at\":[0.3,-0.5,0.1],\"r\":0.5}},{\"id\":\"op1\",\"kind\":\"clip-plane\",\"at\":[0,1,2],\"normal\":[0.5,0.8,0]}]}]}");
    let t=trace.sculptRestTrace(a,"cut",false);
    let p=r.point(0.1f64,-0.2f64,0.3f64);
    return t.fold(fn(v)=>near(trace.distance(v,v.output,p),1.0832666655999659f64)&&v.memberBumpPhases==None&&
        trace.stage(v,"op1").fold(fn(s)=>s.operand==None&&s.tool==None,fn(u)=>false),fn(e)=>false);
}
fn test_nested_deformed_operands_do_not_overwrite_each_others_coordinates()->Bool {
    let a=read("{\"id\":\"shape\",\"solids\":[{\"kind\":\"join\",\"id\":\"nested\",\"how\":\"cutChamfer\",\"a\":{\"kind\":\"warp\",\"of\":{\"kind\":\"ball\",\"at\":[0.3,-0.5,0.1],\"r\":0.5},\"bend\":-0.3,\"transform\":{\"rotation\":[-0.4,0.3,0.1],\"translation\":[2,1,0.5],\"scale\":1.4},\"restAffine\":{\"matrix\":[2,0.2,0,0.3,1,0,0,0,-1],\"position\":[1,2,3]}},\"b\":{\"kind\":\"fold\",\"of\":{\"kind\":\"box\",\"at\":[0.2,0,0],\"half\":[0.5,1,2],\"turn\":[0.3,0.04,0.7]},\"repeat\":[1,-2,3],\"count\":[2,3,1]}}]}");
    let t=trace.sculptRestTrace(a,"nested",true);
    return t.fold(fn(v)=>near(trace.distance(v,v.output,r.zero()),2.610925658628504f64)&&
        near(trace.distance(v,v.output,r.point(0.1f64,-0.2f64,0.3f64)),2.630602426458888f64),fn(e)=>false);
}
fn test_missing_solid_fails_instead_of_tracing_an_unrelated_root()->Bool {
    let missing=trace.sculptRestTrace(joined(),"tip",false);
    return missing.fold(fn(v)=>"",fn(e)=>e)=="The resolved scene is missing the sculpt solid tip";
}

// The source editor generated these complementary masks for the original
// plane split. Each side keeps the unsplit sphere's first noise phase.
fn bumped(id:String,mode:String)->j.Json {
    let row=read("{\"id\":\"case\",\"kind\":\"ball\",\"at\":[0,0,0],\"r\":1,\"bump\":[0.18,4],\"mat\":\"stone\"}");
    if mode=="" {return row;}
    let op=read("{\"id\":\"interface\",\"kind\":\"mask\",\"shape\":{\"kind\":\"box\",\"at\":[1.5999999999999996,0,0],\"half\":[1.4799999999999998,1.4799999999999998,1.4799999999999998],\"turn\":[1.5707963267948966,0,0]},\"cutSurface\":{\"material\":{\"role\":\"bone\",\"materialId\":\"cut-core\"}}}");
    let stack=j.array([doc.overlay(op,[doc.member("mode",j.text(mode))])]);
    return doc.overlay(row,[doc.member("id",j.text(id)),doc.member("bumpPhase",j.number("1")),doc.member("modifiers",stack)]);
}
fn scene(rows:List<j.Json>)->j.Json {
    return j.object([doc.member("id",j.text("bumped-split")),doc.member("solids",j.array(rows))]);
}
fn maxDeviation(before:trace.Trace,left:trace.Trace,right:trace.Trace)->f64 {
    var worst:f64=0f64;
    for x in [-0.32f64,0.12f64,0.38f64] {
        for i in 0..20 {
            let point=r.point(x,(f64_from_u32(i)-10f64)/9f64,0.2f64);
            let source=trace.distance(before,before.output,point);
            let a=trace.distance(left,left.output,point);
            let b=trace.distance(right,right.output,point);
            worst=r.max(worst,math.abs(a-r.max(source,x-0.12f64)));
            worst=r.max(worst,math.abs(b-r.max(source,0.12f64-x)));
        }
    }
    return worst;
}
fn deviation(base:Result<trace.Trace,String>)->Result<f64,String> {
    let snapshot=scene([bumped("case","cut"),bumped("tip","keep")]);
    let before=base?;
    let left=trace.sculptRestTrace(snapshot,"case",false)?;
    let right=trace.inspect(left.program,"tip",false)?;
    return Ok(maxDeviation(before,left,right));
}
fn test_noise_phase_preserves_both_sides_of_the_shared_plane_for_sixty_points()->Bool {
    let before=trace.sculptRestTrace(scene([bumped("case","")]),"case",false);
    let worst=deviation(before).fold(fn(n)=>n,fn(e)=>1e9f64);
    return worst<1e-8f64;
}
