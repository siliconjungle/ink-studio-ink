module Studio.GeometryRetainedTests;
import "../src/geometry_retained.ink" as d;
import "../src/rig.ink" as v;
import "../src/js_math.ink" as js;
import "geometry_retained_fixture.ink" as f;

fn test_source_revisions()->Bool {
    let guide=f.guide();
    let beam=f.beam();
    let loop=f.square();
    return d.create(guide)==Ok(guide) && d.create(beam)==Ok(beam) && d.create(loop)==Ok(loop) &&
        d.revision(guide)==Ok("np-vak7ll-nmf2s5") && d.revision(beam)==Ok("d9-jenkdb-9jegyb") &&
        d.revision(loop)==Ok("lg-rdcb5v-1n2gdjr") && d.revision(d.Document{..beam,attachments:[]})==Ok("bq-z6ui6a-3vswke");
}
fn test_signed_zero_and_decimal_revision()->Bool {
    let wire=f.wire();
    let root=d.Point{..wire.points.at_or(0,d.point("",v.zero())),radius:1e-6f64,tilt: -0f64};
    let tip=d.Point{..wire.points.at_or(1,d.point("",v.zero())),tilt:1e-7f64};
    let beam=d.Document{..f.beam(),id:"x.2/test-a",splines:[d.Spline{..wire,points:[root,tip]}]};
    return d.revision(beam)==Ok("dm-1c5x6p8-e9kp8g") && d.revision(d.Document{..beam,version:2})==Err("Expected a version 1 document with 1–64 splines");
}
fn test_document_limits()->Bool {
    let beam=f.beam();
    let empty="Expected a version 1 document with 1–64 splines";
    return d.create(d.Document{..beam,id:".bad"})==Err(empty) &&
        d.create(d.Document{..beam,id:"a b"})==Err(empty) && d.create(d.Document{..beam,splines:[]})==Err(empty) &&
        d.create(d.Document{..beam,splines:buffer_fill(65,f.wire()).freeze()})==Err(empty) &&
        d.create(d.Document{..beam,splines:[f.wire(),f.wire()]})==Err("Spline IDs must be distinct") &&
        d.create(d.Document{..beam,attachments:buffer_fill(4097,f.at("x","wire","span",0f64)).freeze()})==Err("Document exceeds the attachment budget");
}
fn test_control_bounds()->Bool {
    let w=f.wire();
    let p=d.point("root",v.zero());
    let tip=w.points.at_or(1,p);
    let high=d.Point{..p,position:v.point(1e5f64,0f64,0f64),outHandle:v.point(1f64,0f64,0f64)};
    let invalid=[high,d.Point{..p,radius:0f64},d.Point{..p,tilt:202f64},d.Point{..p,inHandle:v.point(0f64,js.nan(),0f64)}];
    let rows=invalid.map(fn(item)=>d.Spline{..w,points:[item,tip]});
    return foldl(rows,true,fn(s)=>fn(ok)=>ok && d.create(d.document("beam",[s],[]))==Err("Invalid control point root")) &&
        d.create(d.document("beam",[d.Spline{..w,up:v.point(0f64,1e-8f64,0f64)}],[]))==Err("Spline needs ordered points, connecting segments and a nonzero up vector");
}
fn test_topology_and_ownership()->Bool {
    let beam=f.beam();
    let w=f.wire();
    let collapsed=d.Spline{..w,points:[d.point("root",v.zero()),d.point("tip",v.zero())]};
    let flipped=d.Spline{..w,segments:[d.segment("span","tip","root")]};
    let other=d.Spline{..w,id:"other",segments:[d.segment("wire2","root","tip")]};
    let bad=f.at("jewel","other","span",0.6f64);
    let error="Invalid or duplicate route attachment";
    return d.create(d.document("beam",[collapsed],[]))==Err("Collapsed segment span") &&
        d.create(d.document("beam",[flipped],[]))==Err("Segments need distinct IDs and consecutive control points") &&
        d.create(d.document("beam",[w,other],[]))==Err("Duplicate control point") &&
        d.create(d.Document{..beam,attachments:[bad]})==Err(error) &&
        d.create(d.Document{..beam,attachments:[f.at("jewel","wire","bad",0.5f64)]})==Err(error) &&
        d.create(d.Document{..beam,attachments:[f.at("jewel","wire","span",1.1f64)]})==Err(error) &&
        d.create(d.Document{..beam,attachments:beam.attachments.concat(beam.attachments)})==Err(error);
}
