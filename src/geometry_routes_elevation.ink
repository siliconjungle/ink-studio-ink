module Studio.GeometryRoutesElevation;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_sight.ink" as sight;
import "geometry_routes_visibility.ink" as vis;
import "geometry_routes.ink" as route;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;

record Options {minHeight:f64,maxHeight:f64,maxGrade:f64,maxVertices:u32,maxTests:u32,}
record Barrier {from:f64,to:f64,min:f64,max:f64,}
record Profile {points:List<p.UV>,status:String,work:sight.Work,}
record Prism {ring:List<p.UV>,min:f64,max:f64,}
pub fn defaults()->Options {
    return Options{minHeight: -1e6f64,maxHeight:1e6f64,maxGrade:1f64,maxVertices:360,maxTests:350000};
}
fn heights(a:f64,b:f64,o:Options)->Bool {
    return hull.scalar(o.minHeight) && hull.scalar(o.maxHeight) && o.minHeight<o.maxHeight &&
        a>=o.minHeight && a<=o.maxHeight && b>=o.minHeight && b<=o.maxHeight &&
        is_finite(o.maxGrade) && o.maxGrade>0f64 && sight.controls(o.maxVertices,o.maxTests);
}
fn valid(prism:Prism)->Bool {
    return hull.ring(prism.ring,3,4096) && hull.scalar(prism.min) && hull.scalar(prism.max) && prism.max-prism.min>1e-9f64;
}
fn interval(b:Barrier,run:f64)->Bool {
    return hull.scalar(b.from) && hull.scalar(b.to) && hull.scalar(b.min) && hull.scalar(b.max) &&
        b.from>=0f64 && b.to<=run && b.to-b.from>1e-9f64 && b.max-b.min>1e-9f64;
}
fn ring(b:Barrier)->List<p.UV> {
    return [p.uv(b.from,b.max),p.uv(b.to,b.max),p.uv(b.to,b.min),p.uv(b.from,b.min)];
}
// In station space the second coordinate is elevation. Keeping the
// original barrier tops and bottoms lets the edge rule enforce the height
// limits without introducing artificial corners at the clipping planes.
pub fn elevationProfile(run:f64,start:f64,end:f64,barriers:List<Barrier>,o:Options)->Result<Profile,String> {
    if !hull.scalar(run) || run<=1e-9f64 || !heights(start,end,o) || length(barriers)>500 {
        return Err("An elevation profile needs bounded stations, pins and clearance controls");
    }
    if !foldl(barriers,true,fn(b)=>fn(ok)=>ok && interval(b,run)) {
        return Err("Profile barriers need positive station and elevation intervals");
    }
    let active=barriers.filter(fn(b)=>b.max>o.minHeight && b.min<o.maxHeight);
    if 2+4*length(active)>o.maxVertices {return Ok(Profile{points:[],status:"budget",work:sight.zero()});}
    let search=sight.Options{..sight.defaults(),maxVertices:o.maxVertices,maxTests:o.maxTests};
    let rule=sight.Rule{..sight.open(),low:o.minHeight,high:o.maxHeight,grade:o.maxGrade};
    let found=vis.find(route.horizontal(0f64,start),route.horizontal(run,end),active.map(fn(b)=>ring(b)),search,rule)?;
    return Ok(Profile{points:found.points.map(fn(q)=>plan.vec(q)),status:found.status,work:found.work});
}
