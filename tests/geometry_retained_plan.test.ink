module Studio.GeometryRetainedPlanTests;
import "../src/geometry_retained.ink" as d;
import "../src/geometry_retained_edit.ink" as e;
import "../src/geometry_retained_path.ink" as r;
import "../src/geometry_retained_plan.ink" as p;
import "../src/geometry_math.ink" as m;
import "../src/rig.ink" as v;
import "geometry_retained_fixture.ink" as f;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<=1e-10f64;}
fn split()->e.Split {
    return e.Split{segment:"reach",t:0.41f64,point:"mid",rightSegment:"right",branch:Some(e.Branch{newSpline:"branch",newStart:"branch-start"})};
}
fn request()->p.Request {return p.Request{revision:Some("np-vak7ll-nmf2s5"),operations:[e.Edit.Split(split())]};}
fn spans(doc:d.Document)->List<List<String>> {return doc.splines.map(fn(s)=>s.segments.map(fn(seg)=>seg.id));}
fn preserved(a:p.Movement)->Bool {
    return near(a.positionDelta,0f64) && near(a.before.radius,a.after.radius) && near(a.before.tilt,a.after.tilt);
}
fn transfer(plan:p.Plan,source:r.Path,t:f64)->Bool {
    return r.anchor(source,"reach",t).fold(fn(a)=>p.mapStation(plan,"guide",a.station).fold(fn(b)=>
        m.dist(a.p,b.p)<=1e-10f64,fn(err)=>false),fn(err)=>false);
}
fn stationGrid(plan:p.Plan)->Bool {
    let path=r.select(plan.before,"guide");
    var all:Bool=true;
    for i in 0..101 {
        let t=f64_from_u32(i)/100f64;
        all=all && path.fold(fn(rail)=>transfer(plan,rail,t),fn(err)=>false);
    }
    return all;
}
fn test_cubic_split()->Bool {
    let result=p.plan(f.guide(),request());
    let doc=result.fold(fn(plan)=>plan.document,fn(err)=>f.guide());
    let seam=doc.attachments.at_or(1,f.at("","","",0f64));
    let rows=result.fold(fn(plan)=>plan.report.attachments,fn(err)=>[]);
    let revision=result.fold(fn(plan)=>plan.report.outputRevision,fn(err)=>"");
    return spans(doc)==[["reach"],["right","fall"]] && seam.t==1f64 && seam.spline=="guide" &&
        doc.attachments.map(fn(a)=>a.spline)==["guide","guide","branch","branch","branch"] &&
        doc.attachments.map(fn(a)=>a.segment)==["reach","reach","right","fall","fall"] &&
        revision=="18g-1pnpxkq-azwtpq" && length(rows)==5 && foldl(rows,true,fn(row)=>fn(ok)=>ok && preserved(row)) &&
        result.fold(fn(plan)=>stationGrid(plan),fn(err)=>false) &&
        p.plan(doc,request())==Err("Edit was authored against a different revision");
}
fn test_reversed_weld()->Bool {
    let join=e.Join{..e.join("west","east"),firstEnd:Some(0),secondEnd:Some(1)};
    let result=p.plan(f.directed(),p.request([e.Edit.Join(join)]));
    let ops=result.fold(fn(plan)=>plan.report.operations,fn(err)=>[]);
    let op=ops.at_or(0,e.report(e.Edit.Join(join)));
    let doc=result.fold(fn(plan)=>plan.document,fn(err)=>f.directed());
    let path=doc.splines.at_or(0,f.wire());
    let ids=path.points.map(fn(point)=>point.id);
    let end=result.fold(fn(plan)=>p.mapStation(plan,"east",0f64),fn(err)=>Err(err));
    let rows=result.fold(fn(plan)=>plan.report.attachments,fn(err)=>[]);
    return ids==["b","a","c"] && op.reverseFirst && op.reverseSecond &&
        op.weld.fold(fn(w)=>w.retainedPoint=="a" && w.removedPoint=="d" && w.positionDelta==0f64,fn(err)=>false) &&
        path.segments==[d.segment("west-segment","b","a"),d.segment("east-segment","a","c")] &&
        path.points.at_or(1,d.point("",v.zero())).outHandle==v.point(0.25f64,0.5f64,0f64) &&
        end.fold(fn(a)=>a.spline=="west" && a.station==1f64,fn(err)=>false) &&
        result.fold(fn(plan)=>plan.report.outputRevision=="ik-ncb0uv-1a5foz7",fn(err)=>false) &&
        length(rows)==2 && foldl(rows,true,fn(row)=>fn(ok)=>ok && near(row.after.t,1f64-row.before.t) &&
            near(row.positionDelta,0f64) && near(row.after.tilt,-row.before.tilt));
}
fn test_open_loop_at_knot()->Bool {
    let edit=e.Edit.Cut(e.Cut{point:"k",newStart:"other-end",newSpline:None});
    let result=p.plan(f.square(),p.request([edit]));
    let rows=result.fold(fn(plan)=>plan.report.attachments,fn(err)=>[]);
    let stations=rows.map(fn(a)=>a.after.station);
    let deltas=rows.map(fn(a)=>a.positionDelta);
    return stations==[1f64,0f64] && deltas==[0f64,0f64] &&
        result.fold(fn(plan)=>spans(plan.document)==[["top","left","bottom","right"]] &&
            plan.report.outputRevision=="oh-p5t4y9-1jtvy91" && plan.after.map(fn(rail)=>rail.closed)==[false],fn(err)=>false);
}

fn cutAndMove()->List<e.Edit> {
    let cut=e.Edit.Cut(e.Cut{point:"b",newSpline:Some("east"),newStart:"east-start"});
    let move=e.Edit.SetPoint(e.SetPoint{..e.patch("east-start"),position:Some(v.point(0.45f64,1f64,0.6f64))});
    return [cut,move];
}
fn bridge()->e.Edit {
    return e.Edit.Join(e.Join{..e.join("guide","east"),firstEnd:Some(1),secondEnd:Some(0),tolerance:0.4f64,bridge:Some("brace")});
}
fn test_bridge_and_correspondence()->Bool {
    let result=p.plan(f.guide(),p.request(cutAndMove().concat([bridge()])));
    let output=result.fold(fn(plan)=>plan.document,fn(err)=>f.guide());
    let ops=result.fold(fn(plan)=>plan.report.operations,fn(err)=>[]);
    let deltas=result.fold(fn(plan)=>plan.report.attachments.map(fn(row)=>row.positionDelta),fn(err)=>[]);
    let last=ops.at_or(2,e.report(bridge()));
    return spans(output)==[["reach","brace","fall"]] && length(ops)==3 && last.weld==None &&
        near(last.gap,0.3201562118716424f64) && near(deltas.at_or(3,0f64),last.gap) &&
        ops.at_or(1,last).fields==["position"] && output.attachments==f.guide().attachments &&
        result.fold(fn(plan)=>plan.report.outputRevision=="sm-cv39s4-gcofiw",fn(err)=>false);
}
fn test_join_tolerance()->Bool {
    let edits=cutAndMove().concat([e.Edit.Join(e.join("guide","east"))]);
    return p.plan(f.guide(),p.request(edits))==Err("Join endpoints are outside the requested tolerance");
}
fn test_atomic_edit_failure()->Bool {
    let source=f.guide();
    let edit=e.Edit.SetPoint(e.SetPoint{..e.patch("b"),outHandle:Some(v.point(0f64,0f64,1f64))});
    let bad=e.Edit.SetPoint(e.SetPoint{..e.patch("bad"),radius:Some(0.2f64)});
    let result=p.plan(source,p.request([edit,bad]));
    let original=source.splines.at_or(0,f.wire()).points.at_or(1,d.point("",v.zero()));
    return result==Err("Unknown control point bad") && original.outHandle==v.point(0.84f64,-0.6f64,0.2f64) &&
        d.revision(source)==Ok("np-vak7ll-nmf2s5");
}
fn test_bounds_and_bad_ids()->Bool {
    let cut=e.Edit.Cut(e.Cut{point:"root",newSpline:Some("branch"),newStart:"new"});
    let tooMany=buffer_fill(33,cut).freeze();
    let invalid=e.Edit.Split(e.Split{..split(),segment:"span",t:0f64});
    let duplicate=e.Edit.Split(e.Split{..split(),segment:"span",branch:None,rightSegment:"span"});
    let doc=f.beam();
    return p.plan(doc,p.request([]))==Err("Expected 1–32 edit operations") &&
        p.plan(doc,p.request(tooMany))==Err("Expected 1–32 edit operations") &&
        p.plan(doc,p.request([invalid]))==Err("Invalid split request") &&
        p.plan(doc,p.request([duplicate]))==Err("Segments need distinct IDs and consecutive control points") &&
        p.plan(doc,p.request([cut]))==Err("Cutting an open spline needs an interior point and a new spline ID") &&
        p.plan(doc,p.request([e.Edit.SetPoint(e.patch("tip"))]))==Err("Set-point requires position, handles, radius or tilt");
}
fn unrolled()->d.Document {
    let doc=f.guide();
    let s=doc.splines.at_or(0,f.wire());
    let points=s.points.map(fn(row)=>if row.id=="c" {row} else {d.Point{..row,tilt:0f64}});
    return d.Document{..doc,splines:[d.Spline{..s,points:points}]};
}
fn changedFrames(result:p.Plan)->Result<f64,String> {
    let prior=r.select(result.before,"guide")?;
    let rolled=r.select(result.after,"guide")?;
    let anchor=r.anchor(rolled,"reach",0.5f64)?;
    let before=r.frame(prior,anchor.station*prior.length)?;
    let after=r.frame(rolled,anchor.station*rolled.length)?;
    let radius=r.radiusAt(rolled,anchor.station*rolled.length)?;
    if !near(radius,anchor.radius) || !near(radius,0.2f64) {return Err("Radius interpolation changed");}
    return Ok(v.dot(after.axes.normal,before.axes.binormal));
}
fn test_rolled_profile()->Bool {
    let tilt:Option<f64>=Some(1.5707963267948966f64);
    let b=e.Edit.SetPoint(e.SetPoint{..e.patch("b"),radius:Some(0.36f64),tilt:tilt});
    let a=e.Edit.SetPoint(e.SetPoint{..e.patch("a"),tilt:tilt});
    let result=p.plan(unrolled(),p.request([b,a]));
    let dot=result.fold(fn(plan)=>changedFrames(plan),fn(err)=>Err(err));
    return near(dot.fold(fn(n)=>n,fn(err)=>0f64),1f64) &&
        result.fold(fn(plan)=>plan.report.outputRevision=="oj-1sooba7-a5awcz" &&
            plan.report.operations.map(fn(op)=>op.fields)==[["radius","tilt"],["tilt"]],fn(err)=>false);
}

fn test_split_across_closed_seam()->Bool {
    let loop=f.square();
    let extra=[f.at("before","loop","left",0.25f64),f.at("after","loop","left",0.75f64)];
    let doc=d.Document{..loop,attachments:loop.attachments.concat(extra)};
    let op=e.Split{segment:"left",t:0.5f64,point:"new",rightSegment:"return",branch:None};
    let result=p.plan(doc,p.request([e.Edit.Split(op)]));
    let current=result.fold(fn(plan)=>plan.document,fn(err)=>loop);
    let path=current.splines.at_or(0,f.wire());
    return path.closed && path.segments.drop(3)==[d.segment("left","l","new"),d.segment("return","new","i")] &&
        current.attachments.drop(2)==[f.at("before","loop","left",0.5f64),f.at("after","loop","return",0.5f64)] &&
        result.fold(fn(plan)=>plan.report.outputRevision=="sm-13t7cml-4z2gtt" &&
            plan.report.attachments.map(fn(a)=>a.positionDelta)==[0f64,0f64,0f64,0f64],fn(err)=>false);
}
fn test_open_before_separating()->Bool {
    let loop=f.square();
    let invalid=e.Edit.Split(e.Split{..split(),segment:"left"});
    let cut=e.Edit.Cut(e.Cut{point:"k",newStart:"x",newSpline:Some("east")});
    let collapse=e.Edit.SetPoint(e.SetPoint{..e.patch("i"),position:Some(v.point(1f64,0f64,0f64))});
    let undo=e.Edit.SetPoint(e.SetPoint{..e.patch("i"),position:Some(v.zero())});
    return p.plan(loop,p.request([invalid]))==Err("Open a closed spline at a knot before separating it") &&
        p.plan(loop,p.request([cut]))==Err("Cutting a loop keeps the original spline ID") &&
        p.plan(loop,p.request([collapse,undo]))==Err("Collapsed segment bottom");
}
fn test_selected_branch_snapshot()->Bool {
    let result=p.plan(f.guide(),request());
    let document=result.fold(fn(plan)=>plan.document,fn(err)=>f.guide());
    let selected=r.compile(document,Some("branch"));
    let anchor=selected.fold(fn(rail)=>r.locate(rail,0f64),fn(err)=>Err(err));
    let key=anchor.fold(fn(a)=>a.segment,fn(err)=>"");
    return key=="right" && anchor.fold(fn(a)=>a.t==0f64 && a.spline=="branch",fn(err)=>false) &&
        selected.fold(fn(rail)=>r.snapshot(rail).attachments.map(fn(row)=>row.id)==["bond","existing-start","end"],fn(err)=>false);
}
