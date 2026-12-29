module Studio.GeometryRoutesSplineTests;
import "../src/geometry_routes_spline.ink" as t;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,z:f64)->v.Point {return v.point(x,0f64,z);}
fn raw()->r.Route {
    return r.polyline([q(-2f64,0f64),q(-1f64,0f64),q(-1f64,1f64),q(2f64,1f64)],r.upward());
}
fn options()->t.Options {return t.Options{..t.defaults(),radius:0.7f64,spacing:0.035f64};}
fn mask(pt:v.Point,offset:f64)->t.Surface {
    return t.Surface{..t.open(),keepOut:pt.x< -1f64-offset && pt.z>offset};
}
fn path(value:Result<t.ResultPath,String>)->t.ResultPath {
    let invalid=t.ResultPath{status:"error",work:t.Work{tests:0,rounded:0,retained:0},route:None,quadratics:[]};
    return value.fold(fn(q0)=>q0,fn(err)=>invalid);
}
fn route(path0:t.ResultPath)->r.Route {return path0.route.fold(fn(a)=>a,fn(e)=>r.invalid(1));}
fn safe(curve:r.Route)->Bool {
    var ok:Bool=true;
    for i in 0..301 {
        let pt=r.sample(curve,f64_from_u32(i)/300f64).point;
        ok=ok && !mask(pt,0f64).keepOut;
    }
    return ok;
}
fn test_keep_corner()->Bool {
    let value=t.spline(raw(),options(),fn(pt)=>mask(pt,0f64));
    let result=path(value);
    let fitted=route(result);
    let expected=t.Control{lead:q(-1f64,0.55f64),corner:q(-1f64,1f64),tail:q(-0.30000000000000004f64,1f64)};
    return result.work.retained==1 && result.work.rounded==1 && result.status=="ok" && result.work.tests==475 &&
        result.quadratics==[expected] && length(fitted.vertices)==37 && m.abs(fitted.length-4.791974609579338f64)<1e-12f64 &&
        r.sample(fitted,0f64).point==q(-2f64,0f64) && r.sample(fitted,1f64).point==q(2f64,1f64) && safe(fitted);
}
fn singleTrial()->t.ResultPath {
    return path(t.spline(raw(),t.Options{..options(),attempts:1},fn(pt)=>mask(pt,0.02f64)));
}
fn test_retry_radius()->Bool {
    let result=path(t.spline(raw(),options(),fn(pt)=>mask(pt,0.02f64)));
    let once=singleTrial();
    let expected=t.Control{lead:q(-1.04375f64,0f64),corner:q(-1f64,0f64),tail:q(-1f64,0.04375f64)};
    return result.work==t.Work{tests:526,rounded:2,retained:0} && result.quadratics.take(1)==[expected] &&
        length(route(result).vertices)==40 && m.abs(route(result).length-4.774672358190543f64)<1e-12f64 &&
        once.work==t.Work{tests:476,rounded:1,retained:1} && length(route(once).vertices)==37;
}
fn test_straight_and_reverse()->Bool {
    let points=[v.zero(),q(1f64,0f64),q(2f64,0f64),q(1f64,0f64)];
    let result=path(t.spline(r.polyline(points,r.upward()),t.defaults(),fn(pt)=>t.open()));
    return result.status=="ok" && result.work==t.Work{tests:66,rounded:0,retained:2} &&
        result.quadratics==[] && route(result).vertices==points;
}
fn test_clearance()->Bool {
    let blocked=path(t.spline(raw(),t.defaults(),fn(pt)=>t.Surface{..t.open(),clearance: -1f64}));
    return blocked.status=="blocked" && blocked.route==None && blocked.work.tests==1 && blocked.quadratics==[];
}
fn test_height()->Bool {
    let spec=t.Options{..t.defaults(),maxDeviation:0.05f64};
    let blocked=path(t.spline(raw(),spec,fn(pt)=>t.Surface{..t.open(),ground:Some(if pt.x<0f64 {0.1f64} else {0f64})}));
    return blocked.status=="blocked" && blocked.route==None && blocked.work.tests==1;
}
fn test_slope()->Bool {
    let post=r.polyline([v.zero(),v.point(0f64,2f64,0f64)],r.upward());
    let blocked=path(t.spline(post,t.Options{..t.defaults(),maxSlope:1f64},fn(pt)=>t.open()));
    return blocked.status=="blocked" && blocked.work.tests==0 && blocked.route==None;
}
fn bad(o:t.Options)->Bool {return t.spline(raw(),o,fn(pt)=>t.open()).fold(fn(x)=>false,fn(err)=>true);}
fn test_budget()->Bool {
    let o=t.defaults();
    let budget=path(t.spline(raw(),t.Options{..o,maxTests:5},fn(pt)=>t.open()));
    return budget.status=="budget" && budget.work.tests==5 && budget.route==None &&
        bad(t.Options{..o,maxTests:0}) && bad(t.Options{..o,attempts:33}) && bad(t.Options{..o,radius:0f64}) &&
        bad(t.Options{..o,maxDeviation:js.nan()}) && bad(t.Options{..o,spacing:1e-9f64});
}
