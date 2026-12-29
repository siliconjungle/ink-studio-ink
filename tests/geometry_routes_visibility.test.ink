module Studio.GeometryRoutesVisibilityTests;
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

fn square()->List<p.UV> {return box(-1f64,1f64,-1f64,1f64);}
fn start()->v.Point {return v.point(-4f64,0.1f64,0f64);}
fn end()->v.Point {return v.point(4f64,0.4f64,0f64);}
fn test_shortest()->Bool {
    let found=unwrap(t.visibility(start(),end(),[square()],s.defaults()));
    let points=found.route.vertices;
    let first=points.at_or(1,v.zero());
    let last=points.at_or(2,v.zero());
    return found.status=="ok" && length(points)==4 && points.at_or(0,v.zero())==start() && points.at_or(3,v.zero())==end() &&
        m.dist(first,v.point(-1f64,0.21396203899719368f64,-1f64))<1e-12f64 && m.dist(last,v.point(1f64,0.2860379610028063f64,-1f64))<1e-12f64 &&
        found.work==work(12,42) && m.abs(found.route.length-8.329959260485435f64)<1e-12f64 && found.links==[];
}
fn test_tangent_and_limits()->Bool {
    let closed=square().concat([q(-1f64,-1f64)]);
    let edge=unwrap(t.visibility(r.horizontal(0f64,-1f64),r.horizontal(3f64,-1f64),[closed],s.defaults()));
    let blocked=unwrap(t.visibility(v.zero(),end(),[square()],s.defaults()));
    let budget=unwrap(t.visibility(start(),end(),[square()],s.Options{..s.defaults(),maxTests:1}));
    let rise=unwrap(t.visibility(v.zero(),v.point(0f64,2f64,0f64),[],s.defaults()));
    return edge.status=="ok" && length(edge.route.vertices)==2 && edge.work==work(1,2) &&
        blocked.status=="blocked-pin" && blocked.work==work(0,4) && budget.status=="budget" && budget.work==work(1,2) &&
        rise.route.length==2f64 && rise.work==work(1,0);
}
fn concave()->List<p.UV> {
    return [q(0f64,0f64),q(3f64,0f64),q(3f64,2f64),q(2f64,2f64),q(2f64,1f64),q(1f64,1f64),q(1f64,2f64),q(0f64,2f64)];
}
fn test_concave()->Bool {
    let into=unwrap(t.visibility(r.horizontal(1.5f64,3f64),r.horizontal(1.5f64,1.2f64),[concave()],s.defaults()));
    let other=box(-2f64,5f64,3.1f64,4f64);
    let near=unwrap(t.visibility(r.horizontal(-3f64,3f64),r.horizontal(5f64,3f64),[concave(),other],s.defaults()));
    return length(into.route.vertices)==2 && length(near.route.vertices)==2 && into.work==work(1,16) && near.work==work(1,0);
}
fn test_collinear_spans()->Bool {
    let a=r.horizontal(-1f64,1.5f64);
    let b=r.horizontal(4f64,1.5f64);
    let path=unwrap(t.visibility(a,b,[concave()],s.defaults()));
    let blocked=unwrap(t.visibility(r.horizontal(0.5f64,1.5f64),b,[concave()],s.defaults()));
    return path.route.vertices==[a,r.horizontal(0f64,2f64),r.horizontal(3f64,2f64),b] && path.work==work(25,400) &&
        blocked.status=="blocked-pin" && blocked.work==work(0,8);
}
fn hull(points:List<p.UV>)->List<p.UV> {return h.convexFootprint(points,0.7f64,None).fold(fn(x)=>x,fn(e)=>[]);}
fn test_expanded_hulls()->Bool {
    let outline=hull([q(3f64,0f64),q(-1f64,1f64),q(-1f64,-1f64),q(0f64,0f64),q(-1f64,-1f64)]);
    let other=hull(box(1f64,2f64,1f64,3f64));
    let a=v.point(-4f64,0.2f64,0f64);
    let b=v.point(5f64,1.4f64,0f64);
    let path=unwrap(t.visibility(a,b,[outline,other],s.defaults()));
    return path.status=="ok" && length(path.route.vertices)==5 && path.work==work(102,1010) &&
        path.route.vertices.at_or(0,v.zero())==a && path.route.vertices.at_or(4,v.zero())==b &&
        m.abs(path.route.length-9.823469810280073f64)<1e-10f64;
}
fn circle(i:u32)->p.UV {
    let angle=f64_from_u32(i)*3.141592653589793f64*2f64/96f64;
    return q(5e5f64+3f64*js.cos(angle),-5e5f64+3f64*js.sin(angle));
}
fn test_counterclockwise()->Bool {
    let ring=p.indices(96).map(fn(i)=>circle(i));
    let pin=s.point(circle(0),0f64);
    let b=s.point(circle(24),1f64);
    let path=unwrap(t.visibility(pin,b,[ring],s.Options{..s.defaults(),maxTests:250000}));
    return path.status=="ok" && length(path.route.vertices)==25 && path.work==work(2172,206365) &&
        path.route.vertices.at_or(0,v.zero())==pin && path.route.vertices.at_or(24,v.zero())==b &&
        m.abs(path.route.length-4.81650120545454f64)<1e-10f64;
}
fn test_clockwise()->Bool {
    let ring=plan.reverse(p.indices(96).map(fn(i)=>circle(i)));
    let pin=s.point(circle(0),0f64);
    let b=s.point(circle(24),1f64);
    let path=unwrap(t.visibility(pin,b,[ring],s.Options{..s.defaults(),maxTests:250000}));
    let border=unwrap(t.visibility(pin,s.point(circle(1),0f64),[ring],s.defaults()));
    let blocked=unwrap(t.visibility(r.horizontal(5e5f64,-5e5f64),b,[ring],s.defaults()));
    return path.status=="ok" && length(path.route.vertices)==25 && path.work==work(2172,208258) &&
        path.route.vertices.at_or(0,v.zero())==pin && path.route.vertices.at_or(24,v.zero())==b &&
        length(border.route.vertices)==2 && blocked.status=="blocked-pin";
}
fn test_invalid()->Bool {
    let a=start();
    let b=end();
    let tiny=s.Options{..s.defaults(),maxVertices:5};
    let invalid="Visibility paths need distinct finite pins, polygons, and work limits";
    let degenerate="Visibility obstacles need a nondegenerate boundary";
    let repeated=square().take(2).concat(square().drop(1));
    return issue(t.visibility(a,a,[],s.defaults()))==invalid && issue(t.visibility(a,b,[square()],tiny))=="Visibility graph exceeds its vertex budget" &&
        issue(t.visibility(a,b,[repeated],s.defaults()))==degenerate && issue(t.visibility(a,b,[[q(0f64,0f64),q(0f64,1f64),q(0f64,2f64)]],s.defaults()))==degenerate &&
        issue(t.visibility(a,b,[square().take(2)],s.defaults()))=="Visibility obstacles must be simple polygons with at least three XZ points";
}
