module Studio.GeometryRoutesSweepTests;
import "../src/geometry_routes_sweep.ink" as t;
import "../src/geometry_routes_sections.ink" as c;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn outcome(a:Result<t.Outcome,String>)->t.Outcome {
    return a.fold(fn(x)=>x,fn(err)=>t.Outcome{status:"invalid",samples:0,point:None,clearance:None});
}
fn hit(a:t.Outcome)->v.Point {return a.point.fold(fn(q)=>q,fn(u)=>v.zero());}
fn distance(a:t.Outcome)->f64 {return a.clearance.fold(fn(q)=>q,fn(u)=>js.infinity());}
fn tunnel(pt:v.Point)->f64 {
    if pt.x<1f64 || pt.x>2f64 {return js.infinity();}
    return js.min(0.6f64-m.abs(pt.z),js.min(1.8f64-pt.y,pt.y-0.5f64));
}
fn options(width:f64,above:f64)->t.Options {
    return t.Options{..t.defaults(c.deck(width,0.2f64,above)),spacing:0.1f64,minClearance:0.02f64};
}
fn start()->v.Point {return v.point(0f64,0.8f64,0f64);}
fn end()->v.Point {return v.point(3f64,1.4f64,0f64);}
fn run(o:t.Options)->t.Outcome {return outcome(t.sweep(start(),end(),o,fn(pt)=>tunnel(pt)));}
fn test_tunnel()->Bool {
    let open=run(options(0.5f64,0.35f64));
    let tight=outcome(t.sweep(start(),end(),options(0.65f64,0.35f64),fn(pt)=>tunnel(pt)));
    let roof=run(options(0.5f64,0.9f64));
    let limited=run(t.Options{..options(0.5f64,0.35f64),maxSamples:2});
    return tight.status=="blocked" && tight.samples==1079 && m.abs(hit(tight).z)>=0.5f64 &&
        m.dist(hit(tight),v.point(1.064516129032258f64,0.8129032258064517f64,-0.65f64))<1e-12f64 &&
        m.abs(distance(tight)+0.05f64)<1e-12f64 && open.status=="ok" && open.samples==2464 &&
        roof.status=="blocked" && roof.samples==1463 && hit(roof).y>1.8f64 && limited.status=="budget" && limited.samples==0;
}
fn a()->v.Point {return v.point(-1f64,0.3f64,0f64);}
fn b()->v.Point {return v.point(0f64,0.3f64,0f64);}
fn endCorner()->v.Point {return v.point(0f64,0.3f64,1f64);}
fn points()->List<v.Point> {return [a(),b(),endCorner()];}
fn pillar(pt:v.Point)->f64 {return js.hypot(pt.x-0.25f64,pt.z+0.25f64)-0.08f64;}
fn roundSpec()->t.Options {return t.Options{..t.defaults(c.deck(0.4f64,0.12f64,0.45f64)),spacing:0.06f64};}
fn oneSide(start0:v.Point,end0:v.Point)->t.Outcome {
    return outcome(t.sweep(start0,end0,roundSpec(),fn(pt)=>pillar(pt)));
}
fn test_exposed_join()->Bool {
    let first=oneSide(a(),b());
    let second=oneSide(b(),endCorner());
    let blocked=outcome(t.sweepPath(points(),roundSpec(),fn(pt)=>pillar(pt)));
    return blocked.status=="blocked" && blocked.samples==3928 && hit(blocked).x>0f64 && hit(blocked).z<0f64 &&
        m.dist(hit(blocked),v.point(0.1911801732453881f64,0.18f64,-0.21232709299354113f64))<1e-12f64 &&
        first.status=="ok" && second.status=="ok" && first.samples==2970 && second.samples==2970;
}
fn clear(o:t.Options)->t.Outcome {return outcome(t.sweepPath(points(),o,fn(pt)=>js.infinity()));}
fn test_join_budget()->Bool {
    let open=outcome(t.sweepPath(points(),roundSpec(),fn(pt)=>js.infinity()));
    let limited=clear(t.Options{..roundSpec(),maxSamples:open.samples-1});
    let withinJoin=clear(t.Options{..roundSpec(),maxSamples:2982});
    return open.status=="ok" && open.samples==7799 && limited.status=="budget" && limited.samples==4829 &&
        withinJoin.status=="budget" && withinJoin.samples==2981;
}
fn rightRail()->t.Options {
    let deck=c.band(-0.53f64,0.53f64,-0.14f64,0.01f64);
    let rail=c.band(0.33f64,0.48f64,0f64,0.67f64);
    return t.Options{..t.defaults(c.bands([deck,rail])),spacing:0.055f64};
}
fn field(pt:v.Point)->f64 {return js.max(0.64f64-pt.y,pt.z+0.17f64);}
fn forward(o:t.Options)->t.Outcome {return outcome(t.sweep(a(),v.point(1f64,0.4f64,0f64),o,fn(pt)=>field(pt)));}
fn test_one_sided_rail()->Bool {
    let open=forward(rightRail());
    let reversed=outcome(t.sweep(v.point(1f64,0.4f64,0f64),a(),rightRail(),fn(pt)=>field(pt)));
    let limited=forward(t.Options{..rightRail(),maxSamples:open.samples-1});
    return reversed.status=="blocked" && reversed.samples==90 && hit(reversed).z< -0.25f64 &&
        m.dist(hit(reversed),v.point(1f64,0.6576923076923078f64,-0.33f64))<1e-12f64 &&
        open.status=="ok" && open.samples==5320 && limited.status=="budget" && limited.samples==0;
}
fn bend(inside:Bool)->t.Options {
    let deck=c.band(-0.45f64,0.45f64,-0.12f64,0.035f64);
    let rail=if inside {c.band(0.33f64,0.45f64,0f64,0.64f64)} else {c.band(-0.45f64,-0.33f64,0f64,0.64f64)};
    return t.Options{..t.defaults(c.bands([deck,rail])),spacing:0.045f64,maxSamples:24000};
}
fn post(pt:v.Point)->f64 {return js.max(0.58f64-pt.y,js.hypot(pt.x-0.26f64,pt.z+0.26f64)-0.07f64);}
fn outside(x:v.Point,y:v.Point)->t.Outcome {return outcome(t.sweep(x,y,bend(false),fn(pt)=>post(pt)));}
fn test_inside_rail()->Bool {
    let open=outcome(t.sweepPath(points(),bend(true),fn(pt)=>post(pt)));
    return open.status=="ok" && open.samples==11486;
}
fn test_outside_rail()->Bool {
    let one=outside(a(),b());
    let two=outside(b(),endCorner());
    let blocked=outcome(t.sweepPath(points(),bend(false),fn(pt)=>post(pt)));
    return blocked.status=="blocked" && blocked.samples==6574 && hit(blocked).x>0.1f64 &&
        hit(blocked).z< -0.1f64 && hit(blocked).y>0.58f64 && one.status=="ok" && two.status=="ok" &&
        m.dist(hit(blocked),v.point(0.20344014221709672f64,0.5986666666666667f64,-0.24789253053765206f64))<1e-12f64;
}
fn issue(section:c.Section)->String {
    return t.sweep(a(),b(),t.defaults(section),fn(pt)=>js.infinity()).fold(fn(ok)=>"",fn(err)=>err);
}
fn test_section_limits()->Bool {
    let bad=c.band(1f64,-1f64,0f64,0.67f64);
    let invalid=t.sweep(a(),b(),t.defaults(c.bands([bad])),fn(pt)=>0f64);
    return invalid==Err("Route section bands need ordered finite lateral and vertical intervals") &&
        issue(c.bands([]))=="Route section bands need ordered finite lateral and vertical intervals" &&
        issue(c.deck(0.1f64,-1f64,0f64))=="A route section needs finite nonnegative dimensions";
}
fn test_path_limits()->Bool {
    let zero=t.sweepPath([a(),b(),v.zero()],roundSpec(),fn(pt)=>js.infinity());
    let nan=t.sweepPath(points(),roundSpec(),fn(pt)=>js.nan());
    return zero==Err("Swept routes need a nonzero horizontal run") && nan==Err("A clearance field must return a signed distance");
}
