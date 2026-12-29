module Studio.GeometryRecursiveTests;
import "../src/geometry_recursive.ink" as r;
import "../src/geometry_families.ink" as f;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;

// ee23e527 p02-recursive-curves. Probe level(2), evaluate(.415)
// and the intermediate geometry of morph(1,.5) in the default plane.
fn near(x:v.Point,y:v.Point)->Bool {return m.dist(x,y)<1e-11f64;}
fn item(rows:List<v.Point>,i:u32)->v.Point {return rows.at_or(i,v.point(2f64,2f64,2f64));}
fn test_koch()->Bool {
    return r.koch(2,f.defaults()).fold(fn(rows)=>length(rows)==17 &&
        near(item(rows,2),v.point(-0.33333333333333337f64,0f64,-0.09622504486493762f64)),fn(e)=>false);
}
fn test_dragon()->Bool {
    return r.dragon(2,f.defaults()).fold(fn(rows)=>length(rows)==5 && item(rows,2)==v.point(0f64,0f64,-0.5f64) &&
        item(rows,3)==v.zero(),fn(e)=>false);
}
fn test_hilbert()->Bool {
    return r.hilbert(2,f.defaults()).fold(fn(rows)=>length(rows)==16 &&
        near(item(rows,2),v.point(-0.16666666666666669f64,0f64,0.16666666666666669f64)),fn(e)=>false);
}
fn test_peano()->Bool {
    let d=r.Recipe{..r.defaults("peano"),generation:2};
    let points=r.peano(2,f.defaults());
    return r.create(d).fold(fn(level)=>points==Ok(level.path.rail.points) && length(level.cells)==81,fn(e)=>false) &&
        points.fold(fn(rows)=>length(rows)==81 && item(rows,2)==v.point(-0.5f64,0f64,0.25f64),fn(e)=>false);
}
fn addresses(l:r.Level)->Bool {
    return length(l.cells)==81 && l.path.rail.distance==10f64 &&
        length(l.cells.filter(fn(x)=>x.index==2 && x.id=="peano/0/2" && x.parentId=="peano/0" && x.grid==[0f64,2f64]))==1 &&
        length(l.segments.filter(fn(x)=>x.from==39 && x.id=="peano/4/bridge-3" && x.generation==2))==1 &&
        r.evaluate(l,0.415f64).fold(fn(x)=>near(x,v.point(0.125f64,0f64,-0.475f64)),fn(e)=>false);
}
fn test_address_and_morph()->Bool {
    return r.recursive(r.defaults("peano")).fold(fn(s)=>
        r.level(s,2).fold(fn(l)=>addresses(l),fn(e)=>false) &&
        r.morph(s,1,0.5f64).fold(fn(mid)=>item(mid.points,2)==v.point(-0.5f64,0f64,0.375f64),fn(e)=>false) &&
        r.morph(s,3,0f64)==Err("Recursive generation must be 0–3 for peano"),fn(e)=>false);
}
