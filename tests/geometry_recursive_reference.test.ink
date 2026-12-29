module Studio.GeometryRecursiveReference;
import "../src/geometry_recursive.ink" as r;
import "../src/geometry_families.ink" as f;
import "../src/geometry_path.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;

// recursive-curves.test.js uses the XY plane for its directed turns.
fn xy()->f.Options {return f.Options{..f.defaults(),axis:v.point(0f64,0f64,1f64)};}
fn point(x:f64,y:f64)->v.Point {return v.point(x,y,0f64);}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<=1e-10f64;}
fn recipe(kind:String,g:u32,frame:f.Options)->r.Recipe {return r.Recipe{kind:kind,generation:g,frame:frame};}
fn test_koch_peak()->Bool {
    let model=r.recursive(recipe("koch",1,xy()));
    let first=model.fold(fn(s)=>r.level(s,1),fn(err)=>Err(err));
    let edges=first.fold(fn(l)=>l.segments,fn(err)=>[]);
    let peak=first.fold(fn(l)=>p.point(l.path,2),fn(err)=>v.zero());
    return length(edges)==4 && near(peak.x,0f64) && near(peak.y,sqrt(3f64)/6f64) &&
        first.fold(fn(l)=>l.path.rail.points==r.koch(1,xy()).fold(fn(points)=>points,fn(err)=>[]) &&
            foldl(l.segments,true,fn(s)=>fn(ok)=>ok && near(m.dist(p.point(l.path,s.from),p.point(l.path,s.to)),1f64/3f64)),fn(err)=>false);
}
fn turn(path:p.Path,i:u32)->f64 {
    let a=v.sub(p.point(path,i+1),p.point(path,i));
    let b=v.sub(p.point(path,i+2),p.point(path,i+1));
    let direction=v.cross(a,b).z;
    return if direction>0f64 {1f64} else {if direction<0f64 {-1f64} else {0f64}};
}
fn test_directed_dragon()->Bool {
    let curve=r.create(recipe("dragon",3,xy()));
    let turns=curve.fold(fn(l)=>l.segments.drop(1).map_indexed(fn(i)=>fn(edge)=>turn(l.path,i)),fn(err)=>[]);
    let ids=curve.fold(fn(l)=>l.segments.map(fn(s)=>s.id),fn(err)=>[]);
    return turns==[-1f64,-1f64,1f64,-1f64,-1f64,1f64,1f64] && length(ids)==8 && ids.at_or(6,"")=="dragon/1/1/0" &&
        curve.fold(fn(l)=>near(l.path.rail.distance,2f64*sqrt(2f64)) && r.dragon(3,xy())==Ok(l.path.rail.points),fn(err)=>false);
}
fn test_directed_lattices()->Bool {
    let a=point(-0.5f64,-0.5f64);
    let b=point(-0.5f64,0.5f64);
    let c=point(0.5f64,0.5f64);
    let d=point(0.5f64,-0.5f64);
    let peano=[a,point(-0.5f64,0f64),b,point(0f64,0.5f64),v.zero(),point(0f64,-0.5f64),d,point(0.5f64,0f64),c];
    return r.hilbert(1,xy())==Ok([a,b,c,d]) && r.peano(1,xy())==Ok(peano);
}
fn test_identity_in_world_frame()->Bool {
    let frame=f.Options{..xy(),origin:v.point(2f64,5f64,-3f64),right:Some(point(0f64,1f64)),scale:2.5f64};
    let first=r.create(recipe("hilbert",3,xy()));
    let second=r.create(recipe("hilbert",3,frame));
    let base=first.fold(fn(l)=>l.segments,fn(err)=>[]);
    let placed=second.fold(fn(l)=>l.segments,fn(err)=>[]);
    let cells=first.fold(fn(l)=>l.cells,fn(err)=>[]);
    let sibling=second.fold(fn(l)=>l.cells,fn(err)=>[]);
    return base==placed && cells==sibling && length(base)==63 && length(cells)==64 &&
        first.fold(fn(a)=>second.fold(fn(b)=>a.path.rail.points!=b.path.rail.points,fn(err)=>false),fn(err)=>false);
}
fn test_morph_identity()->Bool {
    let frame=f.Options{..xy(),origin:point(0f64,2f64),scale:4f64};
    let series=r.recursive(recipe("dragon",1,frame));
    let level=series.fold(fn(s)=>r.level(s,1),fn(err)=>Err(err));
    let next=series.fold(fn(s)=>r.level(s,2),fn(err)=>Err(err));
    let mid=series.fold(fn(s)=>r.morph(s,1,0.4f64),fn(err)=>Err(err));
    let end=series.fold(fn(s)=>r.morph(s,1,1f64),fn(err)=>Err(err));
    let current=mid.fold(fn(row)=>row.points,fn(err)=>[]);
    let expected=next.fold(fn(row)=>row.path.rail.points,fn(err)=>[]);
    return length(current)==length(expected) && length(expected)==5 && end.fold(fn(row)=>row.points==expected,fn(err)=>false) &&
        level.fold(fn(l)=>current.at_or(0,v.zero())==p.point(l.path,0) && current.at_or(4,v.zero())==p.point(l.path,2),fn(err)=>false) &&
        mid.fold(fn(row)=>next.fold(fn(l)=>row.segments==l.segments,fn(err)=>false),fn(err)=>false);
}
fn test_snapshot_and_station()->Bool {
    let curve=r.create(recipe("hilbert",2,f.Options{..f.defaults(),scale:3f64}));
    let mode=curve.fold(fn(l)=>l.sampling.mode,fn(err)=>"");
    let hit=curve.fold(fn(l)=>r.evaluate(l,0.07f64).fold(fn(x)=>p.closest(p.index(l.path),x),fn(err)=>Err(err)),fn(err)=>Err(err));
    return mode=="recursive" && hit.fold(fn(h)=>h.parameter.fold(fn(t)=>near(t,0.07f64),fn(err)=>false),fn(err)=>false) &&
        curve.fold(fn(l)=>!l.path.closed && r.create(l.recipe)==Ok(l) && r.evaluate(l,-5f64)==Ok(p.point(l.path,0)) &&
            r.evaluate(l,10f64)==Ok(p.point(l.path,15)),fn(err)=>false);
}
fn test_generation_limits()->Bool {
    let invalid=recipe("peano",4,f.defaults());
    let model=r.recursive(r.defaults("koch"));
    return r.create(invalid).fold(fn(ok)=>false,fn(err)=>true) &&
        model.fold(fn(s)=>r.morph(s,6,0.5f64)==Err("Recursive generation must be 0–6 for koch") &&
            r.morph(s,3,1.5f64)==Err("Recursive morph progress must be in [0, 1]"),fn(err)=>false);
}
