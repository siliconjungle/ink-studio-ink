module Studio.GeometryProjectionReference;
import "../src/geometry_families.ink" as f;
import "../src/geometry_adaptive.ink" as a;
import "../src/geometry_math.ink" as m;
import "../src/geometry_path.ink" as p;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;

// ee23e527 curve-analysis.test.js compares the spatial index against a
// sequential projection onto every edge. Accumulate arc length here so
// an error in the cached station table cannot also change the reference.
record Nearest {distance:f64,along:f64,}
fn exhaustive(points:List<v.Point>,query:v.Point)->Nearest {
    var best:Nearest=Nearest{distance:js.infinity(),along:0f64};
    var start:v.Point=points.at_or(0,v.zero());
    var base:f64=0f64;
    for end in points.drop(1) {
        let edge=v.sub(end,start);
        let size=m.len(edge);
        let fraction=v.sat(v.dot(v.sub(query,start),edge)/(size*size));
        let distance=m.dist(query,m.mad(start,edge,fraction));
        if distance<best.distance {best=Nearest{distance:distance,along:base+fraction*size};}
        base=base+size;
        start=end;
    }
    return best;
}
fn matches(tree:p.Index,x:v.Point,hit:p.Closest)->Bool {
    let expected=exhaustive(tree.path.rail.points,x);
    return m.abs(hit.distance-expected.distance)<=1e-10f64 && m.abs(hit.along-expected.along)<=1e-9f64 &&
        p.at(tree.path,hit.along).fold(fn(s)=>m.dist(hit.p,s.p)<=1e-9f64,fn(err)=>false) &&
        m.abs(m.len(hit.tan)-1f64)<=1e-6f64 &&
        hit.parameter.fold(fn(u)=>u>=0f64 && u<=1f64,fn(err)=>length(tree.path.parameters)==0);
}
fn forty(tree:p.Index)->Bool {
    var ok:Bool=true;
    for i in 0..40 {
        let t=f64_from_u32(i);
        let query=v.point(js.sin(t*1.7f64)*4f64,js.cos(t*0.7f64)*2f64,js.sin(t*0.3f64)*3f64);
        ok=ok && p.closest(tree,query).fold(fn(hit)=>matches(tree,query,hit),fn(err)=>false);
    }
    return ok;
}
fn test_open_projections()->Bool {
    let path=p.path([v.zero(),v.point(3f64,0f64,0f64),v.point(3f64,2f64,0f64)],p.defaults());
    return path.fold(fn(x)=>forty(p.index(x)),fn(err)=>false);
}
fn test_knot_projections()->Bool {
    let curve=f.create(f.Recipe{family:f.Family.TorusKnot(f.knot()),options:f.defaults()});
    return curve.fold(fn(x)=>forty(p.index(x.route.path)),fn(err)=>false);
}
fn test_flower_projections()->Bool {
    let flower=f.Family.Flower(f.petals());
    let options=f.adaptiveDefaults(flower).map(fn(b)=>f.Options{..f.defaults(),adaptive:Some(a.Budget{..b,tolerance:0.003f64})});
    let curve=options.fold(fn(o)=>f.create(f.Recipe{family:flower,options:o}),fn(err)=>Err(err));
    return curve.fold(fn(x)=>length(x.route.path.parameters)==225 && x.route.sampling.evaluations==925 &&
        !x.route.sampling.limited && forty(p.index(x.route.path)),fn(err)=>false);
}
fn test_line_endpoints()->Bool {
    let end=v.point(2f64,0f64,0f64);
    let index=p.path([v.zero(),end],p.defaults()).map(fn(x)=>p.index(x));
    let before=index.fold(fn(tree)=>p.closest(tree,v.point(-3f64,0f64,0f64)),fn(err)=>Err(err));
    let after=index.fold(fn(tree)=>p.closest(tree,v.point(9f64,0f64,0f64)),fn(err)=>Err(err));
    return before.map(fn(hit)=>hit.p)==Ok(v.zero()) && after.map(fn(hit)=>hit.p)==Ok(end);
}
