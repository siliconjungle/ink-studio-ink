module Studio.GeometryRoutesProfile;
import "geometry_routes_hull.ink" as hull;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_sections.ink" as sec;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "js_math.ink" as js;
import "rig.ink" as v;

// Work in the two endpoint heights. Even with zero grade the feasible
// set can be a segment, and a tight chart can leave only one point.
record Options {section:sec.Section,minHeight:f64,maxHeight:f64,maxGrade:f64,clearance:f64,}
record Profile {heights:List<p.UV>,}
record Plane {a:f64,b:f64,c:f64,}
fn offset(plane:Plane,q:p.UV)->f64 {return plane.a*q.x+plane.b*q.y+plane.c;}
fn push(rows:Buffer<p.UV>,q:p.UV)->Buffer<p.UV> {
    let n=rows.len();
    if n==0 || cv.squared(q,rows.at_or(n-1,q))>1e-18f64 {return rows.push(q);}
    return rows;
}
fn clip(poly:List<p.UV>,plane:Plane)->List<p.UV> {
    var rows:Buffer<p.UV>=Buffer.empty();
    var i:u32=0;
    for q in poly {
        let next=plan.next(poly,i);
        let first=offset(plane,q);
        let last=offset(plane,next);
        if first>= -1e-9f64 {rows=push(rows,q);}
        if (first>= -1e-9f64)!=(last>= -1e-9f64) {
            rows=push(rows,cv.mix(q,next,v.sat(first/(first-last))));
        }
        i=i+1;
    }
    let points=rows.freeze();
    let n=length(points);
    if n>1 && cv.squared(p.get(points,0),p.get(points,n-1))<=1e-18f64 {return points.take(n-1);}
    return points;
}
fn grade(low:f64,high:f64,rise:f64)->List<p.UV> {
    let box=[p.uv(low,low),p.uv(high,low),p.uv(high,high),p.uv(low,high)];
    let first=clip(box,Plane{a: -1f64,b:1f64,c:rise});
    return clip(first,Plane{a:1f64,b: -1f64,c:rise});
}
record Site {q:v.Point,raised:v.Point,end:Bool,}
fn sites(a:p.UV,b:p.UV,bands:List<sec.Band>,run:f64)->List<Site> {
    let d=plan.sub(b,a);
    var points:Buffer<Site>=Buffer.empty();
    for end in [false,true] {
        let pt=if end {b} else {a};
        for band in bands {
            for u in [band.lateral.low,band.lateral.high] {
                for y in [band.vertical.low,band.vertical.high] {
                    let q=v.point(pt.x-u*d.y/run,y,pt.y+u*d.x/run);
                    points=points.push(Site{q:q,raised:v.point(q.x,y+1f64,q.z),end:end});
                }
            }
        }
    }
    return points.freeze();
}
record Chart {edges:List<cv.Edge>,clearance:f64,}
record Program {sites:List<Site>,chart:Chart,polygon:List<p.UV>,}
fn prepare(profile:List<p.UV>,start:p.UV,end:p.UV,o:Options)->Result<Program,String> {
    if !hull.ring(profile,3,256) || !hull.valid(start) || !hull.valid(end) ||
        !hull.scalar(o.minHeight) || !hull.scalar(o.maxHeight) || o.minHeight>=o.maxHeight ||
        !sec.nonnegative(o.maxGrade) || !sec.nonnegative(o.clearance) {
        return Err("A profile section needs a convex contour, affine chart and bounded sweep dimensions");
    }
    let bands=sec.values(o.section)?;
    let run=plan.size(plan.sub(end,start));
    if run<=1e-9f64 {return Err("A profile section needs a nonzero horizontal run");}
    let checked=cv.convexRing(profile,65536);
    if checked.issue!="" {return Err(checked.issue);}
    let chart=Chart{edges:checked.ring.edges,clearance:o.clearance};
    let poly=grade(o.minHeight,o.maxHeight,o.maxGrade*run);
    return Ok(Program{sites:sites(start,end,bands,run),chart:chart,polygon:poly});
}
record State {polygon:List<p.UV>,error:Bool,}
fn restrict(chart:Chart,state:State,end:Bool,a:p.UV,b:p.UV)->State {
    if state.error || length(state.polygon)==0 {return state;}
    if !hull.valid(a) || !hull.valid(b) {return State{..state,error:true};}
    let shift=plan.sub(b,a);
    var poly:List<p.UV>=state.polygon;
    for edge in chart.edges {
        if length(poly)>0 {
            let k=plan.dot(edge.normal,shift);
            let c=cv.distance(edge,a)-chart.clearance;
            let plane=if end {Plane{a:0f64,b:k,c:c}} else {Plane{a:k,b:0f64,c:c}};
            poly=clip(poly,plane);
        }
    }
    return State{polygon:poly,error:false};
}
fn result(state:State)->Result<Option<Profile>,String> {
    if state.error {return Err("A profile section chart must return finite planar coordinates");}
    if length(state.polygon)==0 {return Ok(None);}
    return Ok(Some(Profile{heights:state.polygon}));
}
pub fn profileSection(profile:List<p.UV>,start:p.UV,end:p.UV,o:Options,project:fn(v.Point)->p.UV)->Result<Option<Profile>,String> {
    let program=prepare(profile,start,end,o)?;
    let initial=State{polygon:program.polygon,error:false};
    return result(foldl(program.sites,initial,fn(site)=>fn(w)=>restrict(program.chart,w,site.end,project(site.q),project(site.raised))));
}
pub fn closest(profile:Profile,target:p.UV)->Result<p.UV,String> {
    if !hull.valid(target) || length(profile.heights)==0 {return Err("Profile section heights must be finite");}
    let poly=profile.heights;
    var nearest:p.UV=p.get(poly,0);
    var distance:f64=cv.squared(nearest,target);
    var inside:Bool=plan.area(poly)>1e-18f64;
    var i:u32=0;
    for a in poly {
        let b=plan.next(poly,i);
        let d=cv.squared(a,b);
        if p.turn(a,b,target)< -1e-9f64 {inside=false;}
        if d>1e-18f64 {
            let t=v.sat(plan.dot(plan.sub(target,a),plan.sub(b,a))/d);
            let q=cv.mix(a,b,t);
            let error=cv.squared(q,target);
            if error<distance {nearest=q;distance=error;}
        }
        i=i+1;
    }
    return Ok(if inside {target} else {nearest});
}
