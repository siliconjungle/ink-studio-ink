module Studio.GeometryAdaptiveTests;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_path.ink" as p;
import "../src/rig.ink" as v;
import "../src/geometry_math.ink" as m;
fn up()->v.Point {return v.point(0f64,1f64,0f64);}
fn parabola(u:f64)->v.Point {return v.point(u,u*u,0f64);}
fn budget()->a.Budget {return a.Budget{..a.defaults(),minSegments:1,maxSegments:4,tolerance:0.001f64};}
// ee23e527 p03-curve-analysis. The leftmost span consumes the last split.
fn checked(c:a.Curve)->Bool {
    return
        c.path.parameters==[0f64,0.125f64,0.25f64,0.5f64,1f64] &&
        c.sampling.evaluations==17 && c.sampling.limited && c.sampling.segments==4 &&
        m.abs(c.sampling.maxError-0.034668762264076794f64)<1e-12f64 &&
        m.abs(c.sampling.maxAngle-0.09784605426629242f64)<1e-12f64 &&
        p.parametricCurvature(c.path,0f64,0.001f64,fn(u)=>parabola(u)).fold(fn(b)=>
            b.value.fold(fn(x)=>m.abs(x-2f64)<1e-10f64,fn(e)=>false) && b.normal==Some(up()),fn(e)=>false);
}
fn test_depth_first_budget()->Bool {
    return a.adaptive(fn(t)=>parabola(t),budget(),false,up(),[]).fold(fn(c)=>checked(c),fn(e)=>false);
}

fn pts()->List<v.Point> {return [v.zero(),v.point(3f64,0f64,0f64),v.point(3f64,4f64,0f64)];}
fn endpoint(c:a.Interpolated,d:f64,k:f64)->Bool {
    return a.curvature(c,d,0.001f64).fold(fn(b)=>b.method=="parametric" &&
        b.value.fold(fn(x)=>m.abs(x-k)<1e-9f64,fn(e)=>false),fn(e)=>false);
}
fn uniform(c:a.Interpolated)->Bool {
    let path=c.curve.path;
    return length(path.parameters)==5 && m.abs(path.rail.distance-7.054477409395452f64)<1e-11f64 &&
        m.abs(path.parameters.at_or(1,0f64)-0.23205080756887728f64)<1e-13f64 &&
        a.evaluate(c,1.2f64)==Ok(v.point(3f64,4f64,0f64)) &&
        endpoint(c,0f64,0.3572655899081646f64) && endpoint(c,path.rail.distance,0.23205080755948831f64) &&
        p.closest(p.index(path),v.point(1f64,0f64,0f64)).fold(fn(hit)=>
            hit.parameter.fold(fn(t)=>m.abs(t-0.1366481502814442f64)<1e-12f64,fn(e)=>false),fn(e)=>false);
}
fn test_nonuniform_interpolation()->Bool {
    return a.interpolate(pts(),a.Settings{..a.interpolation(),segmentsPerSpan:2}).fold(fn(c)=>uniform(c),fn(e)=>false);
}
fn test_endpoint_error()->Bool {
    return a.adaptive(fn(t)=>parabola(t),budget(),true,up(),[])==Err("Curve analysis: closed evaluator endpoints must meet");
}
fn test_mandatory_error()->Bool {
    return a.adaptive(fn(t)=>parabola(t),budget(),false,up(),[0.1f64,0.2f64,0.4f64,0.6f64])==Err("Curve analysis: mandatory samples exceed adaptive budget");
}
fn test_collapsed_error()->Bool {
    return a.adaptive(fn(t)=>v.zero(),budget(),false,up(),[])==Err("Curve analysis: adaptive curve collapsed");
}
fn test_closed_adaptive_interpolation()->Bool {
    let budget0=a.Budget{..a.defaults(),minSegments:3,maxSegments:10,tolerance:0.02f64};
    let o=a.Settings{..a.interpolation(),path:p.Options{..p.defaults(),closed:Some(true)},tension:0.25f64,adaptive:Some(budget0)};
    return a.interpolate(pts(),o).fold(fn(c)=>c.curve.sampling.limited && c.curve.sampling.evaluations==41 &&
        c.curve.sampling.segments==10 && c.recipe.points==pts() && a.evaluate(c,1f64)==Ok(v.zero()) &&
        m.abs(c.curve.path.rail.distance-12.158148810750433f64)<1e-11f64 &&
        endpoint(c,0f64,10.767389595442145f64),fn(e)=>false);
}
