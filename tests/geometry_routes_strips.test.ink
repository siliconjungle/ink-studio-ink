module Studio.GeometryRoutesStripsTests;
import "../src/geometry_routes_strips.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn q(x:f64,z:f64)->p.UV {return p.uv(x,z);}
fn rect(x:f64,z:f64,a:f64,b:f64)->List<p.UV> {return [q(x,z),q(a,z),q(a,b),q(x,b)];}
fn test_strip_reversal()->Bool {
    let a=q(1f64,2f64);
    let b=q(4f64,2f64);
    let next=t.stripFootprint(a,b,0.5f64,0.25f64).fold(fn(vs)=>vs,fn(err)=>[]);
    let previous=t.stripFootprint(b,a,0.5f64,0.25f64);
    return next==rect(0.75f64,1.5f64,4.25f64,2.5f64) &&
        previous==Ok(next.drop(2).concat(next.take(2))) && t.stripFootprint(a,a,0.5f64,0f64)==Ok([]) &&
        t.stripFootprint(a,b,0.5f64,-0.1f64)==Err("Strip footprints need finite endpoints, positive width and nonnegative extension");
}
fn test_strip_extremes()->Bool {
    let a=q(-1e308f64,0f64);
    let b=q(1e308f64,0f64);
    let c=q(1e308f64,10f64);
    return t.stripFootprint(a,b,1f64,0f64)==Err("Strip distances must be finite") &&
        t.stripFootprint(b,c,1e308f64,0f64)==Err("Strip points must be finite") &&
        t.stripFootprint(a,b,0f64,0f64).fold(fn(points)=>false,fn(err)=>true) &&
        t.stripFootprint(a,b,js.nan(),0f64).fold(fn(points)=>false,fn(err)=>true);
}
fn before()->p.UV {return q(0f64,3f64);}
fn center()->p.UV {return q(2f64,3f64);}
fn after()->p.UV {return q(2f64,5f64);}
fn unwrap(value:Result<Option<t.Join>,String>)->t.Join {
    return value.fold(fn(x)=>x,fn(err)=>None).fold(fn(join)=>join,fn(u)=>t.Join{center:center(),normal:center(),exterior:[]});
}
fn roundJoin()->t.Join {return unwrap(t.stripJoin(before(),center(),after(),1f64,t.defaultArc()));}
fn onArc(point:p.UV)->Bool {
    return point.x>=2f64-1e-8f64 && point.y<=3f64+1e-8f64 && m.abs(t.distance(point,center())-1f64)<1e-8f64;
}
fn test_join_arc()->Bool {
    let join=unwrap(t.stripJoin(before(),center(),after(),1f64,t.defaultArc()));
    let bevel=unwrap(t.stripJoin(before(),center(),after(),1f64,3.141592653589793f64));
    let fine=unwrap(t.stripJoin(before(),center(),after(),1f64,0.04908738521234052f64));
    return length(join.exterior)==6 && p.get(join.exterior,0)==center() &&
        t.distance(p.get(join.exterior,1),q(2f64,2f64))<1e-8f64 &&
        t.distance(p.get(join.exterior,5),q(3f64,3f64))<1e-8f64 &&
        foldl(join.exterior.drop(1),true,fn(point)=>fn(ok)=>ok && onArc(point)) &&
        length(bevel.exterior)==3 && length(fine.exterior)==34;
}
fn test_join_partition()->Bool {
    let join=roundJoin();
    let reverse=unwrap(t.stripJoin(after(),center(),before(),1f64,t.defaultArc()));
    let a=rect(0f64,2f64,2f64,4f64);
    let b=rect(1f64,3f64,3f64,5f64);
    let incoming=t.clip(join,a,"incoming");
    let outgoing=t.clip(join,b,"outgoing");
    let far=b.map(fn(row)=>q(row.x+4f64,row.y));
    return t.clip(reverse,a,"outgoing")==incoming && t.clip(reverse,b,"incoming")==outgoing &&
        incoming==Ok([q(0f64,2f64),q(2f64,2f64),center(),q(1f64,4f64),q(0f64,4f64)]) &&
        outgoing==Ok([center(),q(3f64,3f64),q(3f64,5f64),q(1f64,5f64),q(1f64,4f64)]) &&
        t.clip(join,far,"incoming")==Ok([]) && t.clip(join,far,"outgoing")==Ok(far);
}
fn test_join_limits()->Bool {
    let a=q(0f64,0f64);
    let b=q(1f64,0f64);
    let c=q(2f64,0f64);
    let d=t.defaultArc();
    let join=roundJoin();
    let issue:Result<List<p.UV>,String>=Err("Strip clipping needs a finite polygon and an incoming or outgoing side");
    return t.stripJoin(a,b,c,1f64,d)==Ok(None) && t.stripJoin(a,b,a,1f64,d)==Ok(None) &&
        t.stripJoin(b,b,q(1f64,2f64),1f64,d)==Ok(None) &&
        t.stripJoin(before(),center(),after(),0f64,d).fold(fn(j)=>false,fn(err)=>true) &&
        t.stripJoin(a,b,after(),1f64,0.04f64).fold(fn(j)=>false,fn(err)=>true) &&
        t.clip(join,[a,b],"incoming")==issue && t.clip(join,[a,b,c],"left")==issue &&
        t.clip(join,buffer_fill(257,a).freeze(),"outgoing")==issue;
}
fn origin()->v.Point {return v.point(0f64,2f64,0f64);}
fn axis()->v.Point {return v.point(1f64,0.4f64,0f64);}
fn stair()->t.Approach {return t.Approach{point:origin(),direction:v.point(-1f64,-0.8f64,0f64)};}
fn test_landing_cuts()->Bool {
    let side=t.Approach{point:origin(),direction:v.point(0f64,-0.2f64,1f64)};
    let inset=t.Approach{..stair(),point:v.point(-0.5f64,2f64,0f64)};
    let full=t.landingFootprint(origin(),axis(),4f64,2f64,[]);
    let one=t.landingFootprint(origin(),axis(),4f64,2f64,[stair()]);
    let two=t.landingFootprint(origin(),axis(),4f64,2f64,[stair(),side]);
    let shifted=t.landingFootprint(origin(),axis(),4f64,2f64,[inset]);
    return two==Ok(rect(0f64,-2f64,1f64,0f64)) && full==Ok(rect(-1f64,-2f64,1f64,2f64)) &&
        one==Ok(rect(0f64,-2f64,1f64,2f64)) && shifted==Ok(rect(-0.5f64,-2f64,1f64,2f64));
}
fn test_landing_limits()->Bool {
    let reverse=t.Approach{..stair(),direction:v.point(1f64,-0.3f64,0f64)};
    let vertical=v.point(0f64,1f64,0f64);
    let invalid=t.Approach{..stair(),point:v.point(1f64,js.infinity(),0f64)};
    return t.landingFootprint(origin(),axis(),4f64,2f64,[stair(),reverse])==Ok([]) &&
        t.landingFootprint(origin(),vertical,4f64,2f64,[])==Err("Landing directions need a finite horizontal component") &&
        t.landingFootprint(origin(),axis(),4f64,2f64,[invalid])==Err("Landing approaches need finite points") &&
        t.landingFootprint(origin(),axis(),4f64,2f64,buffer_fill(17,stair()).freeze()).fold(fn(r)=>false,fn(err)=>true);
}
