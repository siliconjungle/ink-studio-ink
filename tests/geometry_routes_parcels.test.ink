module Studio.GeometryRoutesParcelsTests;
import "../src/geometry_routes_parcels.ink" as t;
import "../src/geometry_profile.ink" as p;
import "../src/geometry_plans.ink" as plan;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as js;

fn q(x:f64,y:f64)->p.UV {return p.uv(x,y);}
fn block()->List<p.UV> {
    return [q(0f64,0f64),q(8f64,0f64),q(8f64,5f64),q(5f64,5f64),q(5f64,3f64),q(0f64,3f64)];
}
fn unwrap(r:Result<t.Outcome,String>)->t.Outcome {
    return r.fold(fn(x)=>x,fn(err)=>t.Outcome{lots:[],checks:0});
}
fn street(a:f64,b:f64)->List<p.UV> {return [q(a,0f64),q(b,0f64)];}
fn pointsOf(l:t.Lot)->List<p.UV> {
    let empty:List<p.UV>=[];
    return foldl(l.fragments,empty,fn(ring)=>fn(out)=>out.concat(ring));
}
fn contained(l:t.Lot)->Bool {
    let lo=p.get(l.frontage,0).x-1e-8f64;
    let hi=p.get(l.frontage,1).x+1e-8f64;
    let points=pointsOf(l);
    return foldl(points,true,fn(pt)=>fn(ok)=>ok && pt.x>=lo && pt.x<=hi && pt.y>= -1e-8f64 && pt.y<=4f64+1e-8f64);
}
fn test_frontage()->Bool {
    let result=unwrap(t.parcels(block(),t.defaults()));
    let areas=result.lots.map(fn(l)=>l.area);
    let roads=[street(0f64,2f64),street(2f64,4f64),street(4f64,6f64),street(6f64,8f64)];
    return areas==[6f64,6f64,7f64,8f64] && result.lots.map(fn(l)=>l.frontage)==roads &&
        result.lots.map(fn(l)=>length(l.fragments))==[2,2,4,3] && result.checks==16 &&
        foldl(result.lots,true,fn(l)=>fn(ok)=>ok && contained(l));
}
fn test_gaps()->Bool {
    let opts=t.Options{..t.defaults(),gap:0.2f64,minArea:6f64,maxChecks:16};
    let result=unwrap(t.parcels(block(),opts));
    let areas=result.lots.map(fn(l)=>l.area);
    return result.lots.map(fn(l)=>l.id)==["frontage:0:2","frontage:0:3"] && result.checks==16 &&
        result.lots.map(fn(l)=>l.frontage)==[street(4.1f64,5.9f64),street(6.1f64,8f64)] &&
        m.abs(areas.at_or(0,0f64)-6.3f64)<1e-12f64 && m.abs(areas.at_or(1,0f64)-7.6f64)<1e-12f64;
}
fn test_detached()->Bool {
    let poly=[q(0f64,0f64),q(8f64,0f64),q(8f64,1f64),q(1f64,1f64),q(1f64,3f64),q(8f64,3f64),q(8f64,4f64),q(0f64,4f64)];
    let result=unwrap(t.parcels(poly,t.defaults()));
    let areas=result.lots.map(fn(l)=>l.area);
    let upper=result.lots.drop(1).filter(fn(l)=>length(pointsOf(l).filter(fn(pt)=>pt.y>1f64+1e-8f64))>0);
    return result.checks==24 && length(upper)==0 && result.lots.map(fn(l)=>length(l.fragments))==[6,2,2,2] &&
        areas.at_or(0,0f64)==6f64 && length(areas.drop(1).filter(fn(a)=>m.abs(a-2f64)<1e-12f64))==3;
}
fn test_direction()->Bool {
    let side=unwrap(t.parcels(block(),t.Options{..t.defaults(),edge:1,pitch:1.5f64,depth:2f64}));
    let rev=unwrap(t.parcels(plan.reverse(block()),t.Options{..t.defaults(),edge:4}));
    let areas=rev.lots.map(fn(l)=>l.area);
    return side.checks==12 && length(side.lots.filter(fn(l)=>m.abs(l.area-10f64/3f64)<1e-12f64))==3 &&
        rev.lots.map(fn(l)=>l.frontage)==[street(8f64,6f64),street(6f64,4f64),street(4f64,2f64),street(2f64,0f64)] &&
        areas.take(2)==[8f64,7f64] && length(areas.drop(2).filter(fn(a)=>m.abs(a-6f64)<1e-12f64))==2;
}
fn issue(r:Result<t.Outcome,String>)->String {return r.fold(fn(x)=>"",fn(err)=>err);}
fn test_limits()->Bool {
    let opts=t.defaults();
    return issue(t.parcels(block(),t.Options{..opts,maxChecks:15}))=="Parcel subdivision exceeds its comparison budget" &&
        issue(t.parcels(block(),t.Options{..opts,gap:2f64}))=="Parcel joint consumes its frontage" &&
        issue(t.parcels(block(),t.Options{..opts,pitch:0.0001f64}))=="Fitted courses exceed their cell budget or joint width";
}
fn test_invalid()->Bool {
    let opts=t.defaults();
    let msg="Parcels need a block outline, frontage edge, and bounded lot dimensions";
    let zero="Parcel frontage needs an edge and finite block area";
    return issue(t.parcels(block().take(2),opts))==msg && issue(t.parcels(block(),t.Options{..opts,edge:6}))==msg &&
        issue(t.parcels(block(),t.Options{..opts,pitch:0f64}))==msg && issue(t.parcels(block(),t.Options{..opts,gap:js.nan()}))==msg &&
        issue(t.parcels([q(0f64,0f64)].concat(block()),opts))==zero && issue(t.parcels(street(1f64,2f64).concat([q(3f64,0f64)]),opts))==zero;
}
