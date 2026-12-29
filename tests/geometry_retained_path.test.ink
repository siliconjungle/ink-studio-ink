module Studio.GeometryRetainedPathTests;
import "../src/geometry_retained.ink" as d;
import "../src/geometry_retained_path.ink" as r;
import "../src/geometry_math.ink" as m;
import "../src/geometry_quaternion.ink" as q;
import "../src/js_math.ink" as js;
import "../src/rig.ink" as v;
import "geometry_retained_fixture.ink" as f;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-10f64;}
fn same(x:v.Point,y:v.Point)->Bool {return m.dist(x,y)<1e-10f64;}
fn test_section_lengths_and_stations()->Bool {
    let candidate=r.compile(f.guide(),None);
    let sizes=candidate.fold(fn(p)=>p.sections.map(fn(s)=>s.length),fn(e)=>[]);
    return near(sizes.at_or(0,0f64),2.946941041099556f64) && near(sizes.at_or(1,0f64),2.5102041286361843f64) &&
        candidate.fold(fn(p)=>near(p.length,5.457145169735742f64) && p.breaks==[0f64,0.5f64,1f64] &&
            p.sampling==r.Sampling{mode:"adaptive",segments:89,limited:false} && length(p.path.parameters)==90 &&
            r.snapshot(p)==f.guide() && r.evaluate(p,0.5f64)==Ok(v.point(0.2f64,0.8f64,0.6f64)) &&
            r.evaluate(p,2f64)==Ok(v.point(2f64,-0.4f64,-0.3f64)) &&
            r.locate(p,0.5f64).fold(fn(a)=>a.segment=="reach" && near(a.t,0.9389262954884148f64),fn(e)=>false) &&
            r.locate(p,1f64).fold(fn(a)=>a.segment=="fall" && a.t==1f64 && a.station==1f64,fn(e)=>false),fn(e)=>false);
}
fn test_tilt_radius_and_projection()->Bool {
    let rail=r.compile(f.guide(),Some("guide"));
    let at=rail.fold(fn(p)=>r.anchor(p,"reach",0.5f64),fn(e)=>Err(e));
    let station=at.fold(fn(a)=>a.station,fn(e)=>0f64);
    let distance=station*5.457145169735742f64;
    let point=v.point(-1.0125000000000002f64,0.58875f64,0.26249999999999996f64);
    let bend=rail.fold(fn(p)=>r.curvature(p,p.length*0.25f64,0.001f64),fn(e)=>Err(e));
    let value=bend.fold(fn(b)=>b.value,fn(e)=>None).fold(fn(k)=>k,fn(e)=>0f64);
    return value>0f64 && m.abs(value-0.39758414097149763f64)<1e-8f64 && near(station,0.2839223554786415f64) &&
        at.fold(fn(a)=>same(a.p,point) && near(a.tilt,1.05f64) && near(a.radius,0.11f64),fn(e)=>false) &&
        rail.fold(fn(p)=>r.closest(p,point).fold(fn(h)=>h.parameter==Some(0.25f64) && h.distance<1e-12f64,fn(e)=>false) &&
            r.radiusAt(p,distance).fold(fn(radius)=>near(radius,0.11f64),fn(e)=>false) &&
            r.frame(p,distance).fold(fn(row)=>near(row.tilt,1.05f64) && q.proper(row.axes.matrix) &&
                same(row.axes.normal,v.point(-0.49454636749465464f64,-0.21182194318270137f64,0.842944455337448f64)) &&
                same(row.axes.binormal,v.point(0.6045807869527731f64,-0.7806061062839732f64,0.15854393359488883f64)),fn(e)=>false),fn(e)=>false);
}
fn test_attachment_order_and_profile()->Bool {
    let report=r.inspect(f.guide());
    let anchors=report.fold(fn(row)=>row.attachments,fn(e)=>[]);
    let seam=anchors.filter(fn(a)=>a.id=="seam").map(fn(a)=>a.anchor);
    return anchors.map(fn(a)=>a.id)==["sensor","seam","bond","existing-start","end"] &&
        report.fold(fn(row)=>row.revision=="np-vak7ll-nmf2s5" && row.id=="fixture",fn(e)=>false) &&
        length(seam)==1 && foldl(seam,true,fn(a)=>fn(ok)=>ok && a.spline=="guide" && a.segment=="reach" &&
            near(a.station,0.2373729990088848f64) && near(a.radius,0.0974f64) && near(a.tilt,0.915f64) &&
            same(a.p,v.point(-1.1654901000000004f64,0.42901448999999997f64,0.1378706999999999f64)));
}
fn test_loop_seam_and_signed_distance()->Bool {
    let doc=f.square();
    let square=doc.splines.at_or(0,f.wire());
    let points=square.points.map(fn(p)=>if p.id=="i" {d.Point{..p,radius:0.3f64}} else {p});
    let loop=d.Document{..doc,splines:[d.Spline{..square,points:points}]};
    let rail=r.compile(loop,None);
    return rail.fold(fn(p)=>p.closed && p.length==4f64 && p.sampling.segments==32 &&
        r.locate(p,1f64).fold(fn(a)=>a.segment=="left" && a.t==1f64 && a.p==v.zero(),fn(e)=>false) &&
        r.radiusAt(p,-0.5f64)==Ok(0.19f64) && r.radiusAt(p,4f64)==Ok(0.3f64) &&
        r.radiusAt(p,4.5f64)==Ok(0.19f64) && r.frame(p,4f64)==r.frame(p,0f64),fn(e)=>false);
}
fn test_select_and_invalid_queries()->Bool {
    let two=d.document("pair",f.beam().splines.concat(f.guide().splines),f.beam().attachments.concat(f.guide().attachments));
    let error="Choose an existing spline ID";
    return r.compile(two,None)==Err(error) && r.compile(two,Some("missing"))==Err(error) &&
        r.compile(two,Some("wire")).fold(fn(p)=>p.id=="wire" && r.snapshot(p)==d.Document{..f.beam(),id:"pair"} &&
            r.anchor(p,"other",0f64)==Err("Unknown segment or invalid cubic parameter") &&
            r.anchor(p,"span",1.1f64)==Err("Unknown segment or invalid cubic parameter") &&
            r.locate(p,-0.1f64)==Err("A route station must be between zero and one") &&
            r.evaluate(p,js.nan())==Err("Parameter must be finite") && r.radiusAt(p,js.infinity())==Err("Distance must be finite"),fn(e)=>false);
}
fn test_adaptive_ceiling()->Bool {
    let h=v.point(0f64,25f64,0f64);
    let root=d.Point{..d.point("root",v.zero()),outHandle:h};
    let tip=d.Point{..d.point("tip",v.point(25f64,0f64,0f64)),inHandle:h};
    let wire=d.Spline{..f.wire(),points:[root,tip]};
    let source=d.Document{..f.beam(),splines:[wire]};
    return r.compile(source,None).fold(fn(p)=>p.sampling.limited && p.sampling.segments==128 &&
        p.sections.map(fn(s)=>s.limited)==[true] && near(p.length,49.84619989859936f64),fn(e)=>false);
}
