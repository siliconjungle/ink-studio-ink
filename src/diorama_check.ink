module Studio.DioramaCheck;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portscene_core.ink" as lens;
import "diorama_style.ink" as style;
import "diorama_lighting.ink" as lighting;
import "diorama_data.ink" as data;
import "diorama_values.ink" as val;
import "diorama_schema.ink" as schema;
import "diorama_validation.ink" as solids;

fn issue(path:String,msg:String)->data.Problem {return data.error(path,msg,"");}
fn group(row:j.Member)->List<data.Problem> {
    if is_finite(d.number(d.get(row.value,"blend"))) {return [];}
    return [data.error(val.child("groups",row.key),"a group says how far its members melt into each other","{ \"blend\": 0.2 }")];
}
fn partHint(name:String,parts:List<String>)->String {
    if length(parts)!=0 {return string_concat("parts: ",val.join(parts));}
    return val.cat(["mark a solid with \"part\": \"",name,"\""]);
}
fn part(row:j.Member,parts:List<String>)->List<data.Problem> {
    let key=row.key;
    let path=val.child("parts",key);
    let v=row.value;
    if !d.object(v) {return [issue(path,"a part definition must be an object")];}
    var out:List<data.Problem>=[];
    if !schema.contains(parts,key) {
        out=[data.error(path,val.cat(["no solid is marked as part \"",key,"\""]),partHint(key,parts))];
    }
    if d.has(v,"joint")&&!val.vector(d.get(v,"joint"),3) {
        out=out.concat([issue(val.child(path,"joint"),"a joint is a point [x, y, z]")]);
    }
    let parent=d.display(v,"parent");
    if d.has(v,"parent")&&!schema.contains(parts,parent) {
        out=out.concat([issue(val.child(path,"parent"),val.cat(["no part called \"",parent,"\""]))]);
    }
    if d.has(v,"parent")&&parent==key {out=out.concat([issue(val.child(path,"parent"),"a part cannot hang from itself")]);}
    if d.has(v,"label") {out=out.concat(val.value(d.get(v,"label"),"str",val.child(path,"label")));}
    return out.concat(val.known(v,path,["joint","parent","label"]));
}
record Chain {name:String,seen:List<String>,}
fn follow(c:Chain,parts:j.Json)->Chain {
    return Chain{name:d.text(d.get(parts,c.name),"parent"),seen:c.seen.concat([c.name])};
}
fn cycles(parts:j.Json)->List<data.Problem> {
    var out:List<data.Problem>=[];
    var checked:List<String>=[];
    for key in val.keys(parts) {
        let start=Chain{name:key,seen:[]};
        let visited=checked;
        let end=repeat_until(length(d.fields(parts)),start,
            fn(c)=>c.name==""||!d.has(parts,c.name)||schema.contains(visited,c.name)||schema.contains(c.seen,c.name),
            fn(i)=>fn(c)=>follow(c,parts));
        if schema.contains(end.seen,end.name)&&d.text(d.get(parts,end.name),"parent")!=end.name {
            out=out.concat([issue(val.cat(["parts.",end.name,".parent"]),"part parents form a cycle")]);
        }
        checked=checked.concat(end.seen);
    }
    return out;
}
fn references(v:j.Json,path:String,parts:List<String>)->List<data.Problem> {
    var out:List<data.Problem>=[];
    for key in ["part","follow"] {
        let name=d.text(v,key);
        if refs.string(d.get(v,key))&&!schema.contains(parts,name) {
            let msg=val.cat(["no part called \"",name,"\""]);
            let hint=val.suggest(name,parts,partHint(name,parts));
            out=out.concat([data.error(val.child(path,key),msg,hint)]);
        }
    }
    let times=refs.items(d.get(v,"keys")).filter(fn(n)=>is_finite(d.number(n)));
    if d.has(v,"keys")&&(!d.has(v,"loop")||d.number(d.get(v,"loop"))==0f64||length(times)<4) {
        out=out.concat([data.error(val.child(path,"keys"),"keys are times and values in turn, with \"loop\" saying how long before they repeat",
            "\"keys\": [0, 0, 1, 0.5, 2, 0], \"loop\": 2")]);
    }
    return out;
}
fn action(v:j.Json,path:String,motion:Bool,parts:List<String>,ctx:solids.Context)->List<data.Problem> {
    let choices=schema.actions(motion);
    let kind=if v==j.null() {"null"} else {d.display(v,"do")};
    if !schema.contains(choices,kind) {
        return [data.error(val.child(path,"do"),val.cat(["nothing called \"",kind,"\" to do here"]),string_concat("choices: ",val.join(choices)))];
    }
    let checks=solids.fieldChecks(v,path,schema.action(kind,motion),[]);
    var out:List<data.Problem>=checks.issues;
    for field in checks.pending {out=out.concat(solids.basic(field,ctx));}
    if !motion {
        for field in ["n","rate","strength"] {
            if d.number(d.get(v,field))<0f64 {out=out.concat([issue(val.child(path,field),"value must be nonnegative")]);}
        }
    }
    return out.concat(references(v,path,parts));
}
fn actions(spec:j.Json,key:String,parts:List<String>,ctx:solids.Context)->List<data.Problem> {
    if !d.has(spec,key) {return [];}
    let v=d.get(spec,key);
    if !refs.array(v) {return [issue(key,"this is a list")];}
    var i:u32=0;
    var out:List<data.Problem>=[];
    for q in refs.items(v) {
        out=out.concat(action(q,val.at(key,i),key=="motion",parts,ctx));
        i=i+1;
    }
    return out;
}
fn tap(v:j.Json,ctx:solids.Context)->List<data.Problem> {
    var out:List<data.Problem>=val.known(v,"tap",["do","colours","n"]);
    if !schema.contains(["dust","sparks","embers"],d.text(v,"do")) {
        out=out.concat([issue("tap.do","a tap can raise dust, sparks or embers")]);
    }
    if d.has(v,"colours") {out=out.concat(val.material(d.get(v,"colours"),"tap.colours",ctx.roles,ctx.colors));}
    return out;
}
fn fovOK(f:f64)->Bool {return f>0f64&&f<3.141592653589793f64;}
fn lensIssue(view:j.Json)->String {
    if d.has(view,"fov")&&d.has(view,"focalLength") {return "choose field of view or focal length";}
    let sensor=d.get(view,"sensorHeight");
    if sensor!=j.null()&&!val.positive(sensor) {return "Camera lens: sensor height must be positive millimeters";}
    if d.has(view,"focalLength") {
        let focal=d.get(view,"focalLength");
        if !val.positive(focal)||d.has(view,"sensorHeight")&&sensor==j.null() {
            return "Camera lens: focal length and sensor height must be positive millimeters";
        }
        let height=if sensor==j.null() {24f64} else {d.number(sensor)};
        if !fovOK(lens.fieldOfView(d.number(focal),height)) {return "Camera lens: lens must have a representable vertical field of view";}
    }
    if d.get(view,"fov")!=j.null()&&!fovOK(d.number(d.get(view,"fov"))) {return "Camera lens: vertical field of view must be in (0, pi)";}
    if d.has(view,"focusDistance")&&!val.positive(d.get(view,"focusDistance")) {return "Camera lens: focus distance must be positive";}
    return "";
}
fn camera(v:j.Json)->List<data.Problem> {
    var out:List<data.Problem>=val.known(v,"camera",["target","dist","pitch","yaw","sway","fov","focalLength","sensorHeight","focusDistance","composition","projection"]);
    if d.has(v,"target")&&!val.vector(d.get(v,"target"),3) {out=out.concat([issue("camera.target","three numbers [x, y, z]")]);}
    if d.has(v,"fov")&&!fovOK(d.number(d.get(v,"fov"))) {out=out.concat([issue("camera.fov","vertical radians between zero and pi")]);}
    let err=lensIssue(v);
    if err!="" {out=out.concat([issue("camera",err)]);}
    if d.has(v,"projection")&&!schema.contains(["perspective","orthographic"],d.text(v,"projection")) {
        out=out.concat([issue("camera.projection","expected perspective or orthographic")]);
    }
    return out;
}
fn sceneRules(spec:j.Json,ctx:solids.Context,fields:solids.Report)->List<data.Problem> {
    var out:List<data.Problem>=fields.issues;
    for row in d.fields(ctx.groups) {out=out.concat(group(row));}
    let defs=d.get(spec,"parts");
    for row in d.fields(defs) {out=out.concat(part(row,fields.parts));}
    out=out.concat(cycles(defs)).concat(actions(spec,"motion",fields.parts,ctx)).concat(actions(spec,"effects",fields.parts,ctx));
    if d.has(spec,"tap") {out=out.concat(tap(d.get(spec,"tap"),ctx));}
    if d.has(spec,"camera") {out=out.concat(camera(d.get(spec,"camera")));}
    if fields.area>150000f64 {
        let n=if is_finite(fields.area) {d.token(floor(fields.area/1000f64+0.5f64))} else {"Infinity"};
        let msg=val.cat(["about ",n,",000 splats by a rough count: heavy on a phone"]);
        out=out.concat([data.warning("solids",msg,"coarser \"res\" on the big solids brings it down fastest")]);
    }
    return out;
}
fn lightingRules(spec:j.Json,st:style.Style)->List<data.Problem> {
    if !d.has(spec,"assetPacks")&&!d.has(spec,"environmentPreset") {return [];}
    return lighting.catalogFor(spec).fold(fn(table)=>lighting.finish(spec,st.finish,table).fold(fn(v)=>[],fn(e)=>[issue("environmentPreset",e)]),
        fn(e)=>[issue("assetPacks",e)]);
}
fn styled(spec:j.Json,meshes:j.Json,st:style.Style)->List<data.Problem> {
    let res=d.number(d.get(st.finish,"res"));
    let ctx=solids.Context{groups:d.get(spec,"groups"),roles:st.roles,colors:length(refs.items(st.palette)),meshes:meshes,
        res:if is_finite(res)&&res!=0f64 {res} else {0.09f64},region:d.get(spec,"brushRegion")!=j.null()};
    let fields=solids.inspect(d.get(spec,"solids"),ctx);
    return lightingRules(spec,st).concat(val.palette(st.palette,st.roles)).concat(sceneRules(spec,ctx,fields));
}
// Validate the resolved authoring document. Specialized look, timeline,
// brush and data-input compilers are not part of this validation pass.
pub fn checkWith(spec:j.Json,registry:j.Json,meshes:j.Json)->List<data.Problem> {
    if spec==j.null() {return [issue("paintingWaves","Cannot read properties of null (reading 'paintingWaves')")];}
    if !d.object(spec) {return [data.error("","a diorama is an object","start with { \"id\": ..., \"solids\": [ ... ] }")];}
    var out:List<data.Problem>=val.known(spec,"",schema.top());
    if !val.asciiName(d.text(spec,"id"),false) {
        out=out.concat([data.error("id","a diorama needs an id of small letters, digits and dashes","for example \"old-shrine\"")]);
    }
    let styles=["slate","moss","ember"].concat(val.keys(registry).filter(fn(k)=>!schema.contains(["slate","moss","ember"],k)));
    let msg=val.cat(["there is no style called \"",d.display(spec,"style"),"\""]);
    let unknown=data.error("style",msg,string_concat("styles: ",val.join(styles)));
    let checks=style.styleOf(spec,registry).fold(fn(option)=>option.fold(fn(st)=>styled(spec,meshes,st),fn(u)=>[unknown]),fn(e)=>[issue("style",e)]);
    return out.concat(checks);
}
pub fn check(spec:j.Json)->List<data.Problem> {return checkWith(spec,j.object([]),j.object([]));}
pub fn buildError(spec:j.Json,issues:List<data.Problem>)->String {
    let errors=issues.filter(fn(p)=>p.level=="error");
    let n=length(errors);
    if n==0 {return "";}
    let id=if spec==j.null() {"null"} else {d.display(spec,"id")};
    return val.cat(["diorama \"",id,"\" has ",d.token(f64_from_u32(n)),if n==1 {" mistake:\n"} else {" mistakes:\n"},data.report(errors)]);
}
