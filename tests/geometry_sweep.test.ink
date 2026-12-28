module Studio.GeometrySweepTests;
import "../src/rig.ink" as r;
import "../src/geometry_sweep.ink" as w;
import "../src/portscene_services.ink" as sec;
import "../src/sculpt_capture.ink" as s;

// ee23e527 kp-curve, makeSculpt at resolution .1.
fn near(x:f64,y:f64)->Bool {return x>y-1e-12f64&&x<y+1e-12f64;}
fn up()->r.Point {return r.point(0f64,1f64,0f64);}
fn profile(shape:String)->sec.SweepProfile {
    return sec.SweepProfile{..w.defaults(),shape:shape,w:0.13f64,h:0.04f64,fold:0.2f64,cup: -0.3f64};
}
fn test_leaf_and_outlines()->Bool {
    let flat=sec.outline(profile("flat"),0.33f64);
    let round=sec.outline(profile("round"),0.33f64);
    let rect=sec.outline(profile("rect"),0.33f64);
    return near(w.leaf(0.13f64,0.02f64,0.3f64),0.11586286912031199f64)&&
        near(flat.x,0.10644890581384364f64)&&near(flat.y,0.0546402479752986f64)&&
        near(round.x,0.12298550465869032f64)&&near(round.y,0.03335448684536404f64)&&
        near(rect.x,0.11677984225803417f64)&&near(rect.y,0.059581186503091875f64);
}
fn check(path:w.Path)->Bool {
    let start=s.Sculpt{..s.makeSculpt(),res:0.1f64};
    let prep=s.ready(s.sweep(start,path,None,s.brush(s.defaults())),8187);
    let points=s.preview(prep.recipe).points.at_or(0,[]);
    let a=r.point(0.03f64,0.01f64,0.1f64);
    let b=r.point(0.16f64,0.1f64,0.3f64);
    return near(path.radius,0.36900430729270245f64)&&length(points)==48&&
        near(points.at_or(0,r.zero()).x,0.04738375544548035f64)&&near(points.at_or(24,r.zero()).y,0.03324707709017488f64)&&
        near(points.at_or(47,r.zero()).z,0.33587013877525845f64)&&near(s.distance(prep,a),-0.01186736075629118f64)&&
        near(s.distance(prep,b),-0.013553099291103689f64)&&near(w.along(path,a),0.22474487139158905f64)&&
        near(w.along(path,b),0.9265986323710904f64)&&near(w.distance(path,r.point(0.3f64,0.2f64,0.4f64)),0.1258695992930217f64)&&
        near(w.distance(path,r.point(0f64,0f64,-0.1f64)),0.075f64)&&prep.recipe.solids.map(fn(part)=>part.reach)==[0.02f64];
}
fn test_twisted_sculpt()->Bool {
    let pts=[r.zero(),r.point(0f64,0f64,0.2f64),r.point(0.2f64,0.1f64,0.3f64)];
    return w.variable(pts,up(),profile("rect"),0.4f64,fn(t)=>w.leaf(0.13f64,0.02f64,t),fn(t)=>0.02f64+t*0.03f64)
        .fold(fn(path)=>check(path),fn(e)=>false);
}
