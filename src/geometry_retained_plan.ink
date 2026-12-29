module Studio.GeometryRetainedPlan;
import "geometry_retained.ink" as d;
import "geometry_retained_path.ink" as r;
import "geometry_retained_edit.ink" as e;
import "portcurve_retained.ink" as k;
import "splats_provenance.ink" as names;

// p06-route-stations.js remaps local parameters, never the sampled
// fraction of a segment's length. Both split pieces own the seam, so
// the first match keeps the leading segment ID and maps to its end.
record Request {revision:Option<String>,operations:List<e.Edit>,}
record Movement {id:String,before:r.Anchor,after:r.Anchor,positionDelta:f64,}
record Report {revision:String,outputRevision:String,operations:List<e.Report>,attachments:List<Movement>,}
record Plan {document:d.Document,report:Report,before:List<r.Path>,after:List<r.Path>,}
record Stage {document:d.Document,operations:List<e.Report>,}
record Address {key:String,t:f64,}
pub fn request(operations:List<e.Edit>)->Request {return Request{revision:None,operations:operations};}
fn move(point:Address,op:e.Report)->Address {
    var taken:Bool=false;
    var result:Address=point;
    for entry in op.mappings {
        if !taken && entry.from==point.key && point.t>=entry.start && point.t<=entry.end {
            let t=(point.t-entry.start)/(entry.end-entry.start);
            result=Address{key:entry.to,t:if entry.reverse {1f64-t} else {t}};
            taken=true;
        }
    }
    return result;
}
fn transfer(row:d.Attachment,op:e.Report)->d.Attachment {
    let x=move(Address{key:row.segment,t:row.t},op);
    return d.Attachment{..row,segment:x.key,t:x.t};
}
fn reassign(draft:d.Document,rows:List<d.Attachment>)->List<d.Attachment> {
    var keys:List<String>=[];
    var ids:List<String>=[];
    for s in draft.splines {
        keys=keys.concat(s.segments.map(fn(seg)=>seg.id));
        ids=ids.concat(s.segments.map(fn(seg)=>s.id));
    }
    let slots=names.dictionary(keys.concat(rows.map(fn(row)=>row.segment))).ids.drop(length(keys));
    let owners=ids;
    return rows.map_indexed(fn(i)=>fn(row)=>d.Attachment{..row,spline:owners.at_or(slots.at_or(i,0)-1,"")});
}
fn step(state:Stage,op:e.Edit)->Result<Stage,String> {
    let edit=e.apply(state.document.splines,op)?;
    let draft=d.create(d.Document{..state.document,splines:edit.splines,attachments:[]})?;
    let rows=state.document.attachments.map(fn(row)=>transfer(row,edit.report));
    let doc=d.create(d.Document{..draft,attachments:reassign(draft,rows)})?;
    return Ok(Stage{document:doc,operations:state.operations.concat([edit.report])});
}
fn movements(before:List<r.Attachment>,after:List<r.Attachment>)->List<Movement> {
    let distances=k.displacements(before.map(fn(a)=>k.xyz(a.anchor.p)),after.map(fn(a)=>k.xyz(a.anchor.p)));
    return before.map_indexed(fn(i)=>fn(a)=>Movement{id:a.id,before:a.anchor,after:after.at_or(i,a).anchor,positionDelta:distances.at_or(i,0f64)});
}
pub fn plan(source:d.Document,input:Request)->Result<Plan,String> {
    let doc=d.create(source)?;
    let revision=d.fingerprint(doc);
    if length(input.operations)==0 || length(input.operations)>32 {return Err("Expected 1–32 edit operations");}
    if input.revision.fold(fn(value)=>value!=revision,fn(err)=>false) {return Err("Edit was authored against a different revision");}
    let paths=r.all(doc)?;
    var output:Stage=Stage{document:doc,operations:[]};
    var next:List<r.Path>=paths;
    var error:String="";
    for op in input.operations {
        if error=="" {
            let edit=step(output,op);
            error=edit.fold(fn(s)=>"",fn(reason)=>reason);
            let prior=output;
            output=edit.fold(fn(s)=>s,fn(err)=>prior);
        }
        // Check every intermediate route before the next operation.
        // Discard the whole candidate if an edited cubic collapses.
        if error=="" {
            let compiled=r.all(output.document);
            error=compiled.fold(fn(ps)=>"",fn(reason)=>reason);
            next=compiled.fold(fn(ps)=>ps,fn(err)=>[]);
        }
    }
    if error!="" {return Err(error);}
    let before=r.attached(paths,doc.attachments)?;
    let after=r.attached(next,output.document.attachments)?;
    let report=Report{revision:revision,outputRevision:d.fingerprint(output.document),operations:output.operations,attachments:movements(before,after)};
    return Ok(Plan{document:output.document,report:report,before:paths,after:next});
}
pub fn mapStation(result:Plan,spline:String,station:f64)->Result<r.Anchor,String> {
    let original=r.select(result.before,spline)?;
    let a=r.locate(original,station)?;
    let start=Address{key:a.segment,t:a.t};
    let mapped=foldl(result.report.operations,start,fn(op)=>fn(x)=>move(x,op));
    let target=e.find(result.document.splines,mapped.key,true)?;
    let path=r.select(result.after,target.spline.id)?;
    return r.anchor(path,mapped.key,mapped.t);
}
