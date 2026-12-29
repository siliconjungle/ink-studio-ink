module Studio.GeometryRoutesConvex;
import "geometry_profile.ink" as p;
import "geometry_plans.ink" as plan;
import "geometry_math.ink" as m;
import "js_math.ink" as js;

// The visibility and aperture routines share the same signed inward
// normals. Each convexity comparison is part of the caller's work limit.
record Edge {point:p.UV,normal:p.UV,}
record Ring {edges:List<Edge>,box:p.Span,}
record Check {ring:Ring,tests:u32,issue:String,}
fn bounds(a:p.UV,b:p.UV)->p.Span {
    return p.Span{lo:p.uv(js.min(a.x,b.x),js.min(a.y,b.y)),hi:p.uv(js.max(a.x,b.x),js.max(a.y,b.y))};
}
fn extend(box:p.Span,q:p.UV)->p.Span {
    return p.Span{lo:p.uv(js.min(box.lo.x,q.x),js.min(box.lo.y,q.y)),
        hi:p.uv(js.max(box.hi.x,q.x),js.max(box.hi.y,q.y))};
}
fn distance(edge:Edge,q:p.UV)->f64 {return plan.dot(edge.normal,plan.sub(q,edge.point));}
record Tally {tests:u32,issue:String,}
fn compare(points:List<p.UV>,edge:Edge,limit0:u32,prior:u32)->Tally {
    var tests:u32=prior;
    var issue:String="";
    for q in points {
        if issue=="" {
            tests=tests+1;
            if tests>limit0 {issue="budget";}
            else {if distance(edge,q)< -1e-9f64 {issue="Prism footprints must be convex";}}
        }
    }
    return Tally{tests:tests,issue:issue};
}
fn convexRing(points:List<p.UV>,limit0:u32)->Check {
    let area=plan.area(points);
    let sign=js.sign(area);
    var issue:String=if m.abs(area)<=1e-9f64 {"Prism footprints need positive area"} else {""};
    var edges:Buffer<Edge>=Buffer.empty();
    var box:p.Span=bounds(p.get(points,0),p.get(points,0));
    var tests:u32=0;
    var i:u32=0;
    for point in points {
        if issue=="" {
            let d=plan.sub(plan.next(points,i),point);
            let len=plan.size(d);
            if len<=1e-9f64 {issue="Prism footprints need distinct successive points";}
            else {
                let normal=p.uv(-d.y*sign/len,d.x*sign/len);
                let edge=Edge{point:point,normal:normal};
                let checked=compare(points,edge,limit0,tests);
                tests=checked.tests;
                issue=checked.issue;
                edges=edges.push(edge);
                box=extend(box,point);
            }
        }
        i=i+1;
    }
    return Check{ring:Ring{edges:edges.freeze(),box:box},tests:tests,issue:issue};
}
fn squared(a:p.UV,b:p.UV)->f64 {
    let d=plan.sub(b,a);
    return plan.dot(d,d);
}
fn mix(a:p.UV,b:p.UV,t:f64)->p.UV {return p.uv(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t);}

// Clip a segment parameter against one open half-space at a time. Prism
// users may trim the initial interval by two height planes before this pass.
record Span {lo:f64,hi:f64,}
record Clip {span:Span,tests:u32,}
fn interval0()->Span {return Span{lo:0f64,hi:1f64};}
fn miss()->Span {return Span{lo:1f64,hi:0f64};}
fn intersects(span:Span)->Bool {return span.hi-span.lo>1e-9f64;}
fn clip(span:Span,first:f64,last:f64)->Span {
    if first<=0f64 && last<=0f64 {return miss();}
    if first<=0f64 {return Span{..span,lo:js.max(span.lo,first/(first-last))};}
    if last<=0f64 {return Span{..span,hi:js.min(span.hi,first/(first-last))};}
    return span;
}
fn interval(a:p.UV,b:p.UV,edges:List<Edge>,start:Span,margin:f64,prior:u32,limit0:u32)->Clip {
    var tests:u32=prior;
    var hit:Span=start;
    for edge in edges {
        if tests<=limit0 && intersects(hit) {
            tests=tests+1;
            hit=clip(hit,distance(edge,a)-margin,distance(edge,b)-margin);
        }
    }
    return Clip{span:hit,tests:tests};
}
fn overlap(a:p.Span,b:p.Span)->Bool {
    return a.lo.x<=b.hi.x+1e-9f64 && b.lo.x<=a.hi.x+1e-9f64 &&
        a.lo.y<=b.hi.y+1e-9f64 && b.lo.y<=a.hi.y+1e-9f64;
}
fn bounded(q:p.UV,box:p.Span)->Bool {return overlap(bounds(q,q),box);}
