module Studio.BrickSurfaceTest;
import "../src/geometry_surface_nets.ink" as n;
import "../src/rig.ink" as r;

fn left()->n.Request {
    let lo=r.point(-2f64,-2f64,-2f64);
    let hi=r.point(2f64,2f64,2f64);
    let o=n.Options{..n.options(0.5f64,1),iso:0.36f64,maxSamples:155};
    return n.Request{..n.request(lo,hi,o),aligned:true,ownedEdges:Some(n.Bounds{min:lo,max:r.point(0f64,2f64,2f64)}),
        captureField:true,crossingKeys:true};
}
fn sphere(q:n.Request)->Result<n.Extraction,String> {
    return n.extractWithNormal(fn(p)=>r.dot(p,p),q,fn(p)=>r.scale(p,2f64));
}
fn test_left()->Bool {
    return sphere(left()).fold(fn(x)=>length(x.surface.quads)==9,fn(e)=>false);
}
fn numeric(q:n.Request)->Result<n.Extraction,String> {
    return n.extract(fn(p)=>r.dot(p,p),q);
}
fn test_budget()->Bool {
    return numeric(left()).fold(fn(x)=>false,fn(e)=>true);
}
fn cube()->Result<n.Surface,String> {
    let v=r.point(1f64,1f64,1f64);
    return n.dualContour(fn(p)=>p.x,r.scale(v,-1f64),v,n.options(1f64,0));
}
fn test_cube()->Bool {
    return cube().fold(fn(x)=>length(x.quads)==1,fn(e)=>false);
}

// p74-hermite-surfaces.js and p75-regular-dual-surfaces.js at
// ee23e527e767bd90a47edc8a817c6774dbfd7a83. The halo fits every
// crossing before ownership selects faces by global lattice key.
fn near(a:f64,b:f64)->Bool {return a-b<1e-11f64&&b-a<1e-11f64;}
fn reference(v:n.Extraction,dual:Bool)->Bool {
    let s=v.surface;
    let p=s.points.at_or(0,r.zero());
    let normal=s.normals.at_or(0,r.zero());
    let error=s.errors.at_or(0,-1f64);
    let point=if dual {near(p.x,-0.15301210136001525f64)&&near(p.z,-0.5932206548420569f64)&&near(error,3.016800481008092e-7f64)}
        else {near(p.x,-0.10185185185185185f64)&&near(p.z,-0.5310734463276836f64)&&near(error,0.0743160216020955f64)};
    let order=["0/-1/0/-1","0/-1/-1/0","2/-1/0/-1","1/-1/-1/0","0/-2/0/0","1/-1/0/0","0/-1/1/0","2/-1/0/0","0/-1/0/1"];
    return point&&near(p.x,p.y)&&near(normal.z,-0.9648282261529878f64)&&
        s.samples==155&&length(s.points)==32&&length(v.fieldSamples)==125&&v.fieldSamples.at_or(62,0f64)== -0.36f64&&
        v.crossingKeys==order&&length(v.crossings)==9&&s.quads.take(2)==[[7,11,2,0],[16,19,7,4]]&&
        s.triangles.take(4)==[[7,11,2],[7,2,0],[16,19,7],[16,7,4]];
}
fn test_dual_and_surface_fits()->Bool {
    let contour=n.Request{..left(),dualContour:true};
    return sphere(left()).fold(fn(x)=>reference(x,false),fn(e)=>false)&&
        sphere(contour).fold(fn(x)=>reference(x,true),fn(e)=>false);
}
fn seam(a:n.Extraction,b:n.Extraction)->Bool {
    var distinct:Bool=true;
    for k in a.crossingKeys {
        for j in b.crossingKeys {distinct=distinct&&k!=j;}
    }
    let hits=a.crossings.map(fn(c)=>c.p.x);
    let normals=a.crossings.map(fn(c)=>c.n.z);
    return distinct&&a.surface.samples==129&&b.surface.samples==129&&length(a.surface.points)==28&&
        length(b.surface.points)==28&&a.surface.points.take(1)==b.surface.points.take(1)&&
        length(a.crossingKeys)==9&&length(b.crossingKeys)==21&&length(b.surface.triangles)==42&&
        b.crossingKeys.take(4)==["2/0/0/-2","1/0/-1/-1","0/0/0/-1","1/0/0/-1"]&&
        near(hits.at_or(0,0f64),-0.3055555555555555f64)&&near(normals.at_or(0,0f64),-0.853281833651959f64);
}
fn test_neighbor_halos()->Bool {
    let q=left();
    let west=n.Request{..q,bounds:n.Bounds{min:q.bounds.min,max:r.point(1f64,2f64,2f64)}};
    let east=n.Request{..q,bounds:n.Bounds{min:r.point(-1f64,-2f64,-2f64),max:q.bounds.max},
        ownedEdges:Some(n.Bounds{min:r.point(0f64,-2f64,-2f64),max:q.bounds.max})};
    return sphere(west).fold(fn(a)=>sphere(east).fold(fn(b)=>seam(a,b),fn(e)=>false),fn(e)=>false);
}
// pu37-world-volumes requests aligned samples and normals without topology.
fn test_point_cloud()->Bool {
    let q=left();
    let cloud=n.Request{..q,options:n.Options{..q.options,topology:false},ownedEdges:None,captureField:false};
    return sphere(cloud).fold(fn(a)=>length(a.surface.active)==32&&length(a.surface.quads)==0&&
        length(a.crossings)==0&&length(a.crossingKeys)==0&&length(a.fieldSamples)==0&&a.surface.samples==155,fn(e)=>false);
}
fn invalid(q:n.Request)->Bool {return n.prepare(q).fold(fn(g)=>false,fn(e)=>true);}
fn test_invalid_ownership()->Bool {
    let q=left();
    return invalid(n.Request{..q,aligned:false})&&invalid(n.Request{..q,options:n.Options{..q.options,topology:false}})&&
        invalid(n.Request{..q,ownedEdges:Some(n.Bounds{min:q.bounds.min,max:r.point(0f64,3f64,1f64)})})&&
        invalid(n.Request{..q,bounds:n.Bounds{min:r.point(0.5f64,0f64,0f64),max:q.bounds.max}});
}
fn plane(q:n.Request)->Result<n.Extraction,String> {
    return n.extractWithNormal(fn(p)=> -p.x,q,fn(p)=>r.zero());
}
fn test_zero_gradient_and_iso_snap()->Bool {
    let q=left();
    let req=n.Request{..q,options:n.Options{..q.options,iso:1e-14f64},ownedEdges:None};
    return plane(req).fold(fn(v)=>v.surface.samples==125&&v.fieldSamples.at_or(62,1f64)==0f64&&
        v.surface.normals.at_or(0,r.zero()).x== -1f64&&length(v.surface.points)==16,fn(e)=>false);
}
