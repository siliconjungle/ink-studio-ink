module Studio.GeometryCurveSource;
import "geometry_path.ink" as p;
import "geometry_adaptive.ink" as a;
import "geometry_families.ink" as family;
import "geometry_recursive.ink" as series;
import "geometry_retained.ink" as d;
import "geometry_retained_path.ink" as retained;
import "portcurve_retained.ink" as k;

// C.create accepts family definitions, recursive definitions, retained
// documents and existing paths. Preserve the specialized result so that
// a caller can still recover its exact evaluator, identity or control net.
enum Curve {
    Path(p.Path),Adaptive(a.Curve),Interpolated(a.Interpolated),Family(family.Curve),
    Recursive(series.Level),Retained(retained.Path),
}
enum Source {Existing(Curve),Family(family.Recipe),Recursive(series.Recipe),Retained(d.Document),}
pub fn path(curve:Curve)->p.Path {
    return match curve {
        Curve.Path(x)=>x,
        Curve.Adaptive(x)=>x.path,
        Curve.Interpolated(x)=>x.curve.path,
        Curve.Family(x)=>x.route.path,
        Curve.Recursive(x)=>x.path,
        Curve.Retained(x)=>x.path,
    };
}
fn existing(curve:Curve)->Result<Curve,String> {
    let base=path(curve);
    let count=length(base.rail.points);
    if count<2 || count>4097 || !is_finite(base.rail.distance) || base.rail.distance<=0f64 {return Err("Curve: invalid existing path");}
    return Ok(curve);
}
pub fn create(source:Source)->Result<Curve,String> {
    return match source {
        Source.Existing(x)=>existing(x),
        Source.Family(x)=>family.create(x).fold(fn(c)=>Ok(Curve.Family(c)),fn(err)=>Err(err)),
        Source.Recursive(x)=>series.create(x).fold(fn(c)=>Ok(Curve.Recursive(c)),fn(err)=>Err(err)),
        Source.Retained(x)=>retained.compile(x,None).fold(fn(c)=>Ok(Curve.Retained(c)),fn(err)=>Err(err)),
    };
}
fn profile(curve:Curve)->Option<retained.Path> {
    return match curve {
        Curve.Path(x)=>None,
        Curve.Adaptive(x)=>None,
        Curve.Interpolated(x)=>None,
        Curve.Family(x)=>None,
        Curve.Recursive(x)=>None,
        Curve.Retained(x)=>Some(x),
    };
}
pub fn frame(curve:Curve,distance:f64)->Result<p.Frame,String> {
    return profile(curve).fold(fn(x)=>retained.frame(x,distance).fold(fn(f)=>Ok(f.axes),fn(err)=>Err(err)),
        fn(e)=>p.frame(path(curve),distance));
}
fn tilt(rail:retained.Path,distance:f64)->f64 {
    return retained.profile(rail,distance).fold(fn(x)=>k.tilt(x.row.net,x.t),fn(err)=>0f64);
}
pub fn drawOnPath(curve:Curve,lines:List<List<p.XY>>,width:f64,o:p.Layout)->Result<p.Drawing,String> {
    return profile(curve).fold(fn(rail)=>p.drawWithTilt(rail.path,lines,width,o,fn(d0)=>tilt(rail,d0)),
        fn(e)=>p.drawOnPath(path(curve),lines,width,o));
}
