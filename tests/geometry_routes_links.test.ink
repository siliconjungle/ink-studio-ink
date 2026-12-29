module Studio.GeometryRoutesLinksTests;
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

fn wall()->List<p.UV> {return box(-2f64,2f64,-4f64,4f64);}
fn link(x:s.Link)->s.Options {return s.Options{..s.defaults(),links:[x]};}
fn test_bypass()->Bool {
    let origin=v.point(-3f64,0f64,1f64);
    let end=v.point(3f64,0.4f64,1f64);
    let opts=link(s.link(plan.vec(origin),plan.vec(end),[0]));
    let pass=unwrap(t.visibility(origin,end,[wall()],opts));
    let reverse=unwrap(t.visibility(end,origin,[wall()],opts));
    let blocked=unwrap(t.visibility(origin,end,[wall(),box(-0.1f64,0.1f64,0.8f64,1.2f64)],opts));
    let expectedLinks=[s.Crossing{link:0,from:0,to:1}];
    return pass.route.vertices==[origin,end] && pass.links==expectedLinks && pass.work==work(15,44) &&
        reverse.route.vertices==[end,origin] && reverse.links==pass.links && reverse.work==pass.work &&
        blocked.links==[] && blocked.route.length>pass.route.length && blocked.work==work(35,129);
}
fn walls()->List<List<p.UV>> {return [box(-2f64,0.1f64,-2f64,2f64),box(-0.1f64,2f64,-2f64,2f64)];}
fn test_composite()->Bool {
    let origin=r.horizontal(-3f64,0f64);
    let end=v.point(3f64,0.2f64,0f64);
    let full=s.link(plan.vec(origin),plan.vec(end),[0,1]);
    let pass=unwrap(t.visibility(origin,end,walls(),link(full)));
    let partial=unwrap(t.visibility(origin,end,walls(),link(s.Link{..full,through:[0]})));
    let extra=walls().concat([box(-0.2f64,0.2f64,-0.3f64,0.3f64)]);
    let blocked=unwrap(t.visibility(origin,end,extra,link(full)));
    return pass.route.vertices==[origin,end] && pass.links==[s.Crossing{link:0,from:0,to:1}] &&
        partial.status=="ok" && partial.links==[] && blocked.status=="ok" && blocked.links==[];
}
fn tunnel()->s.Link {
    let direct=s.link(q(-3f64,0f64),q(3f64,0f64),[0]);
    return s.Link{..direct,via:[q(-1f64,0.6f64),q(1f64,0.6f64)]};
}
fn source()->v.Point {return v.point(-3f64,0.5f64,0f64);}
fn dest()->v.Point {return v.point(3f64,1.1f64,0f64);}
fn test_private_waypoints()->Bool {
    let result=unwrap(t.visibility(source(),dest(),[wall()],link(tunnel())));
    let reverse=unwrap(t.visibility(dest(),source(),[wall()],link(tunnel())));
    let points=result.route.vertices;
    let path=[tunnel().start].concat(tunnel().via).concat([tunnel().end]);
    let first=js.hypot(2f64,0.6f64);
    let expected=0.5f64+0.6f64*first/(2f64*first+2f64);
    let expectedLinks=[s.Crossing{link:0,from:0,to:3}];
    return result.links==expectedLinks && points.map(fn(pt)=>plan.vec(pt))==path &&
        points.at_or(0,v.zero())==source() && points.at_or(3,v.zero())==dest() && result.work==work(18,48) &&
        m.abs(points.at_or(1,v.zero()).y-expected)<1e-9f64 && reverse.route.vertices.map(fn(pt)=>plan.vec(pt))==plan.reverse(path);
}
fn test_competing_paths()->Bool {
    let extra=box(-0.2f64,0.2f64,0.45f64,0.75f64);
    let blocked=unwrap(t.visibility(source(),dest(),[wall(),extra],link(tunnel())));
    let expensive=s.Link{..tunnel(),via:[q(-1f64,3.9f64),q(1f64,-3.9f64)]};
    let shorter=unwrap(t.visibility(source(),dest(),[wall()],link(expensive)));
    return blocked.status=="ok" && blocked.links==[] && shorter.status=="ok" && shorter.links==[] &&
        length(shorter.route.vertices)==4 && length(blocked.route.vertices)==4;
}
fn test_direction()->Bool {
    let ring=box(-0.8f64,0.8f64,-4f64,4f64);
    let a=v.point(-2f64,0.45f64,0f64);
    let b=v.point(2f64,0.45f64,0f64);
    let one=s.Link{..s.link(q(-1f64,0f64),q(1f64,0f64),[0]),direction:"forward"};
    let pass=unwrap(t.visibility(a,b,[ring],link(one)));
    let closed=unwrap(t.visibility(b,a,[ring],link(one)));
    let reverse=unwrap(t.visibility(b,a,[ring],link(s.Link{..one,direction:"reverse"})));
    let expectedLinks=[s.Crossing{link:0,from:1,to:2}];
    return pass.links==expectedLinks && closed.links==[] && closed.route.length>pass.route.length &&
        reverse.links==pass.links && reverse.route.length==pass.route.length;
}
fn invalid(indices:List<u32>)->Bool {
    let x=s.Link{..tunnel(),through:indices};
    return issue(t.visibility(source(),dest(),walls(),link(x)))=="Visibility links need two distinct XZ points and valid obstacle indices";
}
fn test_validation()->Bool {
    let small=s.Options{..link(tunnel()),maxVertices:9};
    let repeated=s.Link{..tunnel(),via:[tunnel().start]};
    let long=s.Link{..tunnel(),via:buffer_fill(17,tunnel().start).freeze()};
    return invalid([]) && invalid([0,2]) && invalid([1,1]) &&
        issue(t.visibility(source(),dest(),[wall()],small))=="Visibility graph exceeds its vertex budget" &&
        issue(t.visibility(source(),dest(),[wall()],link(repeated)))=="Visibility link waypoints must define nonzero spans" &&
        issue(t.visibility(source(),dest(),[wall()],link(long)))=="Visibility link waypoints need at most sixteen finite XZ points";
}
