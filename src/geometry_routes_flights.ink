module Studio.GeometryRoutesFlights;
import "geometry_routes_guide.ink" as guide;
import "geometry_routes_elevation.ink" as e;
import "geometry_routes_projection.ink" as projection;
import "geometry_routes_sight.ink" as s;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_math.ink" as m;
import "rig.ink" as v;

record Options {profile:e.Options,maxLength:f64,}
record Flight {first:u32,last:u32,}
record Outcome {status:String,work:s.Work,length:f64,points:List<v.Point>,stations:List<f64>,
    distances:List<f64>,flights:List<Flight>,crossings:List<projection.Crossing>,}
pub fn defaults()->Options {return Options{profile:e.defaults(),maxLength:1e7f64};}
fn valid(points:List<p.UV>,start:f64,end:f64,prisms:List<e.Prism>,o:Options)->Bool {
    return hull.ring(points,2,1024) && length(prisms)<=500 && e.heights(start,end,o.profile) &&
        o.profile.maxGrade>1e-9f64 && is_finite(o.maxLength) && o.maxLength>1e-9f64;
}
fn empty(status:String,work:s.Work)->Outcome {
    return Outcome{status:status,work:work,length:0f64,points:[],stations:[],distances:[],flights:[],crossings:[]};
}
record Track {points:Buffer<v.Point>,stations:Buffer<f64>,distances:Buffer<f64>,distance:f64,last:v.Point,}
fn begin(first:v.Point)->Track {
    var points:Buffer<v.Point>=Buffer.empty();
    var stations:Buffer<f64>=Buffer.empty();
    var distances:Buffer<f64>=Buffer.empty();
    return Track{points:points.push(first),stations:stations.push(0f64),distances:distances.push(0f64),distance:0f64,last:first};
}
fn append(leg:guide.Leg,station:f64,y:f64,track:Track)->Track {
    let t=v.sat((station-leg.from)/leg.run);
    let q=if t<=1e-9f64 {leg.a} else {if t>=1f64-1e-9f64 {leg.b} else {cv.mix(leg.a,leg.b,t)}};
    let next=s.point(q,y);
    let dist=track.distance+m.dist(next,track.last);
    return Track{points:track.points.push(next),stations:track.stations.push(station),distances:track.distances.push(dist),distance:dist,last:next};
}
// Merge the ordered profile and guide stations. An interior plan corner
// changes horizontal direction while the fitted grade remains continuous.
record Walk {leg:u32,index:u32,first:u32,track:Track,flights:Buffer<Flight>,}
fn advance(g:guide.Guide,profile:List<p.UV>,state:Walk)->Walk {
    let from=p.get(profile,state.index-1);
    let to=p.get(profile,state.index);
    if to.x-from.x<=1e-9f64 {return Walk{..state,index:state.index+1};}
    let initial=guide.first(g.points);
    let leg=g.legs.at_or(state.leg,guide.leg(initial,initial,0f64));
    let edge=g.stations.at_or(state.leg+1,g.total);
    let corner=state.leg+1<length(g.legs);
    if corner && edge<to.x-1e-9f64 {
        let y=from.y+(to.y-from.y)*(edge-from.x)/(to.x-from.x);
        return Walk{..state,leg:state.leg+1,track:append(leg,edge,y,state.track)};
    }
    let moved=append(leg,to.x,to.y,state.track);
    let last=moved.points.len()-1;
    let link=Flight{first:state.first,last:last};
    let next=if corner && m.abs(edge-to.x)<=1e-9f64 {state.leg+1} else {state.leg};
    return Walk{leg:next,index:state.index+1,first:last,track:moved,flights:state.flights.push(link)};
}
fn lift(g:guide.Guide,start:f64,profile:List<p.UV>,crossings:List<projection.Crossing>,limit0:f64,work:s.Work)->Outcome {
    let initial=Walk{leg:0,index:1,first:0,track:begin(s.point(guide.first(g.points),start)),flights:Buffer.empty()};
    let state=repeat_until(length(g.legs)+length(profile),initial,fn(w)=>w.index>=length(profile),
        fn(i)=>fn(w)=>advance(g,profile,w));
    let track=state.track;
    if track.distance>limit0+1e-9f64 {return empty("unreachable",work);}
    return Outcome{status:"ok",work:work,length:track.distance,points:track.points.freeze(),stations:track.stations.freeze(),
        distances:track.distances.freeze(),flights:state.flights.freeze(),crossings:crossings};
}
pub fn guideElevation(points:List<p.UV>,start:f64,end:f64,prisms:List<e.Prism>,o:Options)->Result<Outcome,String> {
    if !valid(points,start,end,prisms,o) {return Err("Guide elevations need finite XZ vertices, pins, clearance prisms and work limits");}
    let g=guide.prepare(points,"Guide elevations need nonzero spans within the station range")?;
    let scan=projection.project(g,start,end,prisms,o.profile);
    let work=s.Work{pairs:0,tests:scan.tests};
    if scan.status=="budget" || scan.status=="blocked-pin" {return Ok(empty(scan.status,guide.cap(work,o.profile.maxTests)));}
    if scan.status!="" {return Err(scan.status);}
    let control=e.Options{..o.profile,maxTests:o.profile.maxTests-scan.tests};
    let found=e.elevationProfile(g.total,start,end,scan.barriers,control)?;
    let total=guide.cap(guide.add(work,found.work),o.profile.maxTests);
    if found.status!="ok" {return Ok(empty(found.status,total));}
    return Ok(lift(g,start,found.points,scan.crossings,o.maxLength,total));
}
