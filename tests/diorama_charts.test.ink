module Studio.DioramaChartsTest;
import "std:json" as j;
import "../src/diorama_charts.ink" as c;
import "../src/portauthor_data_text.ink" as text;
import "../src/portauthor_document.ink" as d;
import "../src/rig.ink" as r;
import "../src/geometry_math.ink" as math;

fn read(s:String)->j.Json {return text.parse(s).fold(fn(v)=>v,fn(e)=>j.null());}
fn chart()->j.Json {return read("{\"origin\":[0,0,0],\"u\":[1,0,0],\"v\":[0,1,0]}");}
fn source(rows:List<j.Member>,names:List<String>)->j.Json {
    let spec=j.object([d.member("charts",j.object(rows)),d.member("masks",j.array(names.map(fn(k)=>j.text(k))))]);
    return j.object([d.member("surfaceState",spec)]);
}
fn one(a:j.Json)->j.Json {return source([d.member("front",a)],[]);}
fn up()->r.Point {return r.identity().z;}
fn near(x:f64,y:f64)->Bool {return math.abs(x-y)<1e-12f64;}
fn valid(s:c.Projector)->Bool {
    let p=r.point(0.25f64,0.75f64,0.035f64);
    let h=c.locate(s,p,r.point(0f64,0f64,0.5f64));
    let back=c.inspect(s,"front",r.point(0.25f64,0.75f64,3f64),r.scale(up(),-1f64));
    return h==Some(c.Hit{chart:"front",distance:0.035f64,facing:0.5f64,uv:[0.25f64,0.75f64]}) &&
        c.locate(s,r.point(0.25f64,0.75f64,0.03501f64),up())==None &&
        c.locate(s,p,r.point(0f64,0f64,0.4999f64))==None &&
        back==Some(c.Hit{chart:"front",distance:3f64,facing: -1f64,uv:[0.25f64,0.75f64]}) &&
        c.inspect(s,"missing",p,up())==None && c.inspect(s,"front",r.point(1.01f64,0f64,0f64),up())==None;
}
fn test_surface_chart_honors_inclusive_depth_and_facing_only_for_eligible_queries()->Bool {
    let made=c.surfaceChart(one(chart()));
    return made.fold(fn(s)=>valid(s),fn(e)=>false);
}
fn test_two_sided_chart_clamps_the_uv_margin_and_keeps_channel_metadata()->Bool {
    let raw=read("{\"twoSided\":true,\"padding\":[0.05,0.1],\"stamps\":[{\"channel\":\"normal\"},{\"channel\":\"outline\"}]}");
    let row=d.overlay(chart(),d.fields(raw));
    let made=c.surfaceChart(source([d.member("panel",row)],["m1","red_blue"]));
    let flags=c.Channels{maskNames:["m1","red_blue"],hasOpacity:false,hasNormal:true,hasInkControls:true};
    let p=r.point(-1e-6f64,1.000001f64,0f64);
    let n=r.scale(up(),-1f64);
    return made.fold(fn(s)=>s.channels==Some(flags) &&
        c.locate(s,p,n)==Some(c.Hit{chart:"panel",distance:0f64,facing: -1f64,uv:[0f64,1f64]}) &&
        c.locate(s,r.point(-1.0001e-6f64,0f64,0f64),n)==None &&
        c.chart(s,"panel").fold(fn(q)=>c.read(q,p,n)==Some([0f64,1f64]) && q.n==up(),fn(u)=>false),fn(e)=>false);
}
fn test_nearest_chart_prefers_numeric_key_order_then_authored_order_on_ties()->Bool {
    let farther=d.overlay(chart(),[d.member("origin",read("[0,0,0.03]"))]);
    let made=c.surfaceChart(source([d.member("near",farther),d.member("10",chart()),d.member("3",chart())],[]));
    return made.fold(fn(s)=>s.ids==["3","10","near"] &&
        c.locate(s,r.zero(),up()).fold(fn(h)=>h.chart=="3",fn(u)=>false) &&
        c.locate(s,r.point(0f64,0f64,0.02f64),up()).fold(fn(h)=>h.chart=="near",fn(u)=>false),fn(e)=>false);
}
fn posed()->j.Json {
    return read("{\"surfaceState\":{\"charts\":{\"main\":{\"origin\":[-0.3,-0.12,0],\"u\":[1.2,0.2,0],\"v\":[-0.1,0.9,0.04],\"depth\":0.08}}},\"at\":[0.44,0.57,-0.13],\"transform\":{\"translation\":[0.81,-0.2,0.3],\"rotation\":[0.32,0.45,0.08],\"scale\":1.23},\"restAffine\":{\"matrix\":[1,0.2,0,0.3,1,0.5,-0.2,0,-0.9],\"position\":[3,-2,1]}}");
}
fn test_skew_axes_with_uniform_then_reflected_affine_recover_uv_distance_and_facing()->Bool {
    let a=c.surfaceChart(posed());
    let p=r.point(3.6111486626305718f64,-1.3405652752039459f64,0.3624132758041896f64);
    let n=r.point(0.441054277135977f64,0.16539535392599136f64,-0.882108554271954f64);
    return a.fold(fn(s)=>s.channels==None && c.chart(s,"main")==None && c.locate(s,p,r.scale(n,-1f64))==None &&
        c.locate(s,p,n).fold(fn(h)=>h.chart=="main" && near(h.distance,0.032f64) && near(h.facing,0.7092389971138834f64) &&
            near(h.uv.at_or(0,0f64),0.15f64) && near(h.uv.at_or(1,0f64),0.72f64),fn(u)=>false) &&
        c.inspect(s,"main",p,r.scale(n,-1f64)).fold(fn(h)=>near(h.facing,-0.7092389971138834f64),fn(u)=>false),fn(e)=>false);
}
fn test_explicit_builder_axes_define_the_world_to_chart_conversion()->Bool {
    let row=d.overlay(one(chart()),[d.member("transform",j.object([]))]);
    let made=c.surfaceChartWith(row,fn(v)=>r.axes(r.identity().y,r.identity().z,r.identity().x));
    return made.fold(fn(s)=>c.locate(s,r.point(0f64,0.1f64,0.5f64),r.identity().x)==
        Some(c.Hit{chart:"front",distance:0f64,facing:1f64,uv:[0.1f64,0.5f64]}),fn(e)=>false);
}
fn test_invalid_masks_axes_depth_padding_and_unknown_fields_are_rejected()->Bool {
    let mask="Rest surface masks need up to 16 unique lowercase IDs";
    let rows=[d.member("x",chart())];
    let parallel=d.overlay(chart(),[d.member("v",read("[1,0.0000001,0]"))]);
    let chartError="Surface chart needs a finite origin, UV axes, positive depth and a facing cosine from 0 to 1";
    return c.surfaceChart(source([],[]))==Err("Expected one to 32 named rest surface charts") &&
        c.surfaceChart(source(rows,["a","a"]))==Err(mask) && c.surfaceChart(source(rows,["A"]))==Err(mask) &&
        c.surfaceChart(one(parallel))==Err("Surface chart UV axes must span a plane") &&
        c.surfaceChart(one(d.overlay(chart(),[d.member("depth",j.number("0"))])))==Err(chartError) &&
        c.surfaceChart(one(d.overlay(chart(),[d.member("padding",read("[0,0.5]"))])))==
            Err("Rest chart padding needs two normalized insets in [0, 0.5)") &&
        c.surfaceChart(one(d.overlay(chart(),[d.member("other",j.null())])))==Err("Invalid rest surface chart front");
}
