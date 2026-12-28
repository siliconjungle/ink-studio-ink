module StudioGeometryPatchTests;
import "../src/geometry_patch.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as r;
fn sample(jitter:f64)->Result<List<p.Sample>,String> {
    let spec=p.Patch{..p.patch(0.55f64),curvature:0.2f64,jitter:jitter,seed:23};
    return p.samplePatch(spec,fn(u,v)=>r.point(u*2f64,v,u*u),fn(u,v)=>v<0.6f64);
}
fn near(a:r.Point,b:r.Point)->Bool {return m.dist(a,b)<1e-10f64;}
fn check(rows:List<p.Sample>,expected:List<r.Point>)->Bool {
    let hits=rows.map_indexed(fn(i)=>fn(q)=>near(q.point,expected.at_or(i,r.zero())));
    return length(rows)==7&&foldl(hits,true,fn(hit)=>fn(ok)=>hit&&ok);
}
fn test_curve()->Bool {
    let points=[r.point(0.25f64,0.25f64,0.015625f64),r.point(0.625f64,0.25f64,0.09765625f64),
        r.point(0.875f64,0.25f64,0.19140625f64),r.point(1.125f64,0.25f64,0.31640625f64),
        r.point(1.375f64,0.25f64,0.47265625f64),r.point(1.625f64,0.25f64,0.66015625f64),
        r.point(1.875f64,0.25f64,0.87890625f64)];
    return sample(0f64).fold(fn(rows)=>check(rows,points),fn(err)=>false);
}
fn test_jitter()->Bool {
    let points=[r.point(0.3063773364759982f64,0.22799058081582188f64,0.023466768076531752f64),
        r.point(0.6485056872712448f64,0.24645046717487276f64,0.10513990660578738f64),
        r.point(0.8425968568073585f64,0.20868549924343824f64,0.17749236577541005f64),
        r.point(1.1736287259729579f64,0.21473763845860958f64,0.34435109660722707f64),
        r.point(1.3788913171272725f64,0.2748374420683831f64,0.4753353161122461f64),
        r.point(1.5804486795095727f64,0.29124216255731883f64,0.624454507140888f64),
        r.point(1.8435619236202911f64,0.19110668739303946f64,0.8496801415556371f64)];
    return sample(0.4f64).fold(fn(rows)=>check(rows,points),fn(err)=>false);
}
fn flat(spec:p.Patch)->Result<List<p.Sample>,String> {
    return p.samplePatch(spec,fn(u,v)=>r.point(u,v,0f64),fn(u,v)=>true);
}
fn test_budgets()->Bool {
    return flat(p.Patch{..p.patch(0.2f64),maxDepth:1})==Err("Patch depth budget exceeded")&&
        flat(p.Patch{..p.patch(1f64),nx:2,maxSamples:1})==Err("Patch sample budget exceeded")&&
        flat(p.Patch{..p.patch(0.01f64),maxSamples:1})==Err("Patch work budget exceeded");
}
