module Studio.GeometryRoutesElevationTests;
import "../src/geometry_routes_elevation.ink" as t;
import "../src/geometry_routes_sight.ink" as s;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;

fn barrier(a:f64,b:f64,lo:f64,hi:f64)->t.Barrier {return t.Barrier{from:a,to:b,min:lo,max:hi};}
fn unwrap(result:Result<t.Profile,String>)->t.Profile {
    return result.fold(fn(x)=>x,fn(err)=>t.Profile{status:"invalid",work:s.zero(),points:[]});
}
fn gate()->List<t.Barrier> {return [barrier(4f64,6f64,0.2f64,1.5f64)];}
fn settings()->t.Options {return t.Options{..t.defaults(),minHeight:0.35f64,maxGrade:0.25f64};}
fn path(height:f64)->List<p.UV> {
    return [p.uv(0f64,0.6f64),p.uv(4f64,height),p.uv(6f64,height),p.uv(10f64,0.6f64)];
}
fn test_over_and_under()->Bool {
    let over=unwrap(t.elevationProfile(10f64,0.6f64,0.6f64,gate(),settings()));
    let low=t.Options{..settings(),minHeight:0.1f64};
    let under=unwrap(t.elevationProfile(10f64,0.6f64,0.6f64,gate(),low));
    return over.points==path(1.5f64) && under.points==path(0.2f64) && over.status=="ok" && under.status=="ok" &&
        over.work==s.Work{pairs:13,tests:45} && under.work==s.Work{pairs:11,tests:39};
}
fn test_infeasible()->Bool {
    let low=t.Options{..settings(),maxGrade:0.1f64};
    let budget=t.Options{..settings(),maxVertices:5};
    let steep=unwrap(t.elevationProfile(10f64,0.6f64,0.6f64,gate(),low));
    let limited=unwrap(t.elevationProfile(10f64,0.6f64,0.6f64,gate(),budget));
    let empty=unwrap(t.elevationProfile(2f64,0.5f64,0.8f64,[],low));
    return steep.status=="unreachable" && steep.work==s.Work{pairs:6,tests:24} && limited.status=="budget" &&
        limited.work==s.zero() && empty.status=="unreachable" && empty.work==s.Work{pairs:2,tests:0};
}
fn safe(a:p.UV,b:p.UV,wall:t.Barrier)->Bool {
    let start=js.max(a.x,wall.from)+0.01f64;
    let end=js.min(b.x,wall.to);
    var ok:Bool=true;
    for i in 0..201 {
        let x=start+f64_from_u32(i)*0.02f64;
        if x<end {
            let y=a.y+(x-a.x)/(b.x-a.x)*(b.y-a.y);
            ok=ok && (y<=wall.min+1e-9f64 || y>=wall.max-1e-9f64);
        }
    }
    return ok;
}
fn admissible(points:List<p.UV>,walls:List<t.Barrier>)->Bool {
    var a:p.UV=p.get(points,0);
    var ok:Bool=true;
    for b in points.drop(1) {
        ok=ok && b.x>a.x && m.abs(b.y-a.y)<=0.35f64*(b.x-a.x)+1e-9f64;
        for wall in walls {ok=ok && safe(a,b,wall);}
        a=b;
    }
    return ok;
}
fn test_overlap()->Bool {
    let walls=[barrier(3f64,7f64,-1f64,1.15f64),barrier(4f64,8f64,1.5f64,3f64)];
    let o=t.Options{..t.defaults(),minHeight:0.4f64,maxHeight:2f64,maxGrade:0.35f64};
    let fitted=unwrap(t.elevationProfile(12f64,0.55f64,0.9f64,walls,o));
    let expected=[p.uv(0f64,0.55f64),p.uv(3f64,1.15f64),p.uv(7f64,1.15f64),p.uv(12f64,0.9f64)];
    return fitted.status=="ok" && fitted.points==expected && fitted.work==s.Work{pairs:22,tests:96} && admissible(fitted.points,walls);
}
fn test_boundary()->Bool {
    let o=t.Options{..t.defaults(),minHeight:0.5f64,maxHeight:0.8f64,maxVertices:2};
    let walls=[barrier(0f64,1f64,0f64,0.5f64),barrier(1f64,2f64,0.8f64,2f64)];
    let flat=unwrap(t.elevationProfile(2f64,0.5f64,0.8f64,walls,o));
    let tangent=unwrap(t.elevationProfile(2f64,0.5f64,0.8f64,[barrier(0f64,1f64,0.5f64,1f64)],t.defaults()));
    return flat.points==[p.uv(0f64,0.5f64),p.uv(2f64,0.8f64)] && flat.work==s.Work{pairs:1,tests:0} &&
        tangent.points==[p.uv(0f64,0.5f64),p.uv(1f64,0.5f64),p.uv(2f64,0.8f64)] && tangent.work==s.Work{pairs:12,tests:45};
}
fn test_invalid()->Bool {
    let o=t.defaults();
    let msg="An elevation profile needs bounded stations, pins and clearance controls";
    let bad="Profile barriers need positive station and elevation intervals";
    return t.elevationProfile(0f64,0f64,0f64,[],o)==Err(msg) && t.elevationProfile(2f64,0f64,js.nan(),[],o)==Err(msg) &&
        t.elevationProfile(2f64,0f64,0f64,[],t.Options{..o,maxGrade:0f64})==Err(msg) &&
        t.elevationProfile(2f64,0f64,0f64,gate(),o)==Err(bad) &&
        t.elevationProfile(2f64,0f64,0f64,[barrier(0f64,1f64,3f64,3f64)],o)==Err(bad);
}
