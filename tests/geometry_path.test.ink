module Studio.GeometryPathTests;
import "../src/geometry_path.ink" as c;
import "../src/rig.ink" as v;
import "../src/geometry_math.ink" as m;
import "../src/js_math.ink" as math;

// ee23e527 p01-curve-families + p03-curve-analysis. Authored lengths
// 3, 4, and an optional closing edge of length 5.
fn pts()->List<v.Point> {return [v.zero(),v.point(3f64,0f64,0f64),v.point(3f64,4f64,0f64)];}
fn close(a:v.Point,b:v.Point)->Bool {return m.dist(a,b)<1e-11f64;}
fn test_station()->Bool {
    return c.path(pts(),c.defaults()).fold(fn(p)=>
        c.at(p,3f64)==Ok(c.Position{p:v.point(3f64,0f64,0f64),tan:v.point(0f64,1f64,0f64)}) &&
        c.sample(p,1.4f64)==Ok(v.point(3f64,4f64,0f64)) &&
        c.sample(p,math.nan())==Err("Curve: sample coordinate must be finite") &&
        c.at(p,math.infinity())==Err("Curve: distance must be finite") &&
        c.frame(p,1.5f64).fold(fn(f)=>f.p==v.point(1.5f64,0f64,0f64) &&
            close(f.tangent,v.point(0.8944271909999159f64,0.447213595499958f64,0f64)) &&
            close(f.normal,v.point(-0.447213595499958f64,0.8944271909999159f64,0f64)) &&
            m.abs(f.rotation.z-0.2297529205473612f64)<1e-12f64 && f.matrix==m.cols(f.tangent,f.normal,f.binormal),fn(e)=>false),fn(e)=>false);
}
fn test_closed()->Bool {
    let o=c.Options{..c.defaults(),closed:Some(true)};
    return c.path(pts(),o).fold(fn(p)=>p.rail.distance==12f64 && c.sample(p,1f64)==Ok(v.zero()) &&
        c.snapshot(p).points==pts().concat([v.zero()]) &&
        c.frame(p,-1f64).fold(fn(f)=>close(f.p,v.point(0.6f64,0.8f64,0f64)) &&
            close(f.tangent,v.point(-0.30901699437494723f64,-0.9510565162951536f64,0f64)) &&
            m.abs(f.rotation.w+0.5877852522924731f64)<1e-11f64,fn(e)=>false),fn(e)=>false);
}
fn test_projection()->Bool {
    return c.path(pts(),c.defaults()).fold(fn(p)=>c.closest(c.index(p),v.point(2f64,1f64,2f64)).fold(fn(a)=>
        a.segment==0 && a.p==v.point(2f64,0f64,0f64) && a.along==2f64 && a.parameter==None &&
        a.distance==sqrt(5f64) && a.tan==v.point(1f64,0f64,0f64),fn(e)=>false),fn(e)=>false);
}

fn test_near_duplicate_and_collapse()->Bool {
    let a=v.point(1e-12f64,0f64,0f64);
    let b=v.point(2e-12f64,0f64,0f64);
    let o=c.defaults();
    return c.path([v.zero(),a,b],o).fold(fn(p)=>length(p.rail.points)==2 &&
        c.at(p,0f64)==Ok(c.Position{p:v.zero(),tan:v.point(0f64,1f64,0f64)}),fn(e)=>false) &&
        c.path([a,a],o)==Err("Curve: curve sampling collapsed; increase segments or change parameters") &&
        c.path([a,b],c.Options{..o,closed:Some(true)})==Err("Curve: closed paths need three distinct samples") &&
        c.path(pts(),c.Options{..o,up:v.zero()})==Err("Curve: invalid frame up vector");
}
fn test_tree_tie()->Bool {
    let base:Buffer<u32>=buffer_fill(18,0);let ids=base.freeze();
    let ps=ids.map_indexed(fn(i)=>fn(x)=>v.point(f64_from_u32(rem_or(i,6,0)),f64_from_u32(quot_or(i,6,0)),f64_from_u32(rem_or(i,3,0))));
    return c.path(ps,c.defaults()).fold(fn(p)=>c.closest(c.index(p),v.point(2f64,1f64,2f64)).fold(fn(a)=>
        a.segment==8 && a.fraction==0f64 && a.distance==0f64 && m.abs(a.along-16.19857492679002f64)<1e-12f64,fn(e)=>false),fn(e)=>false);
}
fn test_circumcircle_and_reversal()->Bool {
    let a=v.point(3f64,0f64,0f64);
    return c.path(pts(),c.defaults()).fold(fn(p)=>c.curvature(p,3f64,0.001f64).fold(fn(b)=>
        b.defined && b.value==Some(0.4f64) && b.radius==Some(2.5f64) &&
        b.normal.fold(fn(n)=>close(n,v.point(-0.8f64,0.6f64,0f64)),fn(e)=>false),fn(e)=>false),fn(e)=>false) &&
        c.path([v.zero(),a,v.zero()],c.defaults()).fold(fn(p)=>c.curvature(p,0f64,0.001f64).fold(fn(b)=>
            !b.defined && b.radius==None && b.normal==None && b.value==None,fn(e)=>false),fn(e)=>false);
}
fn stroke(p:c.Path)->Bool {
    let lines=[[c.XY{x:0f64,y:1f64},c.XY{x:2f64,y:2f64}]];
    let o=c.Layout{..c.layout(p),maxStep:1f64,align:"start",lift:0.25f64};
    return c.drawOnPath(p,lines,0.3f64,o).fold(fn(d)=>d.width==0.3f64 && d.extent==2f64 &&
        length(d.strokes.at_or(0,[]))==4 &&
        close(d.strokes.at_or(0,[]).at_or(0,v.zero()),v.point(0f64,1.25f64,0f64)) &&
        close(d.strokes.at_or(0,[]).at_or(3,v.zero()),v.point(0.6959750580805244f64,1.8335809092734108f64,0f64)),fn(e)=>false) &&
        c.drawOnPath(p,lines,0.3f64,c.Layout{..o,maxStep:1e-5f64})==Err("Curve: curve drawing point budget exceeded") &&
        c.drawOnPath(p,lines,0.3f64,c.Layout{..o,offset:Some(6f64)})==Err("Curve: drawing exceeds open path; reduce size or change offset");
}
fn test_dense_stroke()->Bool {
    let line=[c.XY{x:0f64,y:0f64},c.XY{x:2f64,y:1f64}];
    let axis=[v.zero(),v.point(10f64,0f64,0f64)];
    return c.path(pts(),c.defaults()).fold(fn(p)=>stroke(p),fn(e)=>false) &&
        c.path(axis,c.defaults()).fold(fn(p)=>c.drawOnPath(p,[line],0.05f64,
            c.Layout{..c.layout(p),align:"start",offset:Some(1f64),maxStep:0.2f64}).fold(fn(d)=>
                length(d.strokes.at_or(0,[]))==13 && close(d.strokes.at_or(0,[]).at_or(0,v.zero()),v.point(1f64,0f64,0f64)) &&
                close(d.strokes.at_or(0,[]).at_or(12,v.zero()),v.point(3f64,1f64,0f64)),fn(e)=>false),fn(e)=>false);
}

// p03-curve-analysis chooses the earliest station at a crossing.
fn test_crossing_projection()->Bool {
    let points=[v.point(-1f64,-1f64,0f64),v.point(1f64,1f64,0f64),v.point(-1f64,1f64,0f64),v.point(1f64,-1f64,0f64)];
    let result=c.path(points,c.defaults()).fold(fn(p)=>c.closest(c.index(p),v.zero()),fn(e)=>Err(e));
    let hit=result.fold(fn(h)=>h.segment,fn(e)=>99);
    return hit==0 && result.fold(fn(h)=>h.distance<1e-12f64 && m.abs(h.fraction-0.5f64)<1e-12f64,fn(e)=>false);
}
fn test_reversal_cusp()->Bool {
    let a=v.point(1f64,0f64,0f64);
    let result=c.path([v.zero(),a,v.zero()],c.defaults()).fold(fn(p)=>c.curvature(p,1f64,0.001f64),fn(e)=>Err(e));
    let defined=result.fold(fn(b)=>b.defined,fn(e)=>true);
    return defined==false && result.fold(fn(b)=>b.value==None && b.radius==None,fn(e)=>false);
}
