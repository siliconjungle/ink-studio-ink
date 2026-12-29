module Studio.GeometryRoutesVolumeTests;
import "../src/geometry_routes_volume.ink" as t;
import "../src/geometry_routes_prisms.ink" as c;
import "../src/geometry_routes_elevation.ink" as e;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn pt(x:f64,y:f64,z:f64)->v.Point {return v.point(x,y,z);}
fn box(a:f64,b:f64,z:f64)->List<p.UV> {return [q(a,-z),q(b,-z),q(b,z),q(a,z)];}
fn solid(row:List<p.UV>,lo:f64,hi:f64)->e.Prism {return e.Prism{ring:row,min:lo,max:hi};}
fn opts(lo:f64,hi:f64,grade:f64,len:f64)->c.Options {
    let profile=e.Options{..e.defaults(),minHeight:lo,maxHeight:hi,maxGrade:grade};
    return c.Options{..c.defaults(),profile:profile,maxLength:len};
}
fn unwrap(result:Result<s.Found,String>)->s.Found {return result.fold(fn(x)=>x,fn(err)=>s.result(err,s.zero()));}
fn work(pairs:u32,tests:u32)->s.Work {return s.Work{pairs:pairs,tests:tests};}

fn obstacles()->List<e.Prism> {
    return [solid(box(3f64,4f64,9f64),-1f64,1.5f64),solid(box(6f64,8f64,1.5f64),-1f64,7f64)];
}
fn a()->v.Point {return pt(0f64,0.5f64,0f64);}
fn b()->v.Point {return pt(13f64,0.5f64,0f64);}
fn options()->c.Options {return opts(0.45f64,3f64,0.7f64,15f64);}
fn grade(points:List<v.Point>)->Bool {
    var prev:v.Point=c.first(points);
    var good:Bool=true;
    for next in points.drop(1) {
        let run=js.hypot(next.x-prev.x,next.z-prev.z);
        good=good && m.abs(next.y-prev.y)<=0.7f64*run+1e-9f64;
        prev=next;
    }
    return good;
}
fn test_climb()->Bool {
    let route=unwrap(t.aboveFloor(a(),b(),obstacles(),options(),fn(x,z)=>0.45f64));
    let expected=[a(),pt(3f64,1.5f64,0f64),pt(6f64,1.5f64,-1.5f64),pt(8f64,1.5f64,-1.5f64),b()];
    return route.status=="ok" && route.points==expected && grade(route.points) && route.work==work(83,684);
}
fn solve(profile:e.Options)->s.Found {
    let o=c.Options{..options(),profile:profile};
    return unwrap(t.aboveFloor(a(),b(),obstacles(),o,fn(x,z)=>0.45f64));
}
fn test_limits()->Bool {
    let settings=options().profile;
    let steep=solve(e.Options{..settings,maxGrade:0.1f64});
    let vertex=solve(e.Options{..settings,maxVertices:4});
    let checks=solve(e.Options{..settings,maxTests:5});
    let length0=unwrap(t.prismVisibility(a(),b(),[],c.Options{..options(),maxLength:12f64}));
    return steep.status=="unreachable" && steep.work==work(33,169) && vertex.status=="budget" && vertex.work==work(1,62) &&
        checks.status=="budget" && checks.work==work(0,6) && length0.status=="unreachable" && length0.work==work(0,0);
}
fn test_pins()->Bool {
    let high=unwrap(t.aboveFloor(a(),b(),obstacles(),options(),fn(x,z)=>0.7f64));
    let pin=pt(3.5f64,0.5f64,0f64);
    let inside=unwrap(t.aboveFloor(pin,b(),obstacles(),options(),fn(x,z)=>0.45f64));
    return high.status=="blocked-pin" && high.work==work(0,41) && inside.status=="blocked-pin" && inside.work==work(0,45);
}
fn reverse(a0:f64,b0:f64,z:f64)->List<p.UV> {return [q(a0,-z),q(a0,z),q(b0,z),q(b0,-z)];}
fn test_underpass()->Bool {
    let upper=solid(reverse(3f64,4f64,9f64),0.65f64,8f64);
    let lower=solid(reverse(6f64,8f64,1.5f64),-1f64,8f64);
    let limits=opts(0.3f64,2f64,0.7f64,13f64);
    let start=pt(0f64,1.5f64,0f64);
    let end=pt(12f64,1.5f64,0f64);
    let route=unwrap(t.aboveFloor(start,end,[upper,lower],limits,fn(x,z)=>0.3f64));
    let high=unwrap(t.aboveFloor(start,end,[upper,lower],limits,fn(x,z)=>0.8f64));
    let points=[pt(0f64,1.5f64,0f64),pt(3f64,0.65f64,0f64),pt(6f64,0.65f64,1.5f64),pt(8f64,0.65f64,1.5f64),pt(12f64,1.5f64,0f64)];
    return route.status=="ok" && route.points==points && grade(route.points) && route.work==work(73,604) &&
        high.status=="unreachable" && high.work==work(17,162);
}
fn ridge(x:f64)->f64 {return if m.abs(x)<0.25f64 {1f64} else {0f64};}
fn pass(waypoints:List<v.Point>)->s.Found {
    let profile=e.Options{..e.defaults(),maxVertices:4};
    let o=c.Options{..c.defaults(),profile:profile,waypoints:waypoints};
    return unwrap(t.aboveFloor(pt(-2f64,0f64,0f64),pt(2f64,0f64,0f64),[],o,fn(x,z)=>ridge(x)));
}
fn test_waypoints()->Bool {
    let left=pt(-0.5f64,1f64,0f64);
    let right=pt(0.5f64,1f64,0f64);
    let start=pt(-2f64,0f64,0f64);
    let end=pt(2f64,0f64,0f64);
    let missing=unwrap(t.aboveFloor(start,end,[],c.defaults(),fn(x,z)=>ridge(x)));
    let single=pass([pt(0f64,1.2f64,0f64)]);
    let repeated=pass([left,right,left]);
    return missing.status=="unreachable" && missing.work==work(1,11) && single.work==work(3,34) &&
        single.points==[start,pt(0f64,1.2f64,0f64),end] && repeated.points==[start,left,right,end] && repeated.work==work(6,48);
}
fn test_invalid()->Bool {
    let malformed="Prism routes need convex footprints and positive height intervals";
    let invalid="Prism routes need finite pins, clearance volumes and valid search limits";
    let settings=c.Options{..options(),spacing:0f64};
    let bad=solid(box(1f64,2f64,1f64),0f64,0f64);
    return t.prismVisibility(a(),a(),[],options())==Err(invalid) && t.prismVisibility(a(),b(),[bad],options())==Err(malformed) &&
        t.prismVisibility(a(),b(),[],settings)==Err(invalid) && t.aboveFloor(a(),b(),[],options(),fn(x,z)=>js.nan())==Err("A prism route floor must return an elevation");
}
