module Studio.DioramaPlanTest;
import "../src/diorama_plan.ink" as plan;
import "../src/portauthor_data_text.ink" as parser;
import "../src/geometry_math.ink" as geom;
import "../src/rig.ink" as r;
import "std:json" as j;
fn read(s:String)->j.Json {return parser.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn blank()->plan.Measurement {return plan.Measurement{id:"",method:"",bounds:None};}
fn test_bounds_follow_scene_order_and_omit_cuts_held_missing_and_duplicate_ids()->Bool {
    let doc=read("{\"id\":\"bounds\",\"solids\":[{\"kind\":\"ball\",\"r\":1,\"at\":[0,1,2],\"id\":\"ghost\",\"ghost\":true},{\"kind\":\"ball\",\"r\":1,\"at\":[0,1,2],\"id\":\"hold\",\"hold\":true},{\"kind\":\"box\",\"half\":[1,2,3],\"at\":[0,0,0],\"id\":\"cut\",\"carve\":true},{\"kind\":\"ground\",\"id\":\"floor\"}]}");
    let rows=plan.solidBounds(doc,["floor","ghost","hold","cut","missing","ghost"]).fold(fn(v)=>v,fn(e)=>[]);
    let first=rows.at_or(0,blank());
    return rows.map(fn(b)=>b.id)==["ghost","floor"] && first.method=="shape-envelope" &&
        first.bounds.fold(fn(b)=>b.min==r.point(-1f64,0f64,1f64)&&b.max==r.point(1f64,2f64,3f64),fn(u)=>false) &&
        rows.at_or(1,blank())==plan.Measurement{id:"floor",method:"unbounded",bounds:None};
}
fn test_bounds_transform_the_box_twice_and_freeze_noise_in_affine_space()->Bool {
    let doc=read("{\"id\":\"bounds\",\"solids\":[{\"kind\":\"box\",\"at\":[0.2,0,0],\"half\":[0.5,1,2],\"turn\":[0.3,0.04,0.7],\"id\":\"posed\",\"bump\":[0.12,1],\"transform\":{\"rotation\":[-0.4,0.3,0.1],\"translation\":[2,1,0.5],\"scale\":1.4},\"restAffine\":{\"matrix\":[2,0.2,0,0.3,1,0,0,0,-1],\"position\":[1,2,3]}}]}");
    let row=plan.solidBounds(doc,["posed"]).fold(fn(v)=>v.at_or(0,blank()),fn(e)=>blank());
    let lo=r.point(-1.9015153452826334f64,-0.06801151461840282f64,-1.5342491288066924f64);
    let hi=r.point(13.101515345282634f64,7.3880115146184036f64,6.534249128806692f64);
    return row.method=="shape-envelope" && row.bounds.fold(fn(b)=>geom.dist(b.min,lo)<1e-12f64&&geom.dist(b.max,hi)<1e-12f64,fn(u)=>false);
}
fn test_blend_and_bump_widen_tight_geometry_while_torus_uses_radius()->Bool {
    let doc=read("{\"id\":\"bounds\",\"groups\":{\"mud\":{\"blend\":0.25}},\"solids\":[{\"kind\":\"torus\",\"at\":[0,1,2],\"R\":1,\"r\":0.5,\"id\":\"rim\"},{\"kind\":\"ball\",\"r\":1,\"at\":[0,1,2],\"group\":\"mud\",\"id\":\"wet\",\"bump\":[0.08,1.2]}]}");
    let rows=plan.solidBounds(doc,["wet","rim"]).fold(fn(v)=>v,fn(e)=>[]);
    let wet=rows.at_or(1,blank());
    return rows.map(fn(v)=>v.method)==["radius-envelope","shape-envelope"] &&
        rows.at_or(0,blank()).bounds.fold(fn(b)=>b.min==r.point(-1.5f64,-0.5f64,0.5f64),fn(u)=>false) &&
        wet.bounds.fold(fn(b)=>geom.dist(b.max,r.point(1.33f64,2.33f64,3.33f64))<1e-12f64,fn(u)=>false);
}
fn test_bounds_check_every_solid_including_unrequested_invalid_clip()->Bool {
    let doc=read("{\"id\":\"bounds\",\"solids\":[{\"kind\":\"ball\",\"r\":1,\"at\":[0,0,0],\"id\":\"good\"},{\"kind\":\"ground\",\"modifiers\":[{\"id\":\"top\",\"kind\":\"clip-plane\",\"at\":[0,0,0],\"normal\":[0,1,0]}]}]}");
    return plan.solidBounds(doc,["good"])==Err("A guide clip needs a bounded operand");
}
fn valid(planData:plan.Scene)->Bool {
    let s=planData.roots.at_or(0,plan.blank());
    let item=plan.command(planData,s.root);
    let left=plan.command(planData,0);
    let inner=plan.find(planData,"tool");
    let phases:List<Option<f64>>=[Some(1f64),None,Some(2f64)];
    return item.options.group==5 && item.options.res==0.11f64 && item.body.bump==None && left.body.bump!=None &&
        s.stages.map(fn(stage)=>stage.id)==["join","skin"] && s.phases==phases && inner.fold(fn(t)=>t.root==1,fn(u)=>false) &&
        plan.find(planData,"disabled")==None && planData.seed==4294967295;
}
fn test_retained_stages_keep_operand_order_phase_slots_and_outer_resolution()->Bool {
    let doc=read("{\"id\":\"shape\",\"seed\":-1,\"solids\":[{\"kind\":\"ball\",\"at\":[0.2,0,0],\"r\":2,\"id\":\"ball\",\"res\":0.11,\"bump\":[0.08,1.1],\"modifiers\":[{\"kind\":\"mask\",\"mode\":\"keep\",\"id\":\"off\",\"enabled\":false,\"shape\":{\"kind\":\"rock\",\"at\":[1,0,0],\"r\":1,\"id\":\"disabled\"}},{\"kind\":\"join\",\"id\":\"join\",\"how\":\"union\",\"shape\":{\"kind\":\"rock\",\"at\":[1.2,0,0.4],\"r\":0.5,\"id\":\"tool\"}},{\"kind\":\"shell\",\"id\":\"skin\",\"t\":0.2}]}]}");
    return plan.prepare(doc).fold(fn(p)=>valid(p),fn(e)=>false);
}
