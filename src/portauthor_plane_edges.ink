module StudioAuthorPlaneEdges;
import "std:json" as j;
import "portauthor_core.ink" as c;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_references.ink" as a;
import "portauthor_tile_palette.ink" as m;
import "portauthor_tile_sources.ink" as src;
import "portauthor_placement.ink" as p;
import "portauthor_planes.ink" as planes;
import "portauthor_mesh_session.ink" as session;
import "portauthor_topology.ink" as top;

fn doc(scene:j.Json,id:String)->j.Json {return d.get(d.get(d.get(scene,"topologyMeshes"),id),"document");}
fn mesh(raw:j.Json)->Result<top.Mesh,String> {
    let vertices=f.values(raw,"vertices");
    let faces=f.values(raw,"faces");
    if length(vertices.filter(fn(v)=>!p.vector(f.vector(v,"position"),3)))>0 {return Err("Invalid vertex position");}
    return top.createWithEdges(d.text(raw,"id"),vertices.map(fn(row)=>session.readVertex(row)),faces.map(fn(row)=>session.readFace(row)),f.values(raw,"edges"));
}
fn edge(scene:j.Json,object:String,id:String)->d.View {
    let raw=doc(scene,object);
    if raw==j.null() {return f.fail(string_concat("Construction plane mesh ",string_concat(object," is unavailable")));}
    let result=mesh(raw).fold(fn(v)=>f.ok(session.snapshot(v)),fn(err)=>f.fail(err));
    if result.error!="" {return result;}
    let row=f.find(f.values(result.snapshot,"edges"),id);
    if row==j.null() {return f.fail(string_concat("Construction plane edge ",string_concat(id,string_concat(" is unavailable on ",object))));}
    return f.ok(row);
}
fn projected(right:List<f64>,dir:List<f64>)->List<f64> {
    let size=c.len(dir);
    if size==0f64 || !is_finite(size) {return [];}
    let unit=c.unit(dir,size);
    let guide=c.mad(unit,right,-c.dot(unit,right));
    return if c.len(guide)>1e-10f64 {c.normal(guide)} else {[]};
}
fn pos(raw:j.Json,id:String)->List<f64> {return f.vector(f.find(f.values(raw,"vertices"),id),"position");}
record Span {start:List<f64>,along:List<f64>,right:List<f64>,size:f64,}
fn span(raw:j.Json,ids:List<String>)->Span {
    let start=pos(raw,ids.at_or(0,""));
    let along=c.sub(pos(raw,ids.at_or(1,"")),start);
    let size=c.len(along);
    return Span{start:start,along:along,right:if size==0f64 {[]} else {c.unit(along,size)},size:size};
}
fn mismatch(id:String)->d.View {return f.fail(string_concat("Construction plane edge ",string_concat(id," has different endpoints")));}
fn anchored(plane:j.Json,anchor:j.Json,line:Span)->d.View {
    if !planes.anchorValid(anchor) {return f.fail("An edge anchor needs a mesh, edge, directed endpoints, fraction, tilt angle, and reference up");}
    if line.size==0f64 || !is_finite(line.size) {return f.fail("Construction plane edge endpoints need a nonzero span");}
    let guide=projected(line.right,f.vector(anchor,"referenceUp"));
    if length(guide)==0 {return f.fail("Construction plane edge is parallel to its reference up");}
    let up=c.rotateGuide(guide,line.right,c.radians(f.number(anchor,"degrees")));
    let origin=c.mad(line.start,line.along,f.number(anchor,"at"));
    return planes.resolve(d.overlay(plane,[d.member("lock",j.null()),d.member("edgeAnchor",anchor),d.member("origin",src.nums(origin)),
        d.member("right",src.nums(line.right)),d.member("up",src.nums(up))]));
}
fn endpoints(row:j.Json)->List<String> {return f.strings(d.get(row,"vertices"));}
pub fn forScene(scene:j.Json)->d.View {
    let base=planes.resolve(planes.raw(scene));
    if base.error!="" {return base;}
    let plane=d.get(base.snapshot,"plane");
    let anchor=d.get(plane,"edgeAnchor");
    if anchor==j.null() {return base;}
    let object=d.text(anchor,"object");
    let id=d.text(anchor,"edge");
    let source=edge(scene,object,id);
    if source.error!="" {return source;}
    if !m.known(endpoints(source.snapshot),endpoints(anchor)) {return mismatch(id);}
    return anchored(plane,anchor,span(doc(scene,object),endpoints(anchor)));
}
fn guide(scene:j.Json,options:j.Json,prior:j.Json,base:d.View,right:List<f64>)->j.Json {
    if d.get(options,"referenceUp")!=j.null() {return d.get(options,"referenceUp");}
    if prior!=j.null() {return d.get(prior,"referenceUp");}
    let current=if !d.has(options,"referenceUp") && d.has(d.get(base.snapshot,"plane"),"edgeAnchor") {forScene(scene)} else {base};
    let axes=planes.axes(if current.error=="" {current} else {base});
    return src.nums(axes.drop(1).filter(fn(v)=>length(projected(right,v))>0).at_or(0,[]));
}
fn retarget(scene:j.Json,options:j.Json,prior:j.Json,base:d.View,anchor:j.Json,ids:List<String>)->d.View {
    let start=if d.get(options,"from")!=j.null() {d.text(options,"from")} else {endpoints(prior).at_or(0,ids.at_or(0,""))};
    if !m.has(ids,start) {return f.fail("Edge start must be one of its vertex IDs");}
    let order=[start,ids.filter(fn(id)=>id!=start).at_or(0,"")];
    let line=span(doc(scene,d.text(anchor,"object")),order);
    let reference=guide(scene,options,prior,base,line.right);
    let next=d.overlay(anchor,[d.member("vertices",m.strings(order)),d.member("referenceUp",reference)]);
    let plane=d.overlay(d.get(base.snapshot,"plane"),d.fields(options).filter(fn(row)=>row.key=="grid" || row.key=="rounding"));
    return anchored(plane,next,line);
}
pub fn tilt(scene:j.Json,options:j.Json)->d.View {
    if !a.only(options,["object","edge","from","at","degrees","referenceUp","grid","rounding"]) {return f.fail("Use a construction plane edge tilt request");}
    let base=planes.resolve(planes.raw(scene));
    if base.error!="" {return base;}
    let prior=if d.has(options,"object") {j.null()} else {d.get(d.get(base.snapshot,"plane"),"edgeAnchor")};
    let value=d.overlay(prior,d.fields(options));
    let object=d.text(value,"object");
    let id=d.text(value,"edge");
    if d.has(options,"object")!=d.has(options,"edge") || f.label(object,256)=="" || f.label(id,256)=="" || !is_finite(f.number(value,"degrees")) {
        return f.fail("Choose an edge mesh, edge ID, and tilt in degrees");
    }
    let source=edge(scene,object,id);
    if source.error!="" {return source;}
    let ids=endpoints(source.snapshot);
    if !m.known(ids,endpoints(prior)) {return mismatch(id);}
    let anchor=j.object([m.text("object",object),m.text("edge",id),d.member("degrees",d.get(value,"degrees")),d.member("at",m.defaults(value,"at",j.number("0")))]);
    return retarget(scene,options,prior,base,anchor,ids);
}
fn onEdge(scene:j.Json,plane:j.Json,anchor:j.Json,target:List<f64>)->d.View {
    let line=span(doc(scene,d.text(anchor,"object")),endpoints(anchor));
    let at=c.clamp(c.dot(c.sub(target,line.start),line.right)/line.size);
    let distance=c.len(c.sub(target,c.mad(line.start,line.along,at)));
    if c.offEdge(distance,line.size) {return f.fail("Detach the edge anchor to snap the origin off the anchored edge");}
    return anchored(plane,m.set(anchor,"at",m.number(at)),line);
}
pub fn snapTo(scene:j.Json,snap:j.Json,detach:Bool)->d.View {
    let current=forScene(scene);
    let base=if current.error!="" && detach {planes.resolve(planes.raw(scene))} else {current};
    if base.error!="" {return base;}
    let plane=d.get(base.snapshot,"plane");
    let anchor=d.get(plane,"edgeAnchor");
    let target=f.vector(snap,"target");
    if !p.vector(target,3) {return f.fail("A construction plane needs finite XYZ vectors");}
    let result=if detach || anchor==j.null() {planes.resolve(d.overlay(plane,[d.member("edgeAnchor",j.null()),d.member("origin",d.get(snap,"target"))]))}
        else {onEdge(scene,plane,anchor,target)};
    if result.error!="" {return result;}
    return f.ok(m.set(result.snapshot,"snap",snap));
}
fn mean(points:List<List<f64>>)->List<f64> {
    var sum:List<f64>=p.zero();
    for point in points {sum=c.add(sum,point);}
    return c.mul(sum,1f64/f64_from_u32(length(points)));
}
fn center(raw:j.Json,domain:String,row:j.Json)->List<f64> {
    if domain=="vertices" {return f.vector(row,"position");}
    let ids=if domain=="edges" {endpoints(row)} else {f.values(row,"corners").map(fn(v)=>d.text(v,"vertex"))};
    return mean(ids.map(fn(id)=>pos(raw,id)));
}
fn extreme(points:List<List<f64>>,low:Bool)->List<f64> {
    var result:List<f64>=points.at_or(0,[]);
    for point in points {
        result=result.map_indexed(fn(i)=>fn(n)=>if (point.at_or(i,n)<n)==low {point.at_or(i,n)} else {n});
    }
    return result;
}
fn origin(meshValue:top.Mesh,request:j.Json)->Result<j.Json,String> {
    let saved=d.get(request,"selection");
    let picked=session.select(meshValue,top.query(""),Some(saved),"")?;
    let count=length(f.values(picked,"ids"));
    if count==0 {return Err("Select at least one element to snap the construction origin");}
    let evidence=d.overlay(request,[d.member("selection",picked),d.member("count",m.integer(count))]);
    let bounds=d.text(request,"kind")=="bounds";
    let conversion:Result<j.Json,String>=if bounds {session.select(meshValue,top.Query{..top.query(""),convert:"vertices"},Some(picked),"")} else {Ok(picked)};
    let selected=conversion?;
    return Ok(centroid(meshValue,selected,bounds,evidence));
}
fn centroid(meshValue:top.Mesh,set:j.Json,bounds:Bool,evidence:j.Json)->j.Json {
    let raw=session.snapshot(meshValue);
    let domain=d.text(set,"domain");
    let names=f.strings(d.get(set,"ids"));
    let points=f.values(raw,domain).filter(fn(v)=>m.has(names,d.text(v,"id"))).map(fn(v)=>center(raw,domain,v));
    if !bounds {return m.set(evidence,"target",src.nums(mean(points)));}
    let lo=extreme(points,true);
    let hi=extreme(points,false);
    let box=j.object([d.member("min",src.nums(lo)),d.member("max",src.nums(hi))]);
    return d.overlay(evidence,[d.member("bounds",box),d.member("target",src.nums(mean([lo,hi])))]);
}
pub fn originTarget(scene:j.Json,req:j.Json)->d.View {
    if d.text(req,"kind")=="instance" {return planes.instanceOrigin(scene,req);}
    let kind=d.text(req,"kind");
    let object=d.text(req,"object");
    let vertex=d.text(req,"vertex");
    let exact=kind=="vertex";
    if !a.only(req,["kind","object",if exact {"vertex"} else {"selection"}]) || f.label(object,256)=="" ||
        (if exact {f.label(vertex,256)==""} else {!m.has(["average","bounds"],kind) || !d.has(req,"selection")}) {
        return f.fail("Snap the construction origin to a vertex, instance, named object point, selection bounds, or selection average");
    }
    let raw=doc(scene,object);
    if raw==j.null() {return f.fail(string_concat("Unknown editable mesh ",object));}
    if exact {
        let position=pos(raw,vertex);
        if length(position)!=3 {return f.fail(string_concat("Unknown scene vertex ",string_concat(vertex,string_concat(" on ",object))));}
        return f.ok(m.set(req,"target",src.nums(position)));
    }
    return mesh(raw).fold(fn(value)=>origin(value,req).fold(fn(v)=>f.ok(v),fn(e)=>f.fail(e)),fn(e)=>f.fail(e));
}
pub fn snapOrigin(scene:j.Json,req:j.Json,detach:Bool)->d.View {
    let target=originTarget(scene,req);
    if target.error!="" {return target;}
    return snapTo(scene,target.snapshot,detach);
}
