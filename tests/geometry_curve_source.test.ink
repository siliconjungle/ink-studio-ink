module Studio.GeometryCurveSourceTests;
import "../src/geometry_curve_source.ink" as c;
import "../src/geometry_families.ink" as f;
import "../src/geometry_recursive.ink" as r;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_math.ink" as m;
import "../src/geometry_path.ink" as p;
import "../src/geometry_retained.ink" as d;
import "../src/rig.ink" as v;
import "geometry_retained_fixture.ink" as fixture;

fn test_family_cusps()->Bool {
    let wheel=f.Wheel{..f.wheel(),radius:0.6f64,turns:2.25f64,phase:0.3f64};
    let o=f.Options{..f.defaults(),axis:v.point(0f64,0f64,1f64),segments:Some(32)};
    let actual=c.create(c.Source.Family(f.Recipe{family:f.Family.Cycloid(wheel),options:o}));
    let samples=actual.fold(fn(curve)=>c.path(curve).parameters,fn(err)=>[]);
    return length(samples)==33 && samples.at_or(14,0f64)==0.4232237853655251f64 &&
        length(samples.filter(fn(t)=>t==0.8676682298099695f64))==1 &&
        actual.fold(fn(curve)=>m.abs(c.path(curve).rail.distance-10.527618419645867f64)<1e-10f64,fn(err)=>false);
}
fn test_recursive_recipe_and_identity()->Bool {
    let recipe=r.Recipe{..r.defaults("peano"),generation:2};
    let created=c.create(c.Source.Recursive(recipe));
    let length0=created.fold(fn(curve)=>c.path(curve).rail.distance,fn(err)=>0f64);
    return length0==10f64 && created.fold(fn(curve)=>c.create(c.Source.Existing(curve))==Ok(curve) &&
        c.path(curve).rail.points.at_or(2,v.zero())==v.point(-0.5f64,0f64,0.25f64),fn(err)=>false) &&
        c.create(c.Source.Recursive(r.Recipe{..recipe,generation:4}))==Err("Recursive generation must be 0–3 for peano");
}
fn test_interpolated_path_identity()->Bool {
    let points=[v.zero(),v.point(2f64,2f64,0f64),v.point(4f64,0f64,0f64)];
    let source=a.interpolate(points,a.interpolation());
    let input=source.fold(fn(row)=>c.create(c.Source.Existing(c.Curve.Interpolated(row))),fn(err)=>Err(err));
    let same=input.fold(fn(curve)=>source.fold(fn(raw)=>curve==c.Curve.Interpolated(raw),fn(err)=>false),fn(err)=>false);
    return same==true && input.fold(fn(curve)=>p.closest(p.index(c.path(curve)),v.point(1f64,1f64,0f64)).fold(
        fn(hit)=>hit.parameter!=None,fn(err)=>false),fn(err)=>false);
}
fn test_rolled_drawing()->Bool {
    let result=c.create(c.Source.Retained(fixture.rolled()));
    let line=[[p.XY{x:0f64,y:0f64},p.XY{x:0.5f64,y:0.25f64}]];
    let drawing=result.fold(fn(curve)=>c.drawOnPath(curve,line,0.05f64,
        p.Layout{..p.layout(c.path(curve)),offset:Some(0.1f64),align:"start",maxStep:1f64}),fn(err)=>Err(err));
    let points=drawing.fold(fn(row)=>row.strokes.at_or(0,[]),fn(err)=>[]);
    return length(points)==2 && m.dist(points.at_or(1,v.zero()),v.point(0.6f64,0f64,0.25f64))<1e-11f64 &&
        result.fold(fn(curve)=>c.frame(curve,0.6f64).fold(fn(frame)=>m.dist(frame.normal,v.point(0f64,0f64,1f64))<1e-11f64,fn(err)=>false),fn(err)=>false);
}
fn test_ambiguous_document()->Bool {
    let two=d.document("two",fixture.beam().splines.concat(fixture.guide().splines),[]);
    return c.create(c.Source.Retained(two))==Err("Choose an existing spline ID");
}
fn adaptiveLine()->Result<a.Curve,String> {
    return a.adaptive(fn(t)=>v.point(4f64*t,0f64,0f64),a.defaults(),false,p.defaults().up,[]);
}
fn test_existing_path_contract()->Bool {
    let lines=[v.zero(),v.point(2f64,0f64,0f64)];
    let plain=p.path(lines,p.defaults());
    let sampled=adaptiveLine();
    return plain.fold(fn(base)=>c.create(c.Source.Existing(c.Curve.Path(base)))==Ok(c.Curve.Path(base)),fn(err)=>false) &&
        sampled.fold(fn(s)=>c.create(c.Source.Existing(c.Curve.Adaptive(s)))==Ok(c.Curve.Adaptive(s)),fn(err)=>false);
}
