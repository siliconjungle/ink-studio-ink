module StudioAuthorSceneLinks;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_families.ink" as f;
import "portauthor_properties.ink" as props;
import "portauthor_references.ink" as a;
import "portauthor_prefabs.ink" as p;
import "portauthor_placement.ink" as place;
import "portauthor_mutations.ink" as edit;
import "portauthor_packages.ink" as packs;
import "portauthor_tiles.ink" as tiles;

fn has(keys:List<String>,id:String)->Bool {return a.slot(keys,id)<length(keys);}
fn sorted(keys:List<String>)->List<String> {
    return p.sheetOrder(keys.map(fn(k)=>a.bytes(k))).map(fn(i)=>keys.at_or(i,""));
}
fn without(row:j.Json,key:String)->j.Json {return j.object(d.fields(row).filter(fn(q)=>q.key!=key));}
fn field(row:j.Json,key:String,value:j.Json)->j.Json {return d.overlay(row,[d.member(key,value)]);}
fn name(row:j.Json,key:String,fallback:String)->String {return if d.has(row,key) {d.text(row,key)} else {fallback};}
fn point(row:j.Json,key:String)->List<f64> {return if d.has(row,key) {f.vector(row,key)} else {place.zero()};}
fn parent(row:j.Json)->String {return name(d.get(row,"mirror"),"source",d.text(row,"parent"));}
pub fn read(value:j.Json)->d.View {
    let mode=name(value,"mode","upright");
    let facing=name(value,"facing","direction");
    let snap=d.has(value,"snapDegrees");
    if !a.only(value,["mode","facing","snapDegrees"]) || !p.validRule(mode,facing,snap,f.number(value,"snapDegrees")) {
        return f.fail("Use full or upright billboarding, direction or position facing, and an optional angle from 0.001 to 180 degrees");
    }
    let base=j.object([d.member("mode",j.text(mode)),d.member("facing",j.text(facing))]);
    return f.ok(if snap {field(base,"snapDegrees",d.get(value,"snapDegrees"))} else {base});
}
pub fn orient(frame:p.Frame,local:List<f64>,rule:j.Json,camera:p.Camera)->p.Frame {
    let world=place.placedOrigin(Some(local),Some(frame));
    return p.orient(frame.basis,frame.scale,local,world,p.direction(frame.basis,[0f64,0f64,1f64]),camera,
        d.text(rule,"facing")=="position",d.text(rule,"mode")!="full",if d.has(rule,"snapDegrees") {f.number(rule,"snapDegrees")} else {0f64});
}
record Parsed {row:place.Instance,rule:j.Json,error:String,}
fn bad(key:String,error:String)->Parsed {return Parsed{row:place.instance(key),rule:j.null(),error:error};}
fn parse(pair:j.Member)->Parsed {
    let key=pair.key;
    let raw=pair.value;
    if !p.worldName(key) || !d.object(raw) {return bad(key,string_concat("Invalid visual prefab instance ",key));}
    if d.has(raw,"parent") && !p.worldName(d.text(raw,"parent")) {return bad(key,"Parent must name another visual prefab instance");}
    if d.has(raw,"mirror") {
        let mirror=d.get(raw,"mirror");
        let plane=d.get(mirror,"plane");
        if !a.only(raw,["mirror"]) || !a.only(mirror,["source","plane"]) {return bad(key,"A live mirror derives its placement and overrides from its source");}
        if !p.worldName(d.text(mirror,"source")) {return bad(key,"A live mirror needs an authored prefab source");}
        if !a.only(plane,["origin","normal"]) {return bad(key,"A mirror plane needs a finite origin and a nonzero XYZ normal");}
        let row=place.Instance{..place.instance(key),mirror:d.text(mirror,"source"),origin:f.vector(plane,"origin"),normal:f.vector(plane,"normal")};
        return Parsed{row:row,rule:j.null(),error:""};
    }
    let rule=if d.has(raw,"billboard") {read(d.get(raw,"billboard"))} else {f.ok(j.null())};
    if rule.error!="" {return bad(key,rule.error);}
    if d.has(raw,"flipX") && d.get(raw,"flipX")!=j.boolean(true) {return bad(key,"An independent reflected placement uses flipX: true");}
    let origin=point(raw,"origin");
    if !place.vector(origin,3) {return bad(key,"A prefab origin needs a finite local XYZ position");}
    return transform(key,raw,origin,rule.snapshot);
}
fn transform(key:String,raw:j.Json,origin:List<f64>,rule:j.Json)->Parsed {
    let t=props.mapAt(raw,"transform");
    if !a.only(t,["translation","rotation","pivot","scale"]) {return bad(key,"A solid transform supports translation, rotation, scale and pivot");}
    let scale=if d.has(t,"scale") {f.number(t,"scale")} else {1f64};
    let offset=point(t,"translation");
    let pivot=point(t,"pivot");
    let rotation=point(t,"rotation");
    if !p.validScale(scale) || !place.vector(offset,3) || !place.vector(pivot,3) || !place.vector(rotation,3) {
        return bad(key,"A transform needs finite XYZ vectors and uniform scale from 0.02 to 20");
    }
    let row=place.Instance{id:key,parent:d.text(raw,"parent"),origin:origin,flipX:d.has(raw,"flipX"),mirror:"",normal:[],
        transform:if d.has(raw,"transform") {Some(p.authored(offset,rotation,scale,pivot))} else {None}};
    return Parsed{row:row,rule:rule,error:""};
}
pub fn placements(instances:j.Json,view:Option<p.Camera>)->place.Layout {
    if !d.object(instances) {return place.invalid("Expected an instance map");}
    let parsed=d.fields(instances).map(fn(q)=>parse(q));
    let issues=parsed.filter(fn(q)=>q.error!="");
    if length(issues)>0 {return place.invalid(issues.at_or(0,bad("","")).error);}
    return place.posed(parsed.map(fn(q)=>q.row),parsed.map(fn(q)=>q.rule),view);
}
fn edges(rows:j.Json)->List<List<u32>> {
    let ids=props.keys(rows);
    return d.fields(rows).map(fn(q)=>if parent(q.value)=="" {[]} else {[a.slot(ids,parent(q.value))]});
}
record Choice {ids:List<String>,rows:List<j.Json>,error:String,}
fn rejected(msg:String)->Choice {return Choice{ids:[],rows:[],error:msg};}
pub fn prefabSelection(scene:j.Json,request:j.Json)->Choice {
    let saved=d.get(request,"selection");
    let rows=f.values(saved,"instances");
    if d.has(request,"selection") && (d.has(request,"instances") || d.text(saved,"format")!="ink-studio/tileset-component-selection" ||
        f.number(saved,"version")!=1f64 || d.text(saved,"domain")!="instances" || !a.array(d.get(saved,"instances")) ||
        length(rows.filter(fn(v)=>d.text(v,"instanceKind")!="prefab" || !p.worldName(d.text(v,"instance"))))>0) {
        return rejected("Choose a saved prefab instance selection or an explicit list of instances");
    }
    let ids=if d.has(request,"selection") {rows.map(fn(v)=>d.text(v,"instance"))} else {f.strings(d.get(request,"instances"))};
    if length(ids)==0 || length(ids)>512 || length(ids.filter(fn(id)=>!p.worldName(id)))>0 || !packs.distinct(ids.map(fn(id)=>a.slot(ids,id))) {
        return rejected("Select 1–512 distinct prefab instance IDs");
    }
    let ordered=sorted(ids);
    let missing=ordered.filter(fn(id)=>!d.has(d.get(scene,"instances"),id));
    if length(missing)>0 {return rejected(string_concat("Unknown scene instance ",missing.at_or(0,"")));}
    return targets(d.get(scene,"instances"),ordered);
}
fn targets(instances:j.Json,ordered:List<String>)->Choice {
    let layout=placements(instances,None);
    if layout.error!="" {return rejected(layout.error);}
    let keys=props.keys(instances);
    let identity=p.authored(place.zero(),place.zero(),1f64,place.zero());
    var rows:Buffer<j.Json>=Buffer.empty();
    for id in ordered {
        let row=d.get(instances,id);
        let seed=if d.has(row,"mirror") {d.get(instances,parent(row))} else {row};
        let frame=layout.frames.at_or(a.slot(keys,id),p.Placement{value:identity,source:0,valid:true}).value;
        let origin=place.placedOrigin(Some(point(seed,"origin")),Some(frame));
        rows=rows.push(j.object([d.member("instance",j.text(id)),d.member("instanceKind",j.text("prefab")),
            d.member("target",j.array(origin.map(fn(v)=>j.number(d.token(v)))))]));
    }
    return Choice{ids:ordered,rows:rows.freeze(),error:""};
}

// The retained index stores scene object names and effect offsets only.
// Geometry and material payloads remain attached to the authored prefab.
record Link {id:String,origin:List<f64>,solids:List<String>,meshes:List<String>,effects:List<u32>,}
record Links {rows:List<Link>,error:String,}
fn scoped(id:String,map:j.Json)->List<String> {return props.keys(map).map(fn(key)=>string_concat(id,string_concat(".",key)));}
fn link(pair:j.Member,instances:j.Json,def:j.Json,frame:p.Frame,start:u32)->Link {
    let seed=if d.has(pair.value,"mirror") {d.get(instances,parent(pair.value))} else {pair.value};
    let origin=place.placedOrigin(Some(point(seed,"origin")),Some(frame));
    let effects=d.fields(d.get(def,"effects")).map_indexed(fn(i)=>fn(q)=>start+i);
    return Link{id:pair.key,origin:origin,solids:scoped(pair.key,d.get(def,"solids")),meshes:scoped(pair.key,d.get(def,"topologyMeshes")),effects:effects};
}
fn validateDefinition(pair:j.Member,local:j.Json,external:j.Json,definitions:j.Json)->String {
    let row=pair.value;
    let tables=["solids","parts","groups","motion","effects","topologyMeshes","points"];
    if !p.worldName(pair.key) || (d.has(local,pair.key) && d.has(external,pair.key)) || !packs.revision(f.number(row,"revision")) ||
        !a.only(row,tables.concat(["revision","generation","provenance","usesTilesets","meshFrames","properties"])) || !d.object(d.get(row,"solids")) {
        return string_concat("Invalid or duplicate visual prefab ",pair.key);
    }
    var error:String="";
    for table in tables {
        let records=props.mapAt(row,table);
        if error=="" && (!d.object(records) || length(d.fields(records).filter(fn(q)=>!p.worldName(q.key) || !d.object(q.value)))>0) {
            error=string_concat("Expected named records in prefab ",string_concat(pair.key,string_concat("/",table)));
        }
    }
    if error!="" {return error;}
    if d.has(row,"usesTilesets") {
        let names=f.strings(d.get(row,"usesTilesets"));
        if !a.array(d.get(row,"usesTilesets")) || length(names.filter(fn(id)=>!tiles.validId(a.bytes(id).map(fn(c)=>f64_from_u32(c)))))>0 ||
            !packs.distinct(names.map(fn(id)=>a.slot(names,id))) {return string_concat("Expected distinct tileset requirements in prefab ",pair.key);}
    }
    return props.validate(props.mapAt(row,"properties"),definitions,string_concat("Prefab ",pair.key));
}
fn validateInstance(scene:j.Json,seed:j.Json,id:String,def:j.Json,definitions:j.Json)->String {
    if def==j.null() || !a.only(seed,["prefab","parent","transform","overrides","meshOverrides","flipX","origin","properties","billboard"]) {
        return "Unknown visual prefab or invalid instance";
    }
    let issue=props.validate(props.mapAt(seed,"properties"),definitions,string_concat("Instance ",id));
    if issue!="" {return issue;}
    let missing=f.strings(d.get(def,"usesTilesets")).filter(fn(key)=>!d.has(d.get(scene,"tilesets"),key));
    if length(missing)>0 {return string_concat(string_concat("Visual prefab ",d.text(seed,"prefab")),string_concat(" requires tileset ",missing.at_or(0,"")));}
    if d.has(seed,"overrides") && !a.array(d.get(seed,"overrides")) {return "Prefab overrides must be an ordered edit list";}
    if length(f.values(seed,"overrides"))>0 || length(d.fields(d.get(seed,"meshOverrides")))>0 {
        return "Resolve prefab overrides before indexing scene objects";
    }
    return "";
}
pub fn expand(scene:j.Json,external:j.Json)->Links {
    let instances=props.mapAt(scene,"instances");
    let layout=placements(instances,None);
    if layout.error!="" {return Links{rows:[],error:layout.error};}
    let local=props.mapAt(scene,"prefabs");
    if !d.object(local) || !d.object(external) {return Links{rows:[],error:"Expected prefab and instance maps"};}
    let defs=d.overlay(external,d.fields(local));
    let project=props.project(scene,j.object([]));
    var error:String=project.error;
    for pair in d.fields(defs) {
        if error=="" {error=validateDefinition(pair,local,external,project.definitions);}
    }
    if error!="" {return Links{rows:[],error:error};}
    return expandRows(scene,instances,layout,defs,project.definitions);
}
fn expandRows(scene:j.Json,instances:j.Json,layout:place.Layout,defs:j.Json,definitions:j.Json)->Links {
    var error:String="";
    var start:u32=length(f.values(scene,"effects"));
    var rows:Buffer<Link>=Buffer.empty();
    var index:u32=0;
    let identity=p.authored(place.zero(),place.zero(),1f64,place.zero());
    for pair in d.fields(instances) {
        let seed=if d.has(pair.value,"mirror") {d.get(instances,parent(pair.value))} else {pair.value};
        let def=d.get(defs,d.text(seed,"prefab"));
        if error=="" {error=validateInstance(scene,seed,pair.key,def,definitions);}
        let frame=layout.frames.at_or(index,p.Placement{value:identity,source:0,valid:true}).value;
        let result=link(pair,instances,def,frame,start);
        rows=rows.push(result);
        start=start+length(result.effects);
        index=index+1;
    }
    return Links{rows:rows.freeze(),error:error};
}
record Plan {patch:j.Json,report:j.Json,error:String,}
fn fail(msg:String)->Plan {return Plan{patch:j.null(),report:j.null(),error:msg};}
fn objects(row:Link)->j.Json {return j.array(row.solids.concat(row.meshes).map(fn(id)=>j.text(id)));}
fn report(scene:j.Json,format:String)->j.Json {
    return j.object([d.member("format",j.text(format)),d.member("version",j.number("1")),d.member("scene",d.get(scene,"id"))]);
}
fn finish(header:j.Json,instances:List<j.Json>,conflicts:List<j.Json>,changed:Bool,patch:j.Json)->Plan {
    let valid=length(conflicts)==0;
    let result=d.overlay(header,[d.member("conflicts",j.array(conflicts)),d.member("instances",j.array(instances)),
        d.member("changed",j.boolean(changed)),d.member("canCommit",j.boolean(valid))]);
    return Plan{patch:if valid {patch} else {j.null()},report:result,error:""};
}
pub fn commit(s:d.Editor,plan:Plan,label:String)->d.Editor {
    if plan.error!="" {return d.Editor{..s,error:plan.error};}
    if plan.patch==j.null() {return d.Editor{..s,error:"Resolve scene edit conflicts before committing"};}
    if length(d.fields(plan.patch))==0 {return s;}
    if !d.has(s.current,"visualScene") {return d.Editor{..s,error:"Open a visual scene before editing"};}
    let updated=d.overlay(snapshot(s),d.fields(plan.patch));
    return edit.write(s,label,[d.member("visualScene",updated)],[]);
}
pub fn snapshot(s:d.Editor)->j.Json {return d.get(s.current,"visualScene");}
fn sheet(row:j.Json)->String {return d.text(d.get(row,"texture"),"tileset");}
fn binding(row:j.Json)->String {
    let data=d.get(row,"data");
    if f.fallback(d.get(row,"review"),j.null())!=j.null() || d.text(row,"domain")!="faces" ||
        d.text(data,"format")!="ink-studio/tileset-face-source" || f.number(data,"version")!=1f64 {return "";}
    return d.text(d.get(data,"selection"),"tileset");
}
pub fn tilesetRequirements(definition:j.Json,meshes:j.Json)->Option<List<String>> {
    var names:List<String>=f.strings(d.get(definition,"usesTilesets"));
    for row in d.fields(meshes) {
        let direct=d.text(d.get(row.value,"directionalUV"),"tileset");
        let materials=f.values(row.value,"materials").map(fn(v)=>sheet(v));
        let bindings=f.values(row.value,"bindings").map(fn(v)=>binding(v));
        let bakes=f.values(row.value,"bakes").map(fn(v)=>sheet(d.get(v,"maps")));
        names=names.concat([direct]).concat(materials).concat(bindings).concat(bakes);
    }
    var unique:List<String>=[];
    for key in names {if key!="" && !has(unique,key) {unique=unique.concat([key]);}}
    if length(unique)==0 && !d.has(definition,"usesTilesets") {return None;}
    return Some(sorted(unique));
}
