module Studio.GeometryAnalysisReference;
import "../src/geometry_families.ink" as f;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_math.ink" as m;
import "../src/geometry_path.ink" as p;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

// Original curve-analysis.test.js at ee23e527. Use the same scales,
// stations and knot counts so tiny normals and closed seams are visible.
fn circle(radius:f64)->f.Family {
    return f.Family.Superellipse(f.Ellipse{x:radius,y:radius,exponent:2f64,phase:0f64});
}
fn bend(c:f.Curve,u:f64)->Bool {
    return f.curvature(c,c.route.path.rail.distance*u,0.001f64).fold(fn(b)=>b.defined && b.method=="parametric" &&
        b.value.fold(fn(x)=>m.abs(x-0.5f64)<=2e-6f64,fn(err)=>false) &&
        b.radius.fold(fn(x)=>m.abs(x-2f64)<=1e-5f64,fn(err)=>false) &&
        b.normal.fold(fn(n)=>m.abs(v.dot(b.tan,n))<=1e-7f64,fn(err)=>false),fn(err)=>false);
}
fn test_circle_curvature()->Bool {
    let curve=f.create(f.Recipe{family:circle(2f64),options:f.defaults()});
    let start=curve.fold(fn(c)=>f.curvature(c,0f64,0.001f64),fn(err)=>Err(err));
    let curvature=start.fold(fn(b)=>b.value,fn(err)=>None).fold(fn(x)=>x,fn(err)=>0f64);
    return m.abs(curvature-0.5f64)<=2e-6f64 &&
        curve.fold(fn(c)=>bend(c,0f64) && bend(c,0.2f64) && bend(c,0.6f64) && bend(c,0.999f64),fn(err)=>false);
}
fn test_tiny_circle_normal()->Bool {
    let options=f.Options{..f.defaults(),scale:1e-4f64,segments:Some(32)};
    let curve=f.create(f.Recipe{family:circle(1e-6f64),options:options});
    let start=curve.fold(fn(c)=>f.curvature(c,0f64,0.001f64),fn(err)=>Err(err));
    let curvature=start.fold(fn(b)=>b.value,fn(err)=>None).fold(fn(x)=>x,fn(err)=>0f64);
    let normal=start.fold(fn(b)=>b.normal,fn(err)=>None).fold(fn(x)=>x,fn(err)=>v.zero());
    return m.abs(curvature-1e10f64)<=2e4f64 && m.dist(normal,v.point(-1f64,0f64,0f64))<=1e-5f64;
}
fn around(u:f64)->v.Point {
    let angle=u*3.141592653589793f64*2f64;
    return v.point(2f64*js.cos(angle),2f64*js.sin(angle),0f64);
}
fn radial()->Result<a.Curve,String> {
    let budget=a.Budget{..a.defaults(),tolerance:0.002f64,minSegments:8};
    return a.adaptive(fn(u)=>around(u),budget,true,p.defaults().up,[]);
}
fn test_adaptive_seam()->Bool {
    let curve=radial();
    let points=curve.fold(fn(c)=>c.path.rail.points,fn(err)=>[]);
    let limited=curve.fold(fn(c)=>c.sampling.limited,fn(err)=>true);
    return limited==false && a.evaluateAt(fn(t)=>around(t),0f64)==Ok(points.at_or(0,v.zero())) && length(points)==129 && points.at_or(0,v.zero())==points.at_or(128,v.zero()) &&
        curve.fold(fn(c)=>c.sampling.evaluations==513 && m.abs(c.path.rail.distance-12.56510900373112f64)<1e-10f64 &&
            m.abs(c.sampling.maxError-0.0006023626075918365f64)<1e-12f64,fn(err)=>false);
}
fn test_circle_deviation()->Bool {
    let curve=radial();
    let tree=curve.map(fn(x)=>p.index(x.path));
    var within:Bool=true;
    for i in 0..1000 {
        let point=around(f64_from_u32(i)/1000f64);
        let projection=tree.fold(fn(t)=>p.closest(t,point),fn(err)=>Err(err));
        within=within && projection.fold(fn(hit)=>hit.distance<=0.00201f64,fn(err)=>false);
    }
    return within;
}
fn test_periodic_interpolation()->Bool {
    let pts=[v.zero(),v.point(2f64,0f64,0f64),v.point(3f64,2f64,1f64),v.point(0f64,3f64,0f64),v.point(-1f64,1f64,-1f64)];
    let budget=a.Budget{..a.defaults(),tolerance:0.002f64};
    let opts=a.Settings{..a.interpolation(),path:p.Options{..p.defaults(),closed:Some(true)},adaptive:Some(budget)};
    let curve=a.interpolate(pts,opts);
    let first=curve.fold(fn(c)=>a.evaluate(c,0f64),fn(err)=>Err(err));
    let last=curve.fold(fn(c)=>a.evaluate(c,1f64),fn(err)=>Err(err));
    return first==last && first==Ok(v.zero()) && curve.fold(fn(c)=>c.curve.sampling.evaluations==408 &&
        length(c.curve.path.rail.points)==102 && m.abs(c.curve.path.rail.distance-12.444691823949483f64)<1e-10f64,fn(err)=>false);
}
fn test_collapsed_oscillation()->Bool {
    let wave=f.Oscillation{amplitude:v.point(1f64,0f64,0f64),frequency:v.point(1f64,1f64,1f64),phase:v.point(1.5707963267948966f64,0f64,0f64)};
    let recipe=f.Recipe{family:f.Family.Lissajous(wave),options:f.Options{..f.defaults(),segments:Some(33)}};
    let curve=f.create(recipe);
    let points=curve.fold(fn(c)=>c.route.path.rail.points,fn(err)=>[]);
    let parameters=curve.fold(fn(c)=>c.route.path.parameters,fn(err)=>[]);
    return length(points)==length(parameters) && length(points)==33 &&
        curve.fold(fn(c)=>p.closest(p.index(c.route.path),v.zero()).fold(fn(hit)=>hit.parameter!=None,fn(err)=>false),fn(err)=>false);
}
fn test_duplicate_parameter_keys()->Bool {
    let budget=a.Budget{..a.defaults(),minSegments:1,maxSegments:4};
    let result=a.adaptive(fn(t)=>v.point(t,0f64,0f64),budget,false,p.defaults().up,[-0f64,0f64,0.5f64,0.5f64,1f64]);
    return result.fold(fn(c)=>c.sampling.evaluations==9 && c.path.parameters==[0f64,0.5f64,1f64],fn(err)=>false);
}
fn test_invalid_evaluator()->Bool {
    return a.adaptive(fn(t)=>v.point(js.nan(),0f64,0f64),a.defaults(),false,p.defaults().up,[]).fold(fn(ok)=>false,fn(err)=>true);
}

// 399 spans at the normal twelve steps each exceed the uniform budget.
// A separate adaptive budget keeps the author knots and seven extra seeds.
fn test_independent_interpolation_budget()->Bool {
    let points=buffer_fill(400,0).freeze().map_indexed(fn(i)=>fn(z)=>v.point(f64_from_u32(i)/100f64,0f64,0f64));
    let options=a.Settings{..a.interpolation(),adaptive:Some(a.defaults())};
    let curve=a.interpolate(points,options);
    return curve.fold(fn(x)=>!x.curve.sampling.limited && length(x.curve.path.rail.points)==407 &&
        x.curve.sampling.evaluations==1625 && m.abs(x.curve.path.rail.distance-3.99f64)<1e-10f64,fn(err)=>false);
}
fn test_uniform_interpolation_budget()->Bool {
    let points=buffer_fill(400,0).freeze().map_indexed(fn(i)=>fn(z)=>v.point(f64_from_u32(i)/100f64,0f64,0f64));
    return a.interpolate(points,a.interpolation())==Err("Curve analysis: invalid interpolation parameters or segment budget");
}
// Reproduce the analysis CLI input through the same typed curve queries.
fn test_report_queries()->Bool {
    let points=[v.zero(),v.point(2f64,1f64,0f64),v.point(4f64,0f64,0f64)];
    let curve=a.interpolate(points,a.Settings{..a.interpolation(),adaptive:Some(a.defaults())});
    let hit=curve.fold(fn(x)=>p.closest(p.index(x.curve.path),v.point(1f64,2f64,0f64)),fn(err)=>Err(err));
    let bend=curve.fold(fn(x)=>a.curvature(x,1f64,0.001f64),fn(err)=>Err(err));
    return hit.fold(fn(h)=>m.abs(h.distance-1.216845467027346f64)<1e-10f64 && h.segment==4 && h.parameter==Some(0.375f64),fn(err)=>false) &&
        bend.fold(fn(b)=>b.defined && b.value.fold(fn(k)=>m.abs(k-0.08045239487792752f64)<1e-8f64,fn(u)=>false),fn(err)=>false) &&
        curve.fold(fn(x)=>x.curve.sampling.mode=="adaptive" && length(x.curve.path.parameters)==19 &&
            length(x.curve.path.rail.points)==19,fn(err)=>false);
}
