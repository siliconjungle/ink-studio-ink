module Studio.GeometryRoutesStationsTests;
import "../src/geometry_routes_stations.ink" as t;
import "../src/geometry_routes.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/geometry_profile.ink" as p;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;

fn q(x:f64,d:f64)->v.Point {return v.point(x,0f64,d);}
fn keys()->List<p.UV> {return [p.uv(1f64,4f64),p.uv(6f64,6f64),p.uv(12f64,4f64)];}
fn square()->List<v.Point> {return [v.zero(),q(0f64,5f64),q(5f64,5f64),q(5f64,0f64),v.zero()];}
fn path(points:List<v.Point>,width:List<p.UV>)->Result<t.Track,String> {
    let line=r.polyline(points,r.upward());
    return t.track(line.length,Some(points),width,None,fn(x)=>r.sample(line,x).point);
}
fn unwrap(raw:Result<t.Track,String>)->t.Track {
    return raw.fold(fn(row)=>row,fn(e)=>t.Track{length:0f64,rows:[]});
}
fn sample(raw:Result<t.Sample,String>)->t.Sample {
    return raw.fold(fn(s)=>s,fn(e)=>t.Sample{point:v.zero(),width:0f64,distance:0f64});
}
fn test_closed()->Bool {
    let road=unwrap(path(square(),keys()));
    let a=sample(t.sample(road,-3f64,2f64,0f64));
    let b=sample(t.sample(road,3f64,2f64,0f64));
    let c=sample(t.sample(road,7f64,2f64,0f64));
    let d=sample(t.sample(road,22f64,2f64,0f64));
    return road.length==20f64 && length(road.rows)==8 && a.point==q(2f64,2f64) && a.point==d.point &&
        a.distance==0f64 && d.distance==20f64 && b.width==4.8f64 && m.dist(b.point,q(2f64,1.8333333333333333f64))<1e-12f64 &&
        m.dist(c.point,q(1.5882352941176472f64,3f64))<1e-12f64 && c.width==5.666666666666667f64;
}
fn curve(x:f64)->v.Point {return v.point(x*x*4f64,x*1.5f64,20f64*x);}
fn test_callable()->Bool {
    let road=unwrap(t.track(20f64,None,keys(),None,fn(x)=>curve(x)));
    let a=sample(t.sample(road,0.5f64,2f64,0f64));
    let b=sample(t.sample(road,6f64,2f64,0f64));
    let c=sample(t.sample(road,20f64,2f64,0f64));
    return length(road.rows)==132 && m.dist(a.point,v.point(2.0024399495769165f64,0.0375f64,0.4800010741230801f64))<1e-12f64 &&
        m.dist(b.point,v.point(2.3457175556276675f64,0.45f64,5.761403768511618f64))<1e-12f64 && b.width==6f64 &&
        m.dist(c.point,v.point(5.857952747489595f64,1.5f64,19.259721952172114f64))<1e-12f64 && c.width==4f64;
}
fn test_capped_miter()->Bool {
    let road=unwrap(path([v.zero(),q(0f64,5f64),q(0.1f64,0f64)],[p.uv(0f64,6f64)]));
    let corner=sample(t.sample(road,5f64,2f64,0f64));
    return m.dist(corner.point,q(0.0399940015495133f64,1.0001999450172447f64))<1e-12f64 &&
        m.abs(m.dist(corner.point,q(0f64,5f64))-4f64)<1e-12f64;
}
fn test_rejections()->Bool {
    let constant=[p.uv(0f64,4f64)];
    let reversed=path([v.zero(),q(0f64,1f64),v.zero()],constant);
    let vertical=path([v.zero(),v.point(0f64,2f64,0f64)],constant);
    let badSeam=path(square(),[p.uv(0f64,4f64),p.uv(2f64,5f64)]);
    let badPoint=t.track(2f64,None,constant,None,fn(x)=>q(js.nan(),x));
    return reversed==Err("Projected route: a route cannot reverse direction at a single station") &&
        vertical==Err("Projected route: each segment needs a horizontal heading") &&
        badSeam==Err("Projected route: a closed route needs matching widths at its seam") &&
        badPoint==Err("Projected route: path samples must return finite XYZ points");
}
fn test_interval_limits()->Bool {
    let constant=[p.uv(0f64,4f64)];
    let tight=constant.concat([p.uv(0.375f64,5f64)]);
    let almost=constant.concat([p.uv(1e-10f64,5f64),p.uv(5f64+1e-10f64,4f64)]);
    let a=t.track(10f64,None,constant,Some(10f64/4096f64),fn(x)=>q(0f64,10f64*x));
    let b=t.track(10f64,None,tight,Some(10f64/4096f64),fn(x)=>q(0f64,10f64*x));
    let c=t.track(10f64,None,constant,Some(10f64/4097f64),fn(x)=>q(0f64,10f64*x));
    let merged=t.track(10f64,None,almost,Some(5f64),fn(x)=>q(0f64,10f64*x));
    return length(unwrap(a).rows)==4097 && length(unwrap(merged).rows)==3 &&
        b==Err("Projected route: a route can have up to 4096 segments") &&
        c==Err("Projected route: segment spacing exceeds the route budget");
}
fn test_width_limits()->Bool {
    let keys=p.indices(4096).map(fn(i)=>p.uv(f64_from_u32(i),1f64+f64_from_u32(i)));
    let line=[v.zero(),q(0f64,4096f64)];
    let full=unwrap(t.track(4096f64,Some(line),keys,None,fn(x)=>q(0f64,4096f64*x)));
    let extra=t.track(4096f64,Some(line),keys.concat([p.uv(4096f64,4097f64)]),None,fn(x)=>v.zero());
    return length(full.rows)==4097 && sample(t.sample(full,4095.5f64,0f64,0f64)).width==4096f64 && sample(t.sample(full,2047.5f64,0f64,0f64)).width==2048.5f64 &&
        extra==Err("Projected route: width needs positive values at increasing distances");
}
