module Studio.SceneRevisionTests;
import "../src/geometry_interchange.ink" as io;
import "../src/scene_revisions.ink" as rev;
import "../src/geometry_profile.ink" as p;
import "../src/scene_sections.ink" as sec;
import "../src/scene_mesh.ink" as mesh;
import "../src/geometry_curve.ink" as curve;
import "../src/portscene_services.ink" as svc;
import "../src/rig.ink" as r;
fn source()->rev.Source {
    let shape=svc.SweepProfile{..sec.defaults().profile,shape:"round",w:0.25f64,h:0.125f64};
    let opts=sec.Options{..sec.defaults(),profile:shape,sides:4};
    let pts=[r.zero(),r.point(0f64,0f64,1f64),r.point(0f64,0f64,2f64)];
    return rev.Source{..rev.source("sweep",opts),frames:curve.transport(pts,opts.up,false),
        anchors:[rev.Attachment{id:"tag",section:"section-1",u:0.125f64}]};
}
fn test_section_revision()->Bool {return rev.revision(source())=="i0-144xf6i-10mt9c6";}
fn straightCage(src:rev.Source)->Result<sec.Cage,String> {
    let points=src.frames.map(fn(v)=>[v.p.x,v.p.y,v.p.z]);
    let path=mesh.path(points,mesh.PathOptions{..mesh.pathOptions(),mode:"linear",closed:src.closed})?;
    return sec.cage(path,src.options);
}
fn test_mesh_revision()->Bool {
    let src=source();
    return straightCage(src).fold(fn(q)=>rev.meshRevision(src,q)=="5xg-d9v4ci-12xyio6",fn(u)=>false);
}

// ee23e527, sectionMeshes.plan, one width change and a material and crease
// edit on the same retained row. Caps stay reusable.
fn request()->rev.Request {
    let src=source();
    let mid=sec.Override{..sec.style(),width:Some(0.5f64),crease:0.3f64,material:Some(io.Material{name:"leaf",rgb:r.zero()})};
    let o=sec.Options{..src.options,rows:[sec.style(),mid,sec.style()]};
    return rev.Request{revision:Some("i0-144xf6i-10mt9c6"),meshRevision:Some("5xg-d9v4ci-12xyio6"),candidate:rev.Source{..src,options:o}};
}
fn change()->Result<Bool,String> {
    let d=rev.compile(source())?;
    let patch=rev.plan(d,request())?;
    let out=patch.document;
    return Ok(out.revision=="hy-izysow-1dpsef0"&&out.meshRevision=="606-e35o3m-16anfa"&&
        patch.changedSections==["section-1"]&&patch.changedVertices==["ring/section-1/0","ring/section-1/2"]&&
        length(patch.changedCreases)==4&&length(patch.reboundFaces)==4&&length(patch.dirtyFaces)==8&&patch.reusedFaces==2&&
        out.attachments.map(fn(a)=>a.displacement)==[0.125f64]&&out.attachments.map(fn(a)=>a.point)==[r.point(-0.25f64,0.0625f64,1f64)]);
}
fn test_plan()->Bool {return change()==Ok(true);}
fn custom()->Result<Bool,String> {
    let doc=rev.compile(source())?;
    let rings=doc.cage.rings.map_indexed(fn(i)=>fn(row)=>if i==1 {row.map(fn(v)=>r.add(v,r.point(0f64,0f64,0.25f64)))} else {row});
    let actual=rev.authored(doc,rings)?;
    let stale=rev.plan(actual,request());
    let patch=rev.plan(actual,rev.Request{..request(),meshRevision:Some(actual.meshRevision)})?;
    let at=rev.anchor(patch.document,rev.Attachment{id:"test",section:"section-1",u:1f64})?;
    return Ok(stale==Err("Editable mesh revision changed")&&at.point==r.point(-0.5f64,0f64,1.25f64)&&
        patch.document.attachments.map(fn(a)=>a.before)==[r.point(-0.125f64,0.0625f64,1.25f64)]);
}
fn test_preserve_authored_offsets()->Bool {return custom()==Ok(true);}

fn loft()->rev.Source {
    let square=[p.uv(-1f64,-1f64),p.uv(1f64,-1f64),p.uv(1f64,1f64),p.uv(-1f64,1f64)];
    let tri=[p.uv(-1f64,-1f64),p.uv(1f64,-1f64),p.uv(0f64,1f64)];
    let top=sec.Loft{..sec.loftRow(tri,1f64),scale:0.6f64,roll:0.2f64,center:p.uv(0.1f64,0.2f64)};
    return rev.Source{..rev.source("loft",sec.loftDefaults()),loft:[sec.loftRow(square,0f64),top]};
}
fn revolve()->rev.Source {
    let path=[p.uv(0f64,0f64),p.uv(1f64,0f64),p.uv(0.6f64,1f64),p.uv(0f64,1f64)];
    let o=sec.Options{..sec.defaults(),sides:6};
    return rev.Source{..rev.source("revolve",o),loops:[path],origin:r.point(1f64,0f64,2f64)};
}
fn test_loft_revisions()->Bool {
    return rev.compile(loft()).fold(fn(d)=>d.revision=="bs-qe0zyy-1wsdtym"&&d.meshRevision=="74h-5g72ld-166ytr1",fn(e)=>false);
}
fn test_meridian_revisions()->Bool {
    return rev.compile(revolve()).fold(fn(d)=>d.revision=="ev-c6im60-c94zjo"&&d.meshRevision=="8us-rltlxj-m8obd7",fn(e)=>false);
}
