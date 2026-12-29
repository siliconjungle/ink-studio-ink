module Studio.GeometryRollingReference;
import "../src/geometry_families.ink" as f;
import "../src/geometry_math.ink" as m;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_path.ink" as p;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

// Rolling curves use the XY frame in tests/rolling-curves.test.js.
fn xy()->f.Options {return f.Options{..f.defaults(),axis:v.point(0f64,0f64,1f64)};}
fn tau()->f64 {return 6.283185307179586f64;}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-9f64;}
fn value(c:f.Curve,t:f64)->v.Point {
    return f.evaluate(c,t).fold(fn(pt)=>pt,fn(err)=>v.point(js.nan(),js.nan(),js.nan()));
}
fn spiral(c:f.Curve,fermat:Bool)->Bool {
    var ok:Bool=true;
    for t in [0f64,0.13f64,0.5f64,0.86f64,1f64] {
        let point=value(c,t);
        let a=0.42f64+tau()*(-2.25f64)*t;
        let r=m.len(v.point(point.x,point.y,0f64));
        let radial=if fermat {near(r*r,0.25f64*(1f64-t)+9f64*t)} else {near(r,0.5f64*(1f64-t)+3f64*t)};
        ok=ok && radial && m.dist(point,v.point(r*js.cos(a),r*js.sin(a),2f64*t))<1e-9f64;
    }
    return ok;
}
fn test_spiral_laws()->Bool {
    let s=f.Spiral{startRadius:0.5f64,endRadius:3f64,phase:0.42f64,turns: -2.25f64,height:2f64};
    let arc=f.create(f.Recipe{family:f.Family.Archimedean(s),options:xy()});
    let root=f.create(f.Recipe{family:f.Family.Fermat(s),options:xy()});
    let open=arc.fold(fn(c)=>!c.route.path.closed,fn(err)=>false) && root.fold(fn(c)=>!c.route.path.closed,fn(err)=>false);
    return open==true && arc.fold(fn(c)=>spiral(c,false),fn(err)=>false) && root.fold(fn(c)=>spiral(c,true),fn(err)=>false);
}
fn test_cycloid_pen()->Bool {
    let line=f.Wheel{..f.wheel(),radius:2f64,penRadius:Some(0f64),turns: -2f64};
    let prolate=f.Wheel{..f.wheel(),radius:1f64,penRadius:Some(1.5f64),turns:1f64};
    let straight=f.create(f.Recipe{family:f.Family.Cycloid(line),options:xy()});
    let wheel=f.create(f.Recipe{family:f.Family.Cycloid(prolate),options:xy()});
    let distance=straight.fold(fn(c)=>c.route.path.rail.distance,fn(err)=>0f64);
    let breaks=wheel.fold(fn(c)=>c.route.breaks,fn(err)=>[]);
    return near(distance,4f64*tau()) && breaks==[0f64,1f64] &&
        wheel.fold(fn(c)=>value(c,0.05f64).x<0f64,fn(err)=>false) &&
        straight.fold(fn(c)=>m.dist(value(c,0.25f64),v.point(-tau(),2f64,0f64))<1e-9f64,fn(err)=>false);
}
fn test_equivalent_ratios()->Bool {
    let gears=f.Gears{..f.gears(),fixedTeeth:3,rollingTeeth:1,fixedRadius:3f64,pen:1f64};
    let path=f.create(f.Recipe{family:f.Family.Hypotrochoid(gears),options:xy()});
    let scaled=f.hypotrochoid(f.Gears{..gears,fixedTeeth:12,rollingTeeth:4},xy());
    let breaks=path.fold(fn(c)=>c.route.breaks,fn(err)=>[]);
    return breaks==[0f64,1f64/3f64,2f64/3f64,1f64] &&
        path.fold(fn(c)=>scaled==Ok(c.route.path.rail.points) &&
            p.frame(c.route.path,0f64)==p.frame(c.route.path,c.route.path.rail.distance),fn(err)=>false);
}
fn shifted(family:f.Family)->Result<f.Recipe,String> {
    let defaults=f.adaptiveDefaults(family)?;
    let budget=a.Budget{..defaults,tolerance:0.003f64,maxSegments:800};
    let o=f.Options{..xy(),adaptive:Some(budget)};
    return Ok(f.Recipe{family:family,options:o});
}
fn cusps(c:f.Curve)->Bool {
    var ok:Bool=true;
    for t in c.route.breaks.drop(1).take(5) {
        let present=length(c.route.path.parameters.filter(fn(u)=>u==t))==1;
        ok=ok && present && m.dist(value(c,t+1e-6f64),value(c,t-1e-6f64))<1e-10f64;
    }
    return ok && !c.route.sampling.limited;
}
fn test_shifted_cusps()->Bool {
    let gears=f.Gears{..f.gears(),fixedTeeth:5,rollingTeeth:2,pen:1f64,penPhase:0.42f64,phase: -0.26f64};
    let epi=shifted(f.Family.Epitrochoid(gears)).fold(fn(d)=>f.create(d),fn(err)=>Err(err));
    let hypo=shifted(f.Family.Hypotrochoid(gears)).fold(fn(d)=>f.create(d),fn(err)=>Err(err));
    let outside=epi.fold(fn(c)=>c.route.breaks,fn(err)=>[]);
    let inside=hypo.fold(fn(c)=>c.route.breaks,fn(err)=>[]);
    return length(outside)==7 && length(inside)==7 &&
        epi.fold(fn(c)=>cusps(c) && length(c.route.path.parameters)==333 && near(c.route.path.rail.distance,40.30708755477886f64),fn(err)=>false) &&
        hypo.fold(fn(c)=>cusps(c) && length(c.route.path.parameters)==76 && near(c.route.path.rail.distance,17.27863245937778f64),fn(err)=>false);
}
fn test_wheel_limits()->Bool {
    let turns=f.Spiral{..f.spiral(),turns:0f64};
    let radius=f.Spiral{..f.spiral(),startRadius: -1f64};
    let pen=f.Wheel{..f.wheel(),penRadius:Some(-1f64)};
    let gears=f.Gears{..f.gears(),fixedTeeth:2,rollingTeeth:2};
    let dense=f.Gears{..f.gears(),fixedTeeth:32,rollingTeeth:31};
    return f.archimedeanSpiral(turns,f.defaults())==Err("Curve: invalid spiral dimensions") &&
        f.fermatSpiral(radius,f.defaults())==Err("Curve: invalid spiral dimensions") &&
        f.cycloid(pen,f.defaults())==Err("Curve: invalid cycloid radius, pen radius, turns or phase") &&
        f.hypotrochoid(gears,f.defaults())==Err("Curve: gears need 1–32 teeth and an inside gear must fit the fixed circle") &&
        f.epitrochoid(dense,f.Options{..f.defaults(),segments:Some(24)}).fold(fn(ok)=>false,fn(err)=>true);
}
