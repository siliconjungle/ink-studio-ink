module StudioAuthorSceneFrames;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_prefabs.ink" as p;
import "portauthor_placement.ink" as place;
import "portauthor_scene_links.ink" as s;
import "portauthor_packs.ink" as data;

record World {instances:j.Json,ids:List<String>,links:s.Links,layout:place.Layout,}
fn world(scene:j.Json,external:j.Json)->World {
    let instances=props.mapAt(scene,"instances");
    return World{instances:instances,ids:props.keys(instances),links:s.expand(scene,external),layout:s.placements(instances,None)};
}
fn frame(w:World,id:String)->p.Frame {
    let zero=place.zero();
    let identity=p.authored(zero,zero,1f64,zero);
    return w.layout.frames.at_or(a.slot(w.ids,id),p.Placement{value:identity,source:0,valid:true}).value;
}
fn vector(v:List<f64>)->j.Json {return j.array(v.map(fn(x)=>j.number(if x==0f64 {"0"} else {d.token(x)})));}
fn mesh(value:p.Frame)->j.Json {
    return j.object([d.member("matrix",vector(value.matrix)),d.member("position",vector(value.position))]);
}
fn same(before:p.Frame,after:p.Frame)->Bool {return p.same(before.position,after.position) && p.same(before.matrix,after.matrix);}
fn save(row:j.Json,value:p.Frame,pivot:List<f64>)->j.Json {
    let flip=p.reflected(value.basis);
    let proper=if flip {p.compose(value,p.reflection(place.zero(),[1f64,0f64,0f64]))} else {value};
    let translation=if length(pivot)==3 {p.shift(place.placedOrigin(Some(pivot),Some(proper)),pivot)} else {proper.position};
    let transform=j.object([d.member("translation",vector(translation)),d.member("rotation",vector(p.angles(proper.basis))),
        d.member("scale",j.number(d.token(proper.scale))),d.member("pivot",vector(if length(pivot)==3 {pivot} else {place.zero()}))]);
    let saved=s.field(s.without(row,"flipX"),"transform",transform);
    return if flip {s.field(saved,"flipX",j.boolean(true))} else {saved};
}
fn status(row:j.Json,value:p.Frame)->j.Json {
    let base=j.object([d.member("parent",d.get(row,"parent")),d.member("transform",d.get(row,"transform"))]);
    let flags=if d.has(row,"flipX") {s.field(base,"flipX",j.boolean(true))} else {base};
    return s.field(flags,"world",mesh(value));
}
fn children(w:World,id:String)->List<u32> {
    let candidates=w.ids.map_indexed(fn(i)=>fn(key)=>i);
    return candidates.filter(fn(i)=>s.parent(d.get(w.instances,w.ids.at_or(i,"")))==id);
}
fn affected(w:World,id:String)->List<String> {
    let groups=w.ids.map(fn(key)=>children(w,key));
    return p.subtree(a.slot(w.ids,id),groups).map(fn(i)=>w.ids.at_or(i,""));
}
fn evidence(before:World,after:World,id:String,complete:Bool)->j.Json {
    let objects=after.links.rows.filter(fn(q)=>q.id==id).map(fn(q)=>s.objects(q)).at_or(0,j.array([]));
    let prior=if d.has(before.instances,id) {mesh(frame(before,id))} else {j.null()};
    let row=j.object([d.member("instance",j.text(id)),d.member("objects",objects),d.member("beforeWorld",prior)]);
    return if complete {s.field(row,"afterWorld",mesh(frame(after,id)))} else {row};
}
fn conflict(reason:String,key:String,value:j.Json)->j.Json {
    return j.object([d.member("reason",j.text(reason)),d.member(key,value)]);
}
fn reparentConflict(w:World,id:String,parent:j.Json,ids:List<String>)->j.Json {
    if d.has(d.get(w.instances,id),"mirror") {return conflict("commit-live-mirror-first","instance",j.text(id));}
    if parent!=j.null() && !d.has(w.instances,f.string(parent)) {return conflict("unknown-parent","parent",parent);}
    if s.has(ids,f.string(parent)) {return conflict("parent-cycle","parent",parent);}
    return j.null();
}
fn reparent(w:World,id:String,parent:j.Json)->j.Json {
    let row=d.get(w.instances,id);
    if parent==d.get(row,"parent") {return w.instances;}
    let local=if parent==j.null() {frame(w,id)} else {p.compose(p.inverse(frame(w,f.string(parent))),frame(w,id))};
    let saved=save(row,local,f.vector(d.get(row,"transform"),"pivot"));
    return s.field(w.instances,id,if parent==j.null() {s.without(saved,"parent")} else {s.field(saved,"parent",parent)});
}
fn blocked(header:j.Json,rows:List<j.Json>,issue:String,changed:Bool)->s.Plan {
    let problem=j.object([d.member("level",j.text("error")),d.member("problem",j.text(issue))]);
    let report=s.finish(s.field(header,"problems",j.array([problem])),rows,[],changed,j.null()).report;
    return s.Plan{patch:j.null(),report:s.field(report,"canCommit",j.boolean(false)),error:""};
}
fn reparentReport(w:World,id:String,parent:j.Json,header:j.Json)->s.Plan {
    let ids=affected(w,id);
    let error=reparentConflict(w,id,parent,ids);
    let changed=d.get(d.get(w.instances,id),"parent")!=parent;
    let before=ids.map(fn(key)=>evidence(w,w,key,false));
    if error!=j.null() {return s.finish(header,before,[error],changed,j.null());}
    let rows=reparent(w,id,parent);
    let layout=s.placements(rows,None);
    if layout.error!="" {return blocked(header,before,layout.error,changed);}
    let after=World{..w,instances:rows,layout:layout};
    let drift=ids.filter(fn(key)=>!same(frame(w,key),frame(after,key)));
    let conflicts=drift.map(fn(key)=>conflict("world-placement-drift","instance",j.text(key)));
    let result=s.field(header,"after",status(d.get(rows,id),frame(after,id)));
    return s.finish(result,ids.map(fn(key)=>evidence(w,after,key,true)),conflicts,changed,j.object([d.member("instances",rows)]));
}
pub fn planReparent(scene:j.Json,external:j.Json,req:j.Json)->s.Plan {
    let id=d.text(req,"instance");
    let parent=d.get(req,"parent");
    if !a.only(req,["instance","parent"]) || !p.worldName(id) || !d.has(req,"parent") || (parent!=j.null() && !p.worldName(f.string(parent))) {
        return s.fail("Name a visual prefab instance and its new parent, or use null for the scene root");
    }
    if !d.has(d.get(scene,"instances"),id) {return s.fail(string_concat("Unknown visual prefab instance ",id));}
    let w=world(scene,external);
    if w.links.error!="" {return s.fail(w.links.error);}
    let prior=status(d.get(w.instances,id),frame(w,id));
    let header=d.overlay(s.report(scene,"ink-studio/prefab-reparent"),[d.member("instance",j.text(id)),d.member("before",prior),d.member("requestedParent",parent)]);
    return reparentReport(w,id,parent,header);
}
fn guide(scene:j.Json,req:j.Json)->d.View {
    if !d.has(req,"plane") {
        let raw=props.mapAt(scene,"constructionPlane");
        if d.has(raw,"edgeAnchor") {return f.fail("Resolve the edge anchored construction plane before mirroring");}
        let defaults=place.defaults();
        let right=if d.has(raw,"right") {f.vector(raw,"right")} else {defaults.right};
        let up=if d.has(raw,"up") {f.vector(raw,"up")} else {defaults.up};
        let result=place.resolve(place.Plane{..defaults,origin:s.point(raw,"origin"),right:right,up:up});
        if result.error!="" {return f.fail(result.error);}
        return f.ok(j.object([d.member("origin",vector(result.plane.origin)),d.member("normal",vector(result.axes.at_or(2,[])))]));
    }
    let plane=d.get(req,"plane");
    let normal=f.vector(plane,"normal");
    if !a.only(plane,["origin","normal"]) || !place.vector(f.vector(plane,"origin"),3) || !place.vector(normal,3) || length(p.mirrorNormal(normal))!=3 {
        return f.fail("A mirror plane needs a finite origin and a nonzero XYZ normal");
    }
    return f.ok(s.field(plane,"normal",vector(p.mirrorNormal(normal))));
}
fn deny(header:j.Json,reason:String)->s.Plan {
    return s.finish(header,[],[j.object([d.member("reason",j.text(reason))])],false,j.null());
}
fn mirrorResult(scene:j.Json,external:j.Json,w:World,header:j.Json,value:j.Json)->s.Plan {
    let id=d.text(header,"instance");
    let source=d.text(header,"source");
    let rows=s.field(w.instances,id,value);
    let next=world(s.field(scene,"instances",rows),external);
    if next.links.error!="" {return blocked(header,[],next.links.error,false);}
    let reports=[evidence(w,next,source,true),evidence(w,next,id,true)];
    if d.text(header,"action")=="commit" && !same(frame(w,id),frame(next,id)) {
        return s.finish(header,reports,[j.object([d.member("reason",j.text("world-placement-drift"))])],false,j.null());
    }
    return s.finish(header,reports,[],!data.equal(rows,w.instances),j.object([d.member("instances",rows)]));
}
fn mirror(scene:j.Json,external:j.Json,w:World,req:j.Json,header:j.Json)->s.Plan {
    let id=d.text(header,"instance");
    let source=d.text(header,"source");
    let prior=d.get(w.instances,id);
    let seed=d.get(w.instances,source);
    if d.text(header,"action")=="commit" {
        if !d.has(prior,"mirror") {return deny(header,"instance-is-not-a-live-mirror");}
        let fields=["prefab","origin","overrides","meshOverrides","properties"];
        let entry=j.object(d.fields(seed).filter(fn(q)=>s.has(fields,q.key)));
        let result=s.field(header,"plane",d.get(d.get(prior,"mirror"),"plane"));
        return mirrorResult(scene,external,w,result,save(entry,frame(w,id),[]));
    }
    if seed==j.null() || d.has(seed,"mirror") {return deny(header,"choose-an-authored-source");}
    if source==id || (prior!=j.null() && d.text(d.get(prior,"mirror"),"source")!=source) {return deny(header,"instance-in-use");}
    let plane=guide(scene,req);
    if plane.error!="" {return s.fail(plane.error);}
    let link=j.object([d.member("source",j.text(source)),d.member("plane",plane.snapshot)]);
    return mirrorResult(scene,external,w,s.field(header,"plane",plane.snapshot),j.object([d.member("mirror",link)]));
}
pub fn planMirror(scene:j.Json,external:j.Json,req:j.Json)->s.Plan {
    let action=s.name(req,"action","link");
    let id=d.text(req,"instance");
    let valid=if action=="link" {p.worldName(d.text(req,"source"))} else {action=="commit" && !d.has(req,"source") && !d.has(req,"plane")};
    if !a.only(req,["action","instance","source","plane"]) || !p.worldName(id) || !valid {
        return s.fail("Link a mirror with source and instance IDs, or commit the named live mirror");
    }
    let w=world(scene,external);
    if w.links.error!="" {return s.fail(w.links.error);}
    let source=if action=="link" {d.get(req,"source")} else {d.get(d.get(d.get(w.instances,id),"mirror"),"source")};
    let header=d.overlay(s.report(scene,"ink-studio/prefab-mirror"),[d.member("action",j.text(action)),d.member("instance",j.text(id)),d.member("source",source)]);
    return mirror(scene,external,w,req,header);
}
