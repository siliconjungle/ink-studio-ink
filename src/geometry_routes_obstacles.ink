module Studio.GeometryRoutesObstacles;
import "geometry_routes_convex.ink" as cv;
import "geometry_routes_hull.ink" as hull;
import "geometry_profile.ink" as p;
import "geometry_planes.ink" as sort;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "rig.ink" as v;
import "js_math.ink" as js;

record Polygon {loop:List<p.UV>,box:p.Span,edges:List<cv.Edge>,}
record Hit {blocked:Bool,tests:u32,}
fn hit(blocked:Bool,tests:u32)->Hit {return Hit{blocked:blocked,tests:tests};}
fn span(a:p.UV,b:p.UV)->f64 {return sqrt(cv.squared(a,b));}
fn near(a:p.UV,b:p.UV)->Bool {return cv.squared(a,b)<=1e-18f64;}
fn vertexBudget()->String {return "Visibility graph exceeds its vertex budget";}
fn shape(row:List<p.UV>,maxVertices:u32,used:u32)->Result<Polygon,String> {
    if !hull.ring(row,3,maxVertices+1) {return Err("Visibility obstacles must be simple polygons with at least three XZ points");}
    let n=length(row);
    let loop=if near(p.get(row,0),p.get(row,n-1)) {row.take(n-1)} else {row};
    let area=plan.area(loop);
    let sign=js.sign(area);
    var convex:Bool=true;
    var valid:Bool=length(loop)>=3 && m.abs(area)>1e-9f64;
    var box:p.Span=cv.bounds(p.get(loop,0),p.get(loop,0));
    var edges:Buffer<cv.Edge>=Buffer.empty();
    var i:u32=0;
    for a in loop {
        let b=plan.next(loop,i);
        let d=plan.sub(b,a);
        valid=valid && !near(a,b);
        convex=convex && p.turn(a,b,plan.next(loop,i+1))*sign>=0f64;
        if valid && convex {
            let scale=sign/plan.size(d);
            edges=edges.push(cv.Edge{point:a,normal:p.uv(-d.y*scale,d.x*scale)});
        }
        box=cv.extend(box,a);
        i=i+1;
    }
    if !valid {return Err("Visibility obstacles need a nondegenerate boundary");}
    if used+length(loop)>maxVertices {return Err(vertexBudget());}
    let normals=if convex {edges.freeze()} else {[]};
    return Ok(Polygon{loop:loop,box:box,edges:normals});
}
fn convexHit(a:p.UV,b:p.UV,edges:List<cv.Edge>,prior:u32,limit0:u32)->Hit {
    let clipped=cv.interval(a,b,edges,cv.interval0(),1e-9f64,prior,limit0);
    return hit(cv.intersects(clipped.span),clipped.tests);
}
fn inside(pt:p.UV,polygon:Polygon,prior:u32,limit0:u32)->Hit {
    if !cv.bounded(pt,polygon.box) {return hit(false,prior);}
    if length(polygon.edges)>0 {return convexHit(pt,pt,polygon.edges,prior,limit0);}
    var odd:Bool=false;
    var border:Bool=false;
    var tests:u32=prior;
    var i:u32=0;
    for a in polygon.loop {
        if !border && tests<=limit0 {
            tests=tests+1;
            let b=plan.next(polygon.loop,i);
            border=m.abs(p.turn(a,b,pt))<=1e-9f64*span(a,b) && cv.bounded(pt,cv.bounds(a,b));
            if (a.y>pt.y)!=(b.y>pt.y) && pt.x<a.x+(pt.y-a.y)*(b.x-a.x)/(b.y-a.y) {odd=!odd;}
        }
        i=i+1;
    }
    return hit(odd && !border,tests);
}
fn anyInside(pt:p.UV,polygons:List<Polygon>,prior:u32,limit0:u32)->Hit {
    var state:Hit=hit(false,prior);
    for polygon in polygons {
        if !state.blocked && state.tests<=limit0 {state=inside(pt,polygon,state.tests,limit0);}
    }
    return state;
}
// Partition at crossings and at both ends of collinear overlaps. The
// midpoint of each open interval then has a constant inside/outside result.
fn parameters(a:p.UV,delta:p.UV,sq:f64,c:p.UV,d:p.UV,out:Buffer<f64>)->Buffer<f64> {
    let edge=plan.sub(d,c);
    let rel=plan.sub(c,a);
    let determinant=plan.cross(delta,edge);
    if m.abs(determinant)>1e-9f64*sqrt(sq*plan.dot(edge,edge)) {
        let t=plan.cross(rel,edge)/determinant;
        let u=plan.cross(rel,delta)/determinant;
        return if t>0f64 && t<1f64 && u>= -1e-9f64 && u<=1f64+1e-9f64 {out.push(t)} else {out};
    }
    if m.abs(plan.cross(delta,rel))<=1e-9f64*sqrt(sq) {
        let first=v.sat(plan.dot(rel,delta)/sq);
        let last=v.sat(plan.dot(plan.sub(d,a),delta)/sq);
        return out.push(first).push(last);
    }
    return out;
}
fn concave(a:p.UV,b:p.UV,polygon:Polygon,prior:u32,limit0:u32)->Hit {
    if prior+length(polygon.loop)>limit0 {return hit(false,limit0+1);}
    let delta=plan.sub(b,a);
    let sq=plan.dot(delta,delta);
    var cuts:Buffer<f64>=Buffer.empty();
    cuts=cuts.push(0f64).push(1f64);
    var i:u32=0;
    for c in polygon.loop {
        cuts=parameters(a,delta,sq,c,plan.next(polygon.loop,i),cuts);
        i=i+1;
    }
    let stops=cuts.freeze();
    var state:Hit=hit(false,prior+length(polygon.loop));
    var previous:f64=0f64;
    for id in sort.order(stops) {
        let t=stops.at_or(id,0f64);
        if t-previous>1e-9f64 && !state.blocked && state.tests<=limit0 {
            state=inside(cv.mix(a,b,(previous+t)/2f64),polygon,state.tests,limit0);
        }
        previous=t;
    }
    return state;
}
fn member(ids:List<u32>,i:u32)->Bool {return foldl(ids,false,fn(j)=>fn(ok)=>ok || i==j);}
fn blocked(a:p.UV,b:p.UV,polygons:List<Polygon>,bypass:List<u32>,prior:u32,limit0:u32)->Hit {
    if near(a,b) {return anyInside(a,polygons,prior,limit0);}
    let box=cv.bounds(a,b);
    var state:Hit=hit(false,prior);
    var i:u32=0;
    for polygon in polygons {
        if !state.blocked && state.tests<=limit0 && !member(bypass,i) && cv.overlap(box,polygon.box) {
            state=if length(polygon.edges)>0 {convexHit(a,b,polygon.edges,state.tests,limit0)}
                else {concave(a,b,polygon,state.tests,limit0)};
        }
        i=i+1;
    }
    return state;
}
