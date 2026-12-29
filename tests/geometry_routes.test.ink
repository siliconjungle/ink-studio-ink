module Studio.GeometryRoutesTests;
import "../src/geometry_routes.ink" as g;
import "../src/geometry_routes_layout.ink" as l;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

fn up()->v.Point {return v.point(0f64,1f64,0f64);}
fn pt(x:f64,z:f64)->v.Point {return v.point(x,0f64,z);}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-8f64;}
fn orthogonal(at:g.Frame)->Bool {
    return near(v.dot(at.tangent,at.side),0f64) && near(v.dot(at.normal,at.side),0f64) && near(m.len(at.normal),1f64);
}
fn test_polyline()->Bool {
    let top=v.point(3f64,4f64,0f64);
    let route=g.polyline([v.zero(),pt(3f64,0f64),top],up());
    let low=g.sample(route,0.2f64);
    let high=g.sample(route,0.9f64);
    let hit=g.closest(route,v.point(3f64,2f64,1f64));
    return near(route.length,7f64) && route.breaks==[3f64/7f64] && g.sample(route,0f64).point==v.zero() &&
        g.sample(route,1f64).point==top && g.sample(route,3f64/7f64).segment==0 &&
        orthogonal(low) && orthogonal(high) && near(g.closest(route,low.point).t,0.2f64) &&
        near(g.closest(route,high.point).t,0.9f64) && hit.point==v.point(3f64,2f64,0f64) &&
        hit.distance==1f64 && route.bounds.min==v.zero() && route.bounds.max==top;
}
fn test_invalid_queries()->Bool {
    let path=g.polyline([v.zero(),up()],up());
    let bad=v.point(js.nan(),0f64,0f64);
    return g.polyline([v.zero(),v.zero()],up()).error==2 && g.polyline([bad,up()],up()).error==1 &&
        g.polyline([up(),v.zero()],v.zero()).error==1 && g.polyline([up()],up()).error==1 &&
        g.sampleAt(path,js.infinity())==Err("Route sampling needs a finite arc coordinate") &&
        g.project(path,bad)==Err("Route projection needs a finite point") &&
        g.sampleAt(path,-1f64).map(fn(x)=>x.point)==Ok(v.zero()) &&
        g.project(path,v.point(3f64,3f64,0f64)).map(fn(x)=>x.point)==Ok(up());
}
fn square()->List<v.Point> {return [pt(-1f64,-1f64),pt(1f64,-1f64),pt(1f64,1f64),pt(-1f64,1f64)];}
fn test_perimeter()->Bool {
    let start=pt(0f64,-1f64);
    let end=v.point(1f64,1f64,0f64);
    let path=g.perimeter(square(),start,end,0.2f64,"shortest");
    let reverse=[pt(-1f64,1f64),pt(1f64,1f64),pt(1f64,-1f64),pt(-1f64,-1f64)];
    let other=g.perimeter(reverse,start,end,0.2f64,"shortest");
    let long=g.perimeter(square(),start,end,0.2f64,"longest");
    let expected=[pt(0f64,-1.2f64),v.point(1.2f64,0.5f64,-1.2f64),v.point(1.2f64,1f64,0f64)];
    return near(path.length,2.6f64) && path.vertices==expected && other.vertices==expected &&
        long.length>path.length*2f64 && g.sample(long,0f64).point==g.sample(path,0f64).point &&
        g.sample(long,1f64).point==g.sample(path,1f64).point &&
        g.perimeter(square(),start,end,0.2f64,"forward")==path && g.perimeter(square(),start,end,0.2f64,"backward")==long;
}
fn test_perimeter_limits()->Bool {
    let concave=[v.zero(),pt(3f64,0f64),pt(1f64,1f64),pt(3f64,3f64),pt(0f64,3f64)];
    let start=pt(0f64,-1f64);
    let vertical=g.perimeter(square(),start,v.add(start,up()),0f64,"shortest");
    return g.perimeter(concave,v.zero(),pt(0f64,1f64),0f64,"shortest").error==5 &&
        g.perimeter(square(),start,up(),-1f64,"forward").error==1 &&
        g.perimeter(square(),start,up(),0f64,"side").error==1 &&
        g.perimeter(square(),start,start,0f64,"shortest").error==7 &&
        vertical.vertices==[start,v.add(start,up())] && orthogonal(g.sample(vertical,0.5f64));
}
fn rail()->g.Route {return g.polyline([v.zero(),pt(1.2f64,0f64),pt(1.2f64,2.2f64)],up());}
fn interval(part:l.Interval)->Bool {
    let a=part.first;
    let b=part.last;
    let flat=if part.segment==0 {a.z==0f64 && b.z==0f64} else {a.x==1.2f64 && b.x==1.2f64};
    return flat && near(m.dist(a,b),part.length) && near(part.size,part.length+0.08f64) &&
        m.dist(part.frame.point,v.scale(v.add(a,b),0.5f64))<1e-10f64;
}
fn test_layout()->Bool {
    let route=rail();
    let parts=l.layout(route,l.Options{..l.defaults(0.78f64),key:"rail",gap:0.08f64}).fold(fn(rows)=>rows,fn(err)=>[]);
    let total=foldl(parts,0f64,fn(row)=>fn(s)=>s+row.size);
    let keys=parts.map(fn(row)=>row.key);
    return near(total,route.length) && keys==["[\"rail\",0,0]","[\"rail\",0,1]","[\"rail\",1,0]","[\"rail\",1,1]","[\"rail\",1,2]"] &&
        foldl(parts,true,fn(part)=>fn(ok)=>ok && interval(part));
}
fn test_clipped_layout()->Bool {
    let o=l.Options{..l.defaults(0.6f64),key:"a\"b",from:0.5f64,distribution:"floor"};
    let floorRows=l.layout(rail(),o).fold(fn(rows)=>rows,fn(e)=>[]);
    let merged=l.layout(rail(),l.Options{..o,preserveCorners:false,distribution:"round"}).fold(fn(rows)=>rows,fn(e)=>[]);
    return floorRows.map(fn(row)=>row.key)==["[\"a\\\"b\",1,0]","[\"a\\\"b\",1,1]"] &&
        length(merged)==3 && merged.map(fn(row)=>row.segment)==[0,0,0];
}
fn test_layout_limits()->Bool {
    let path=rail();
    let o=l.defaults(1f64);
    let bad=l.Options{..l.defaults(0.000001f64),budget:12};
    return l.layout(path,bad)==Err("Route layout exceeds its interval budget") &&
        l.layout(path,l.Options{..o,gap:1f64})==Err("Route gap must leave a positive piece length") &&
        l.layout(path,l.Options{..o,distribution:"top"}).fold(fn(x)=>false,fn(e)=>true) &&
        l.layout(g.Route{..path,breaks:[0.5f64,0.5f64]},o)==Err("Route breaks must be ordered internal arc coordinates") &&
        l.layout(path,l.Options{..o,budget:4})==Err("Route layout exceeds its interval budget");
}
// p13-flexible-spans for [0,3,0] to [4,4,0] with sag .65.
// Constants are the solved gravity-plane parameters of that fixture.
fn hanging(t:f64)->g.Frame {
    let a=3.261057623468198f64;
    let x0=1.2405695890120962f64;
    let u=js.asinh(-0.38966167266032875f64+t*4.3714305066821275f64/a);
    let y=3f64+2f64*a*js.sinh((u-x0/a)/2f64)*js.sinh((u+x0/a)/2f64);
    let tangent=m.unit(v.point(1f64,js.sinh(u),0f64));
    let side=pt(0f64,-1f64);
    return g.Frame{point:v.point(x0+a*u,y,0f64),tangent:tangent,side:side,normal:m.unit(v.cross(side,tangent)),t:t,segment:0,distance:0f64};
}
fn test_catenary_layout()->Bool {
    let size=4.3714305066821275f64;
    let o=l.Options{..l.defaults(0.5f64),gap:0.03f64,from:0.25f64,to:0.75f64};
    let rows=l.sampled(size,[],fn(t)=>hanging(t),o).fold(fn(x)=>x,fn(err)=>[]);
    let points=rows.map(fn(row)=>row.frame.point);
    let total=foldl(rows,0f64,fn(x)=>fn(s)=>s+x.size);
    return near(total,size/2f64) && length(rows)==5 &&
        m.dist(points.at_or(0,v.zero()),v.point(1.2812885147207118f64,2.7614263291412646f64,0f64))<1e-12f64 &&
        m.dist(points.at_or(4,v.zero()),v.point(2.9504320325405384f64,3.219800406796226f64,0f64))<1e-12f64;
}
