module StudioAuthorImports;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_properties.ink" as props;
import "portauthor_revisions.ink" as rev;
import "portauthor_assets.ink" as assets;
import "portscene_services.ink" as frames;
import "rig.ink" as r;

// The host adapter supplies decoded manifests and named local frames, not
// mesh table offsets. Frames are indexed by part, then socket/bone, then ID.
record Source {manifest:j.Json,frames:j.Json,}
record Frame {value:r.Transform,error:String,}
fn fail(error:String)->d.View {return d.View{snapshot:j.null(),error:error};}
fn ok(value:j.Json)->d.View {return d.View{snapshot:value,error:""};}
fn name(key:String)->Bool {return string_byte_len(key)<=128 && rev.name(key,refs.bytes(key));}
fn named(row:j.Json)->Bool {return d.object(row) && length(d.fields(row).filter(fn(pair)=>!name(pair.key)))==0;}
fn group(kind:String)->String {
    if kind=="socket" {return "sockets";}
    if kind=="bone" {return "bones";}
    return if kind=="material" {"materials"} else {""};
}
fn groups()->List<String> {return ["materials","sockets","bones"];}
fn strings(value:j.Json)->List<String> {
    return refs.items(value).map(fn(v)=>j.as_text(v).fold(fn(text)=>text,fn(e)=>""));
}
fn part(row:j.Member)->d.View {
    if !d.object(row.value) {return fail(string_concat("Invalid asset part ",row.key));}
    var lists:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for kind in groups() {
        let raw=if d.has(row.value,kind) {d.get(row.value,kind)} else {j.array([])};
        let ids=strings(raw);
        if error=="" && (!refs.array(raw) || length(ids.filter(fn(id)=>!name(id)))>0 ||
            !rev.distinct(ids.map(fn(id)=>refs.slot(ids,id)))) {
            error=string_concat("Part ",string_concat(row.key,string_concat(" needs distinct ",string_concat(kind," IDs"))));
        }
        lists=lists.push(d.member(kind,raw));
    }
    return if error=="" {ok(j.object(lists.freeze()))} else {fail(error)};
}
pub fn manifest(raw:j.Json)->d.View {
    let revision=d.get(raw,"revision");
    let asset=d.text(raw,"asset");
    if d.text(raw,"format")!="ink-studio/asset-revision" || d.number(d.get(raw,"version"))!=1f64 ||
        !name(asset) || !rev.revision(d.number(revision)) {
        return fail("Use an Ink asset revision manifest with a stable asset ID and positive revision");
    }
    let parts=d.get(raw,"parts");
    if !named(parts) {return fail("Asset parts needs a map of stable IDs");}
    if length(d.fields(parts))==0 {return fail("An asset revision needs at least one part");}
    var out:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for row in d.fields(parts) {
        if error=="" {
            let result=part(row);
            error=result.error;
            out=out.push(d.member(row.key,result.snapshot));
        }
    }
    if error!="" {return fail(error);}
    return ok(j.object([d.member("format",j.text("ink-studio/asset-revision")),d.member("version",j.number("1")),
        d.member("asset",j.text(asset)),d.member("revision",revision),d.member("parts",j.object(out.freeze()))]));
}
fn vec(v:List<f64>,i:u32)->r.Point {return r.point(v.at_or(i,0f64),v.at_or(i+1,0f64),v.at_or(i+2,0f64));}
fn nums(v:r.Point)->List<f64> {return [v.x,v.y,v.z];}
fn matrix(m:r.Matrix)->List<f64> {return nums(m.x).concat(nums(m.y)).concat(nums(m.z));}
fn array(v:List<f64>)->j.Json {return j.array(v.map(fn(x)=>j.number(if x==0f64 {"0"} else {d.token(x)})));}
fn output(t:r.Transform)->j.Json {return j.object([d.member("position",array(nums(t.offset))),d.member("matrix",array(matrix(t.axes)))]);}
fn vector(values:List<f64>,n:u32)->Bool {return length(values)==n && length(values.filter(fn(v)=>!is_finite(v) || v< -1e8f64 || v>1e8f64))==0;}
fn badFrame(error:String)->Frame {
    return Frame{value:r.Transform{axes:r.identity(),offset:r.point(0f64,0f64,0f64)},error:error};
}
fn checked(t:r.Transform)->Frame {
    if !vector(nums(t.offset),3) {return badFrame("Scene hierarchy: invalid position");}
    if !vector(matrix(t.axes),9) {return badFrame("Scene hierarchy: matrix replaces rotation and scale");}
    if !frames.invertible(t.axes) {return badFrame("Scene hierarchy: transform is singular or ill-conditioned");}
    return Frame{value:t,error:""};
}
fn invalidScale(x:f64)->Bool {
    return !is_finite(x) || (x> -1e-6f64 && x<1e-6f64) || x< -1e6f64 || x>1e6f64;
}
fn transform(raw:j.Json)->Frame {
    if !refs.only(raw,["position","rotation","scale","matrix"]) {return badFrame("Scene hierarchy: unknown transform field");}
    let at=d.get(raw,"position");
    let pos=if at==j.null() {[0f64,0f64,0f64]} else {assets.numbers(at)};
    if !vector(pos,3) {return badFrame("Scene hierarchy: invalid position");}
    if d.has(raw,"matrix") {
        let m=assets.numbers(d.get(raw,"matrix"));
        if d.has(raw,"rotation") || d.has(raw,"scale") || !vector(m,9) {return badFrame("Scene hierarchy: matrix replaces rotation and scale");}
        return checked(r.Transform{offset:vec(pos,0),axes:r.axes(vec(m,0),vec(m,3),vec(m,6))});
    }
    let scale=d.get(raw,"scale");
    let n=if scale==j.null() {1f64} else {d.number(scale)};
    let s=if is_finite(n) {[n,n,n]} else {assets.numbers(scale)};
    if length(s)!=3 || length(s.filter(fn(x)=>invalidScale(x)))>0 {return badFrame("Scene hierarchy: scale must be finite and nonzero");}
    let rotation=d.get(raw,"rotation");
    let q=if rotation==j.null() {[0f64,0f64,0f64,1f64]} else {assets.numbers(rotation)};
    if length(q)!=4 || length(q.filter(fn(x)=>!is_finite(x)))>0 {return badFrame("Quaternion: expected four finite components");}
    let xyz=vec(q,0);
    let w=q.at_or(3,0f64);
    let norm=frames.rotationLength(xyz.x,xyz.y,xyz.z,w);
    if norm<=1e-12f64 || !is_finite(norm) {return badFrame("Quaternion: rotation must have nonzero finite norm");}
    return checked(r.Transform{offset:vec(pos,0),axes:frames.rotationAxes(xyz,w,norm,vec(s,0))});
}
fn binding(id:String,row:j.Member)->d.View {
    let kind=d.text(row.value,"kind");
    let target=d.text(row.value,"target");
    let required=if d.has(row.value,"required") {d.get(row.value,"required")} else {j.boolean(true)};
    if group(kind)=="" || !name(target) || (required!=j.boolean(true) && required!=j.boolean(false)) {
        return fail(string_concat("Invalid part binding ",string_concat(id,string_concat("/",row.key))));
    }
    return ok(j.object([d.member("kind",j.text(kind)),d.member("target",j.text(target)),d.member("required",required)]));
}
fn placement(id:String,raw:j.Json)->d.View {
    if !name(id) || props.blank(d.text(raw,"file")) || !name(d.text(raw,"asset")) || !name(d.text(raw,"part")) ||
        !rev.revision(d.number(d.get(raw,"revision"))) {
        return fail(string_concat("Asset placement ",string_concat(id," needs file, asset, revision and part")));
    }
    let frame=transform(props.mapAt(raw,"transform"));
    if frame.error!="" {return fail(frame.error);}
    let bindings=props.mapAt(raw,"bindings");
    if !named(bindings) {return fail("Part bindings needs a map of stable IDs");}
    var rows:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for pair in d.fields(bindings) {
        if error=="" {
            let next=binding(id,pair);
            error=next.error;
            rows=rows.push(d.member(pair.key,next.snapshot));
        }
    }
    if error!="" {return fail(error);}
    let base=["file","asset","revision","part"].map(fn(k)=>d.member(k,d.get(raw,k)));
    return ok(j.object(base.concat([d.member("transform",output(frame.value)),d.member("bindings",j.object(rows.freeze()))])));
}
pub fn placements(scene:j.Json)->d.View {
    let rows=props.mapAt(scene,"assetParts");
    if !named(rows) {return fail("Scene assetParts needs a map of stable IDs");}
    if !rev.validCount(length(d.fields(rows))) {return fail("A scene supports up to 32 asset part placements");}
    var result:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for pair in d.fields(rows) {
        if error=="" {
            let row=placement(pair.key,pair.value);
            error=row.error;
            result=result.push(d.member(pair.key,row.snapshot));
        }
    }
    return if error=="" {ok(j.object(result.freeze()))} else {fail(error)};
}
fn material(id:String,partId:String,target:String)->j.Json {
    return j.object([d.member("object",j.text(id)),d.member("entity",j.text(id)),d.member("part",j.text(partId)),d.member("material",j.text(target))]);
}
fn attach(id:String,row:j.Json,inventory:j.Json,local:j.Json,b:j.Json)->d.View {
    let kind=d.text(b,"kind");
    let target=d.text(b,"target");
    let mode=rev.resolution(kind,target,strings(d.get(inventory,group(kind))));
    if mode==0 {return ok(d.overlay(b,[d.member("status",j.text("missing"))]));}
    var resolved:j.Json=material(id,d.text(row,"part"),target);
    if mode==2 {
        let frame=transform(d.get(d.get(local,kind),target));
        if frame.error!="" {return fail(frame.error);}
        let world=checked(frames.compose(transform(d.get(row,"transform")).value,frame.value));
        if world.error!="" {return fail(world.error);}
        resolved=output(world.value);
    }
    return ok(d.overlay(b,[d.member("status",j.text("bound")),d.member("resolved",resolved)]));
}
pub fn resolve(id:String,raw:j.Json,source:Source)->d.View {
    let read=placement(id,raw);
    if read.error!="" {return read;}
    let row=read.snapshot;
    let asset=d.text(row,"asset");
    let revision=d.number(d.get(row,"revision"));
    if d.text(source.manifest,"asset")!=asset || d.number(d.get(source.manifest,"revision"))!=revision {
        let identity=string_concat(asset,string_concat(" revision ",d.token(revision)));
        return fail(string_concat("Placement ",string_concat(id,string_concat(" needs ",identity))));
    }
    let partId=d.text(row,"part");
    let inventory=d.get(d.get(source.manifest,"parts"),partId);
    if inventory==j.null() {return fail(string_concat("Missing asset part ",string_concat(partId,string_concat(" for ",id))));}
    let local=d.get(source.frames,partId);
    var result:Buffer<j.Member>=Buffer.empty();
    var error:String="";
    for pair in d.fields(d.get(row,"bindings")) {
        if error=="" {
            let next=attach(id,row,inventory,local,pair.value);
            error=next.error;
            result=result.push(d.member(pair.key,next.snapshot));
        }
    }
    if error!="" {return fail(error);}
    return ok(d.overlay(row,[d.member("bindings",j.object(result.freeze()))]));
}
fn missing(id:String,bindings:j.Json)->String {
    let bad=d.fields(bindings).filter(fn(pair)=>rev.required(d.get(pair.value,"required")==j.boolean(true),d.text(pair.value,"status")=="bound"));
    if length(bad)==0 {return "";}
    return string_concat("Missing required binding ",string_concat(id,string_concat("/",bad.at_or(0,d.member("",j.null())).key)));
}
fn sameFields(a:j.Json,b:j.Json,keys:List<String>)->Bool {
    return length(keys.filter(fn(k)=>d.get(a,k)!=d.get(b,k)))==0;
}
fn check(id:String,row:j.Json,loaded:j.Json)->String {
    // JSON numeric tokens can differ in spelling after a document round trip.
    if !sameFields(row,loaded,["file","asset","part","transform"]) || d.number(d.get(row,"revision"))!=d.number(d.get(loaded,"revision")) {
        return string_concat("Load the pinned asset part for placement ",id);
    }
    let requested=d.fields(d.get(row,"bindings"));
    let actual=d.get(loaded,"bindings");
    if length(requested)!=length(d.fields(actual)) ||
        length(requested.filter(fn(pair)=>!sameFields(pair.value,d.get(actual,pair.key),["kind","target","required"])))>0 {
        return string_concat("Reload changed bindings for asset part ",id);
    }
    return missing(id,actual);
}
pub fn checkScene(scene:j.Json,imports:j.Json)->String {
    let rows=placements(scene);
    var error:String=rows.error;
    for pair in d.fields(rows.snapshot) {
        if error=="" {error=check(pair.key,pair.value,d.get(d.get(imports,pair.key),"part"));}
    }
    return error;
}

// Compare revisions by stable identifiers. Only a binding to the same
// named socket or bone on both sides can have a changed world frame.
record Request {instance:String,current:Source,next:Source,file:String,expect:Option<f64>,}
record Report {instance:String,asset:String,part:String,fromRevision:f64,toRevision:f64,file:String,
    canReplace:Bool,elements:j.Json,bindings:List<j.Json>,blockers:List<j.Json>,error:String,}
record Replacement {scene:j.Json,report:Report,error:String,}
fn invalid(reason:String)->Report {
    return Report{instance:"",asset:"",part:"",fromRevision:0f64,toRevision:0f64,file:"",canReplace:false,
        elements:j.object([]),bindings:[],blockers:[],error:reason};
}
fn names(list:List<String>,indices:List<u32>)->j.Json {return j.array(indices.map(fn(i)=>j.text(list.at_or(i,""))));}
fn difference(before:j.Json,after:j.Json,key:String)->j.Member {
    let old=strings(d.get(before,key));
    let next=strings(d.get(after,key));
    let both=old.concat(next);
    let changes=rev.elements(old.map(fn(id)=>refs.slot(both,id)),next.map(fn(id)=>refs.slot(both,id)));
    return d.member(key,j.object([d.member("retained",names(both,changes.retained)),d.member("removed",names(both,changes.removed)),
        d.member("added",names(both,changes.added))]));
}
fn coords(value:j.Json)->List<f64> {
    return assets.numbers(d.get(value,"position")).concat(assets.numbers(d.get(value,"matrix")));
}
fn blocker(code:String,key:String,id:String)->j.Json {
    return j.object([d.member("code",j.text(code)),d.member(key,j.text(id))]);
}
record Comparison {rows:List<j.Json>,blockers:List<j.Json>,}
fn compare(before:j.Json,after:j.Json)->Comparison {
    var blockers:Buffer<j.Json>=Buffer.empty();
    var rows:Buffer<j.Json>=Buffer.empty();
    for pair in d.fields(d.get(before,"bindings")) {
        let b=pair.value;
        let updated=d.get(d.get(after,"bindings"),pair.key);
        let old=d.get(b,"resolved");
        let next=d.get(updated,"resolved");
        let state=rev.binding(old!=j.null(),next!=j.null(),d.get(b,"required")==j.boolean(true),coords(old),coords(next));
        if state.blocked {blockers=blockers.push(blocker("missing-required-binding","binding",pair.key));}
        let base=j.object([d.member("id",j.text(pair.key)),d.member("kind",d.get(b,"kind")),d.member("target",d.get(b,"target")),
            d.member("required",d.get(b,"required")),d.member("status",j.text(state.status))]);
        var row:j.Json=base;
        if old!=j.null() {row=d.overlay(row,[d.member("before",old)]);}
        if next!=j.null() {row=d.overlay(row,[d.member("after",next)]);}
        if state.changed {row=d.overlay(row,[d.member("frameChanged",j.boolean(true))]);}
        rows=rows.push(row);
    }
    return Comparison{rows:rows.freeze(),blockers:blockers.freeze()};
}
fn revised(row:j.Json,file:String,revision:f64)->j.Json {
    return d.overlay(row,[d.member("file",j.text(file)),d.member("revision",j.number(d.token(revision)))]);
}
fn changes(row:j.Json,before:j.Json,request:Request)->Report {
    let id=request.instance;
    let key=d.text(row,"part");
    let old=d.get(d.get(request.current.manifest,"parts"),key);
    let target=d.get(d.get(request.next.manifest,"parts"),key);
    let revision=d.number(d.get(request.next.manifest,"revision"));
    let candidate=revised(row,request.file,revision);
    let after=if target==j.null() {ok(j.null())} else {resolve(id,candidate,request.next)};
    if after.error!="" {return invalid(after.error);}
    let elements=j.object(groups().map(fn(k)=>difference(old,target,k)));
    let result=compare(before,after.snapshot);
    let missingPart:List<j.Json>=if target==j.null() {[blocker("missing-part","part",key)]} else {[]};
    let blockers=missingPart.concat(result.blockers);
    return Report{instance:id,asset:d.text(row,"asset"),part:key,fromRevision:d.number(d.get(row,"revision")),toRevision:revision,
        file:request.file,canReplace:length(blockers)==0,elements:elements,bindings:result.rows,blockers:blockers,error:""};
}
pub fn preview(scene:j.Json,request:Request)->Report {
    let all=placements(scene);
    if all.error!="" {return invalid(all.error);}
    let id=request.instance;
    let row=d.get(all.snapshot,id);
    if row==j.null() {return invalid(string_concat("Unknown asset placement ",id));}
    let revision=d.number(d.get(row,"revision"));
    let expected=request.expect.fold(fn(n)=>n,fn(unit)=>revision);
    if revision!=expected {
        let detail=string_concat(". Expected ",string_concat(d.token(expected),string_concat(", found ",d.token(revision))));
        return invalid(string_concat("Stale asset revision for ",string_concat(id,detail)));
    }
    let before=resolve(id,row,request.current);
    if before.error!="" {return invalid(before.error);}
    let asset=d.text(row,"asset");
    if d.text(request.next.manifest,"asset")!=asset || d.number(d.get(request.next.manifest,"revision"))==revision {
        return invalid(string_concat("Choose a different revision of asset ",asset));
    }
    if props.blank(request.file) {return invalid("Give the replacement source file");}
    return changes(row,before.snapshot,request);
}
pub fn replace(scene:j.Json,request:Request)->Replacement {
    let report=preview(scene,request);
    if report.error!="" {return Replacement{scene:scene,report:report,error:report.error};}
    if !report.canReplace {return Replacement{scene:scene,report:report,error:string_concat("Asset replacement blocked for ",request.instance)};}
    let parts=d.get(scene,"assetParts");
    let row=revised(d.get(parts,request.instance),request.file,report.toRevision);
    let updated=d.overlay(parts,[d.member(request.instance,row)]);
    return Replacement{scene:d.overlay(scene,[d.member("assetParts",updated)]),report:report,error:""};
}
pub fn edit(doc:d.Editor,request:Request)->d.Editor {
    let result=replace(d.get(doc.current,"environment"),request);
    if result.error!="" {return d.Editor{..doc,error:result.error};}
    let draft=if doc.label=="" {d.begin(doc,string_concat("Replace asset ",request.instance))} else {doc};
    let patch=d.Patch{metadata:[d.member("environment",result.scene)],upserts:[],removed:[]};
    let next=d.stage(draft,patch);
    return if doc.label=="" {d.commit(next)} else {next};
}
