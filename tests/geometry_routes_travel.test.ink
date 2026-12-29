module Studio.GeometryRoutesTravelTests;
import "../src/geometry_routes_travel.ink" as t;
import "../src/geometry_routes_march.ink" as f;
import "../src/geometry_routes_trace.ink" as trace;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,z:f64)->p.UV {return p.uv(x,z);}
fn options(x:f64,z:f64,cell:f64)->f.Options {
    let bounds=p.Span{lo:q(-x,-z),hi:q(x,z)};
    return f.Options{..f.defaults(bounds),cell:cell};
}
fn small()->f.Options {return f.defaults(p.Span{lo:q(0f64,0f64),hi:q(2f64,2f64)});}
fn field(result:Result<f.Field,String>)->f.Field {
    let blank=f.Grid{origin:q(0f64,0f64),end:q(1f64,1f64),spacing:q(1f64,1f64),columns:2,rows:2,count:4,stride:1f64};
    return result.fold(fn(x)=>x,fn(err)=>f.Field{grid:blank,pins:[],values:[],parents:[],accepted:0});
}
fn output(result:Result<trace.Outcome,String>)->trace.Outcome {
    return result.fold(fn(x)=>x,fn(err)=>trace.Outcome{status:"invalid",point:None,route:None,source:None,tracedTime:None});
}
fn route(result:trace.Outcome)->r.Route {return result.route.fold(fn(x)=>x,fn(err)=>r.invalid(1));}
fn value(result:trace.Outcome)->f64 {return result.tracedTime.fold(fn(x)=>x,fn(err)=>js.infinity());}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn decreasing(field0:f.Field,points:List<v.Point>)->Bool {
    var prior:f64=js.infinity();
    var ok:Bool=true;
    for pt in points {
        let sample=f.time(field0,pt.x,pt.z);
        ok=ok && sample<=prior+1e-8f64;
        prior=sample;
    }
    return ok;
}
fn uniformTrace(field0:f.Field)->trace.Outcome {
    let start=q(-2.15f64,-1.74f64);
    return output(trace.trace(field0,start,trace.defaults(field0),fn(x,z)=>1f64,fn(x,z)=>0.19f64*z));
}
fn test_uniform_field()->Bool {
    let surface=field(t.uniform([q(0f64,0f64)],options(3f64,3f64,0.06f64)));
    let axial=f.time(surface,2.4f64,0f64);
    let diagonal=f.time(surface,2f64,2f64);
    let plan=uniformTrace(surface);
    let path=route(plan);
    return m.abs(axial-2.4f64)<1e-9f64 && f.time(surface,0f64,0f64)==0f64 &&
        m.abs(diagonal-sqrt(8f64))<0.14f64 && near(diagonal,2.899596702224107f64) &&
        surface.accepted==10201 && surface.grid.columns==101 && plan.status=="ok" && plan.source==Some(0) &&
        length(path.vertices)==103 && near(path.length,2.7896734383731983f64) && near(value(plan),2.8347912267919906f64) &&
        path.vertices.take(1)==[v.point(-2.15f64,-0.3306f64,-1.74f64)] && path.vertices.drop(102)==[v.zero()] &&
        decreasing(surface,path.vertices);
}
fn speed(x:f64,z:f64)->f64 {
    if js.hypot(x,z)<=1.21f64 {return 0f64;}
    return if z< -2f64 {0.6f64} else {1f64};
}
fn follow(field0:f.Field,start:p.UV)->trace.Outcome {
    return output(trace.trace(field0,start,trace.defaults(field0),fn(x,z)=>speed(x,z),fn(x,z)=>0f64));
}
fn clear(path:r.Route)->Bool {
    var ok:Bool=true;
    for i in 0..501 {
        let pt=r.sample(path,f64_from_u32(i)/500f64).point;
        ok=ok && speed(pt.x,pt.z)>0f64;
    }
    return ok;
}
fn test_disk_and_outlets()->Bool {
    let sources=[q(4f64,0.13f64),q(4f64,3.1f64)];
    let result=t.travelTime(sources,options(5f64,4f64,0.18f64),fn(x,z)=>speed(x,z));
    let surface=field(result);
    let plan=follow(surface,q(-4f64,0f64));
    let path=route(plan);
    let second=follow(surface,q(-4f64,3.5f64));
    return plan.status=="ok" && m.abs(path.length-8f64)>0.1f64 && clear(path) && surface.accepted==2476 &&
        plan.source==Some(0) && near(path.length,8.525385157015755f64) && length(path.vertices)==100 &&
        near(value(plan),8.67749522679767f64) && follow(surface,q(0f64,0f64)).status=="blocked" &&
        second.source==Some(1) && near(route(second).length,8.016172851480531f64) &&
        follow(surface,q(4f64,3.1f64)).status=="at-source";
}
fn wall(x:f64)->f64 {return if m.abs(x)<0.14f64 {0f64} else {1f64};}
fn test_wall()->Bool {
    let surface=field(t.travelTime([q(3f64,0f64)],options(5f64,4f64,0.22f64),fn(x,z)=>wall(x)));
    let blocked=trace.trace(surface,q(-2f64,0f64),trace.defaults(surface),fn(x,z)=>wall(x),fn(x,z)=>0f64);
    return f.time(surface,-2f64,0f64)==js.infinity() && surface.accepted==874 && blocked.map(fn(x)=>x.status)==Ok("unreachable");
}
fn off()->p.UV {return q(0.14f64,0.2f64);}
fn test_exact_pin()->Bool {
    let surface=field(t.uniform([off()],small()));
    let result=output(trace.trace(surface,off(),trace.defaults(surface),fn(x,z)=>1f64,fn(x,z)=>x+z));
    return f.time(surface,0.14f64,0.2f64)==0f64 && near(f.time(surface,0.5f64,0.5f64),0.4686149805543993f64) &&
        result.status=="at-source" && result.source==Some(0) && result.point==Some(v.point(0.14f64,0.34f64,0.2f64)) &&
        result.route==None && f.time(surface,0f64,3f64)==js.infinity() && f.time(surface,js.nan(),0f64)==js.infinity();
}
fn cut(x:f64)->f64 {return if m.abs(x-1.25f64)<0.001f64 {0f64} else {1f64};}
fn test_between_cells()->Bool {
    let surface=field(t.travelTime([off()],small(),fn(x,z)=>cut(x)));
    let result=trace.trace(surface,q(2f64,1f64),trace.defaults(surface),fn(x,z)=>cut(x),fn(x,z)=>0f64);
    return surface.accepted==15 && f.time(surface,2f64,1f64)==js.infinity() && result.map(fn(x)=>x.status)==Ok("unreachable");
}
fn fromCorner(surface:f.Field,start:p.UV,o:trace.Options)->trace.Outcome {
    return output(trace.trace(surface,start,o,fn(x,z)=>1f64,fn(x,z)=>0f64));
}
fn test_boundary_descent()->Bool {
    let surface=field(t.uniform([q(0f64,0f64)],small()));
    let o=trace.Options{step:0.5f64,maxSteps:4095};
    let corner=fromCorner(surface,q(2f64,2f64),o);
    let edge=fromCorner(surface,q(2f64,0.6f64),o);
    let short=fromCorner(surface,q(2f64,2f64),trace.Options{..o,maxSteps:2});
    return near(value(corner),3.1185648369114483f64) && length(route(corner).vertices)==7 &&
        route(corner).vertices.take(3)==[v.point(2f64,0f64,2f64),v.point(1.5f64,0f64,2f64),v.point(1.5f64,0f64,1.5f64)] &&
        route(edge).vertices.drop(1).take(1)==[v.point(1.5f64,0f64,0f64)] && short.status=="budget" && short.route==None;
}
fn speedIssue(speed0:f64)->Result<f.Field,String> {
    return t.travelTime([off()],small(),fn(x,z)=>speed0);
}
fn test_source_validation()->Bool {
    let miss=t.travelTime([off()],small(),fn(x,z)=>if x==0.14f64 && z==0.2f64 {1f64} else {0f64});
    let invalid:Result<f.Field,String>=Err("Fast marching speed must be finite and within its positive range");
    return miss==Err("Fast marching source could not connect to a passable lattice point") &&
        speedIssue(0f64)==Err("Fast marching sources need passable positions within the grid") &&
        speedIssue(js.infinity())==invalid && speedIssue(0.000000001f64)==invalid && speedIssue(100000001f64)==invalid &&
        t.uniform([off()],f.Options{..small(),maxCells:24})==Err("Fast marching exceeds its cell budget");
}
fn test_trace_validation()->Bool {
    let surface=field(t.uniform([off()],small()));
    let o=trace.defaults(surface);
    let invalid=trace.trace(surface,off(),o,fn(x,z)=>1f64,fn(x,z)=>js.nan());
    let badStep=trace.Options{..o,step:0.51f64};
    return invalid==Err("Travel-time route heights must be finite") &&
        fromCorner(surface,q(-1f64,0f64),o).status=="invalid" && fromCorner(surface,off(),badStep).status=="invalid";
}
