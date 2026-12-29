module Studio.GeometryFamilyTests;
import "../src/geometry_families.ink" as f;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_curve.ink" as c;
import "../src/geometry_path.ink" as p;
import "../src/geometry_curve_source.ink" as source;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;

// Studio ee23e527, p01-curve-families.js. Probe C.create({type})
// at points[17], total polyline length and exact closed seam.
fn seam(curve:f.Curve)->Bool {
    let path=curve.route.path;
    let before=p.at(path,-0.1f64);
    let tail=p.at(path,path.rail.distance-0.1f64);
    return before.fold(fn(x)=>tail.fold(fn(y)=>m.dist(x.p,y.p)<1e-7f64,fn(err)=>false),fn(err)=>false) &&
        f.evaluate(curve,0f64).fold(fn(start)=>f.evaluate(curve,1f64)==Ok(start),fn(err)=>false);
}
// The original constructor loop checks every alias against a compiled
// path and measures both normalized samples and signed world stations.
fn route(curve:f.Curve,points:List<v.Point>,closed:Bool)->Bool {
    let path=curve.route.path;
    let typed=source.Curve.Family(curve);
    let sample=p.sample(path,0.4f64);
    let station=p.at(path,path.rail.distance*0.4f64);
    let tangent=p.at(path,0.3f64);
    return path.rail.points==points && path.rail.distance>0f64 && path.closed==closed &&
        foldl(points,true,fn(q)=>fn(ok)=>ok && is_finite(q.x) && is_finite(q.y) && is_finite(q.z)) &&
        sample.fold(fn(x)=>station.fold(fn(y)=>m.dist(x,y.p)<1e-7f64,fn(err)=>false),fn(err)=>false) &&
        tangent.fold(fn(x)=>m.abs(m.len(x.tan)-1f64)<1e-7f64,fn(err)=>false) &&
        source.create(source.Source.Existing(typed))==Ok(typed) && (!closed || seam(curve));
}
fn recipe(which:f.Family)->f.Recipe {return f.Recipe{family:which,options:f.defaults()};}
fn check(curve:Result<f.Curve,String>,result:Result<List<v.Point>,String>,n:u32,dist:f64,target:v.Point,closed:Bool)->Bool {
    return result.fold(fn(rows)=>length(rows)==n && m.abs(c.arcLength(rows)-dist)<1e-9f64 &&
        m.dist(rows.at_or(17,v.zero()),target)<1e-11f64 &&
        (rows.at_or(0,v.zero())==rows.at_or(n-1,v.zero()))==closed &&
        curve.fold(fn(x)=>route(x,rows,closed),fn(err)=>false),fn(e)=>false);
}
fn test_archimedean()->Bool {
    let shape=f.spiral();
    let curve=f.create(recipe(f.Family.Archimedean(shape)));
    return check(curve,f.archimedeanSpiral(shape,f.defaults()),161,15.952477492893342f64,
        v.point(-0.02082864232003159f64,0f64,-0.21147675441784183f64),false);
}
fn test_fermat()->Bool {
    let shape=f.spiral();
    let curve=f.create(recipe(f.Family.Fermat(shape)));
    return check(curve,f.fermatSpiral(shape,f.defaults()),161,21.343070336528765f64,
        v.point(-0.06389935769875559f64,0f64,-0.6487810663742327f64),false);
}
fn test_logarithmic()->Bool {
    let shape=f.logarithmic();
    let curve=f.create(recipe(f.Family.Log(shape)));
    return check(curve,f.logSpiral(shape,f.defaults()),161,10.659251915891032f64,
        v.point(-0.015860055525134458f64,0f64,-0.16102984610362778f64),false);
}
fn test_cycloid()->Bool {
    let shape=f.wheel();
    let curve=f.create(recipe(f.Family.Cycloid(shape)));
    return check(curve,f.cycloid(shape,f.defaults()),193,13.198676124965928f64,
        v.point(0.3705825038010593f64,0f64,-0.6039094271812583f64),false);
}
fn test_epitrochoid()->Bool {
    let shape=f.gears();
    let curve=f.create(recipe(f.Family.Epitrochoid(shape)));
    return check(curve,f.epitrochoid(shape,f.defaults()),641,56.59572518059759f64,
        v.point(2.3162786357760483f64,0f64,-0.6201971691626157f64),true);
}
fn test_hypotrochoid()->Bool {
    let shape=f.gears();
    let curve=f.create(recipe(f.Family.Hypotrochoid(shape)));
    return check(curve,f.hypotrochoid(shape,f.defaults()),257,22.635300508281123f64,
        v.point(0.2621534978069024f64,0f64,-0.362486411577996f64),true);
}
fn test_knot()->Bool {
    let shape=f.knot();
    let curve=f.create(recipe(f.Family.TorusKnot(shape)));
    return check(curve,f.torusKnot(shape,f.defaults()),193,22.731742699494013f64,
        v.point(0.6838183744119467f64,0.5473515996697084f64,-1.3866464907017895f64),true);
}
fn test_oscillation()->Bool {
    let shape=f.oscillation();
    let curve=f.create(recipe(f.Family.Lissajous(shape)));
    return check(curve,f.lissajous(shape,f.defaults()),193,22.754470262040325f64,
        v.point(-0.15682742452729695f64,0.36964749545525755f64,-1.076247289839226f64),true);
}
fn test_superellipse()->Bool {
    let shape=f.ellipse();
    let curve=f.create(recipe(f.Family.Superellipse(shape)));
    return check(curve,f.superellipse(shape,f.defaults()),193,10.572314194103393f64,
        v.point(1.658738999404703f64,0f64,-0.8720193260109147f64),true);
}
fn test_flower()->Bool {
    let shape=f.petals();
    let curve=f.create(recipe(f.Family.Flower(shape)));
    return check(curve,f.flower(shape,f.defaults()),225,20.793094288529417f64,
        v.point(0.8359850447105667f64,-0.04291987084354814f64,-0.43188008241548537f64),true);
}
fn test_clothoid()->Bool {
    let shape=f.cornu();
    let curve=f.create(recipe(f.Family.Clothoid(shape)));
    return check(curve,f.clothoid(shape,f.defaults()),97,4.999932185128197f64,
        v.point(0.8852207837878369f64,0f64,-0.013880478491126471f64),false);
}
fn test_transformed_sections()->Bool {
    let shape=f.Cornu{heading:0.5f64,startCurvature:0.1f64,sections:[f.Section{length:2f64,curvature:0.8f64},f.Section{length:1f64,curvature: -0.6f64}]};
    let o=f.Options{..f.defaults(),segments:Some(12),scale:2f64,axis:v.point(2f64,1f64,3f64),origin:v.point(2f64,-3f64,0f64)};
    let recipe=f.Recipe{family:f.Family.Clothoid(shape),options:o};
    return f.create(recipe).fold(fn(path)=>path.recipe==recipe &&
        f.clothoid(shape,o)==Ok(path.route.path.rail.points) &&
        path.properties==Some(f.Properties{arcLength:6f64,headingStart:0.5f64,headingEnd:1.5f64,startCurvature:0.05f64,endCurvature: -0.3f64}) &&
        m.abs(path.route.path.rail.distance-5.996611308423881f64)<1e-10f64 &&
        f.evaluate(path,1f64).fold(fn(end)=>m.dist(end,v.point(4.205117867165855f64,1.1602740488885495f64,-2.8568365944067535f64))<1e-11f64,fn(e)=>false),fn(e)=>false);
}
fn test_cusps()->Bool {
    let w=f.Wheel{..f.wheel(),turns: -1.25f64,phase:0.9f64};
    let d=f.Recipe{family:f.Family.Cycloid(w),options:f.Options{..f.defaults(),segments:Some(10)}};
    return f.create(d).fold(fn(c0)=>f.cycloid(w,d.options)==Ok(c0.route.path.rail.points) &&
        c0.route.breaks==[0f64,0.11459155902616465f64,0.9145915590261646f64,1f64] &&
        c0.route.path.parameters.at_or(9,0f64)==0.9145915590261646f64 &&
        m.abs(c0.route.path.rail.distance-4.712849245109927f64)<1e-11f64 &&
        f.curvature(c0,0f64,0.001f64).fold(fn(b)=>b.value.fold(fn(x)=>m.abs(x-1.0450157556010484f64)<1e-9f64,fn(e)=>false),fn(e)=>false),fn(e)=>false);
}
fn test_adaptive_ellipse()->Bool {
    let budget=a.Budget{..a.defaults(),minSegments:16,maxSegments:24};
    let o=f.Options{..f.defaults(),adaptive:Some(budget)};
    let recipe=f.Recipe{family:f.Family.Superellipse(f.ellipse()),options:o};
    let curve=f.create(recipe);
    return curve.fold(fn(d)=>d.route.sampling.limited && d.route.sampling.segments==24,fn(e)=>false) &&
        f.adaptiveDefaults(f.Family.Superellipse(f.ellipse()))==Ok(a.Budget{..a.defaults(),minSegments:16}) &&
        check(curve,f.superellipse(f.ellipse(),o),25,10.527902260824462f64,
        v.point(-1.7301357418817085f64,0f64,0.7423369468144024f64),true);
}
fn test_invalid()->Bool {
    let o=f.defaults();
    let invalid=f.Recipe{family:f.Family.TorusKnot(f.Knot{..f.knot(),p:6f64}),options:o};
    return f.create(invalid)==Err("Curve: torus knot p/q must be nonzero coprime integers up to 32") &&
        f.torusKnot(f.Knot{..f.knot(),p:6f64},o)==Err("Curve: torus knot p/q must be nonzero coprime integers up to 32") &&
        f.flower(f.petals(),f.Options{..o,segments:Some(55)})==Err("Curve: segments must be 56–4096 for this family") &&
        f.fermatSpiral(f.spiral(),f.Options{..o,right:Some(o.axis)})==Err("Curve: right axis must not be parallel to the curve axis");
}
