module Studio.GeometryRoutesDomainTests;
import "../src/geometry_routes_visibility.ink" as t;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_routes_hull.ink" as h;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn box(a:f64,b:f64,c:f64,d:f64)->List<p.UV> {return [q(a,c),q(b,c),q(b,d),q(a,d)];}
fn unwrap(result:Result<t.Outcome,String>)->t.Outcome {
    return result.fold(fn(x)=>x,fn(e)=>t.Outcome{status:"invalid",route:r.invalid(1),work:s.zero(),links:[]});
}
fn issue(result:Result<t.Outcome,String>)->String {return result.fold(fn(x)=>"",fn(e)=>e);}
fn work(pairs:u32,tests:u32)->s.Work {return s.Work{pairs:pairs,tests:tests};}

fn start()->v.Point {return v.point(-2f64,0.3f64,0f64);}
fn end()->v.Point {return v.point(0f64,0.7f64,2f64);}
fn controls()->s.Domain {return s.Domain{spacing:0.055f64,minClearance:0.2f64};}
fn opts()->s.Options {return s.Options{..s.defaults(),waypoints:[q(0f64,0f64),q(-1.6f64,1.6f64)]};}
fn clearance(x:f64,z:f64)->f64 {
    let a=js.hypot(x-js.max(-2f64,js.min(x,0f64)),z);
    let b=js.hypot(x,z-js.max(0f64,js.min(z,2f64)));
    return 0.52f64-js.min(a,b);
}
fn erased(x:f64,z:f64)->f64 {return js.min(clearance(x,z),js.hypot(x,z)-0.24f64);}
fn test_waypoint()->Bool {
    let found=unwrap(t.visibilityIn(start(),end(),[],opts(),controls(),fn(x,z)=>clearance(x,z)));
    let gone=unwrap(t.visibilityIn(start(),end(),[],opts(),controls(),fn(x,z)=>erased(x,z)));
    return found.route.vertices==[start(),v.point(0f64,0.5f64,0f64),end()] && found.work==work(6,94) &&
        gone.status=="unreachable" && gone.work==work(4,22);
}
fn tunnelOptions()->s.Options {
    let tunnel=s.Link{..s.link(plan.vec(start()),plan.vec(end()),[0]),via:[q(0f64,0f64)]};
    return s.Options{..s.defaults(),links:[tunnel]};
}
fn test_private_bends()->Bool {
    let wall=box(-0.75f64,0.75f64,-0.75f64,0.75f64);
    let options=tunnelOptions();
    let found=unwrap(t.visibilityIn(start(),end(),[wall],options,controls(),fn(x,z)=>clearance(x,z)));
    let gone=unwrap(t.visibilityIn(start(),end(),[wall],options,controls(),fn(x,z)=>erased(x,z)));
    return found.links==[s.Crossing{link:0,from:0,to:2}] && found.work==work(21,191) &&
        gone.status=="unreachable" && gone.work==work(15,104);
}
fn test_pin_and_budget()->Bool {
    let small=s.Options{..opts(),maxTests:2};
    let limited=unwrap(t.visibilityIn(start(),end(),[],small,controls(),fn(x,z)=>clearance(x,z)));
    let a=r.horizontal(-3f64,0f64);
    let blocked=unwrap(t.visibilityIn(a,end(),[],opts(),controls(),fn(x,z)=>clearance(x,z)));
    let rise=unwrap(t.visibilityIn(v.zero(),r.upward(),[],s.defaults(),s.domain(),fn(x,z)=>js.infinity()));
    return limited.status=="budget" && limited.work==work(1,3) && blocked.status=="blocked-pin" && blocked.work==work(0,1) &&
        rise.status=="ok" && rise.work==work(1,2) && rise.route.length==1f64;
}
fn test_domain_errors()->Bool {
    let small=s.Options{..opts(),maxVertices:3};
    return issue(t.visibilityIn(start(),end(),[],small,controls(),fn(x,z)=>0f64))=="Visibility graph exceeds its vertex budget" &&
        issue(t.visibilityIn(start(),end(),[],opts(),controls(),fn(x,z)=>js.nan()))=="A clearance field must return a signed distance";
}
fn test_bad_spacing()->Bool {
    let bad=s.Domain{..controls(),spacing:0f64};
    let msg="A visibility domain needs an XZ clearance field and valid sampling controls";
    return issue(t.visibilityIn(start(),end(),[],opts(),bad,fn(x,z)=>0f64))==msg;
}
