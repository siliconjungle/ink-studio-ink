module Studio.GeometryRoutesDetoursTests;
import "../src/geometry_routes_detours.ink" as t;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_routes_convex.ink" as cv;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn box(a:f64,b:f64,c:f64,d:f64)->List<p.UV> {return [q(a,c),q(b,c),q(b,d),q(a,d)];}
fn unwrap(result:Result<t.Outcome,String>)->t.Outcome {return result.fold(fn(x)=>x,fn(err)=>t.empty(err,s.zero()));}
fn work(pairs:u32,tests:u32)->s.Work {return s.Work{pairs:pairs,tests:tests};}
fn guide()->List<p.UV> {
    return [q(-4f64,0.8f64),q(-3f64,0f64),q(-2f64,0f64),q(0f64,0f64),q(2f64,0f64),q(3f64,0f64),q(4f64,1f64)];
}
fn walls()->List<List<p.UV>> {
    return [box(-2.1f64,-1.6f64,-0.3f64,0.62f64),box(1.6f64,2.1f64,-0.3f64,0.62f64)];
}
fn options()->t.Options {
    let reserved=[q(4f64,-3f64),q(4f64,-0.04f64),q(-4f64,-0.04f64),q(-4f64,-3f64)];
    return t.Options{..t.defaults(),reserved:[reserved],lead:0.3f64,maxDeviation:0.75f64};
}
fn blocked(q0:p.UV)->Bool {
    let clear=q0.y>=0.62f64-1e-8f64 || q0.x<= -2.1f64 || q0.x>=2.1f64 || (q0.x>= -1.6f64 && q0.x<=1.6f64);
    return !clear || q0.y< -0.04f64-1e-8f64 || q0.y>0.75f64+1e-8f64;
}
fn valid(points:List<p.UV>,cut:t.Splice)->Bool {
    var ok:Bool=p.get(points,cut.first).y==0f64 && p.get(points,cut.last).y==0f64;
    var high:Bool=false;
    for i in p.indices(cut.last).drop(cut.first) {
        let a=p.get(points,i);
        let b=p.get(points,i+1);
        high=high || a.y==0.62f64;
        for j in 0..41 {ok=ok && !blocked(cv.mix(a,b,f64_from_u32(j)/40f64));}
    }
    return ok && high;
}
fn test_two_repairs()->Bool {
    let result=unwrap(t.guideVisibility(guide(),walls(),options()));
    let blank=t.Splice{from:0f64,to:0f64,first:0,last:0};
    let a=result.splices.at_or(0,blank);
    let b=result.splices.at_or(1,blank);
    let points=result.points;
    return length(result.splices)==2 && result.status=="ok" && result.work==work(50,342) &&
        a.from<a.to && a.to<b.from && b.from<b.to && a.first==2 && a.last==5 && b.first==7 && b.last==10 &&
        points.take(a.first)==guide().take(2) && points.drop(a.last+1).take(1)==[q(0f64,0f64)] && points.drop(b.last+1)==guide().drop(5) &&
        valid(points,a) && valid(points,b) && m.abs(result.length-10.249906469353032f64)<1e-10f64;
}
fn test_preserved()->Bool {
    let untouched=unwrap(t.guideVisibility(guide(),[],options()));
    let short=unwrap(t.guideVisibility(guide(),[],t.Options{..options(),maxLength:8f64}));
    let pin=unwrap(t.guideVisibility([q(-1.9f64,0f64),q(4f64,1f64)],walls().take(1),options()));
    return untouched.points==guide() && untouched.splices==[] && untouched.work==work(0,24) &&
        short.status=="unreachable" && pin.status=="blocked-pin" && pin.work==work(0,39);
}
fn test_limits()->Bool {
    let opts=options();
    let tight=unwrap(t.guideVisibility(guide(),walls(),t.Options{..opts,maxDeviation:0.4f64}));
    let short=unwrap(t.guideVisibility(guide(),walls(),t.Options{..opts,maxLength:10.149906469353032f64}));
    let few=unwrap(t.guideVisibility(guide(),walls(),t.Options{..opts,maxVertices:5}));
    let budget=unwrap(t.guideVisibility(guide(),walls(),t.Options{..opts,maxTests:71}));
    return tight.status=="unreachable" && tight.work==work(10,140) && short.status=="unreachable" && short.work==work(50,342) &&
        few.status=="budget" && few.work==work(0,94) && budget.status=="budget" && budget.work==work(0,71);
}
fn bend()->List<p.UV> {return [q(-2f64,0f64),q(0f64,0f64),q(0f64,3f64),q(2f64,3f64)];}
fn obstacle()->List<List<p.UV>> {return [box(-0.22f64,0.3f64,1f64,2f64)];}
fn corridor(a:p.UV)->f64 {
    let below=js.hypot(a.x-js.min(0f64,js.max(a.x,-2f64)),a.y);
    let vertical=js.hypot(a.x,a.y-js.min(3f64,js.max(a.y,0f64)));
    let above=js.hypot(a.x-js.min(2f64,js.max(a.x,0f64)),a.y-3f64);
    return js.min(below,js.min(vertical,above));
}
fn stays(points:List<p.UV>)->Bool {
    var ok:Bool=true;
    var a:p.UV=p.get(points,0);
    for b in points.drop(1) {
        for i in 0..101 {
            let x=a.x+(b.x-a.x)*f64_from_u32(i)/100f64;
            let y=a.y+(b.y-a.y)*f64_from_u32(i)/100f64;
            ok=ok && corridor(q(x,y))<=0.35f64+1e-8f64;
        }
        a=b;
    }
    return ok;
}
fn test_bent_corridor()->Bool {
    let opts=t.Options{..t.defaults(),lead:3f64,maxDeviation:0.35f64};
    let result=unwrap(t.guideVisibility(bend(),obstacle(),opts));
    let reserved=unwrap(t.guideVisibility(bend(),[],t.Options{..opts,reserved:obstacle()}));
    let zero=unwrap(t.guideVisibility(bend(),obstacle(),t.Options{..opts,lead:0f64}));
    return length(result.points)>4 && result.status=="ok" && result.work==work(26,164) && stays(result.points) &&
        result==reserved && length(result.points)==7 && m.abs(result.length-7.047828117787233f64)<1e-10f64 &&
        zero.status=="unreachable" && zero.work==work(0,29);
}
fn test_bad_geometry()->Bool {
    let invalid="Guide detours need finite pins, convex obstacles, and bounded clearance";
    let short="Guide detours need nonzero spans within the station range";
    let bad="Guide detours need convex obstacle footprints";
    let repeated=guide().take(1).concat(guide());
    let concave=[q(0f64,0f64),q(2f64,0f64),q(1f64,1f64),q(2f64,2f64),q(0f64,2f64)];
    return t.guideVisibility(guide(),[],t.Options{..options(),lead: -1f64})==Err(invalid) &&
        t.guideVisibility(repeated,[],options())==Err(short) && t.guideVisibility(guide(),[guide().take(2)],options())==Err(bad) &&
        t.guideVisibility(guide(),[concave],options())==Err("Prism footprints must be convex");
}
