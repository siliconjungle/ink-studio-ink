module Studio.DioramaValidation;
import "std:json" as j;
import "rig.ink" as r;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as refs;
import "portauthor_records.ink" as records;
import "portauthor_assets.ink" as assets;
import "geometry_math.ink" as geom;
import "diorama_data.ink" as data;
import "diorama_values.ink" as val;
import "diorama_schema.ink" as schema;
import "diorama_marks.ink" as marks;
import "diorama_charts.ink" as charts;
import "diorama_space.ink" as space;
import "diorama_frames.ink" as frames;

record Context {groups:j.Json,roles:j.Json,colors:u32,meshes:j.Json,res:f64,region:Bool,}
record Rule {value:j.Json,path:String,kind:String,inner:Bool,duplicate:Bool,}
record Checks {issues:List<data.Problem>,pending:List<Rule>,}
record Report {issues:List<data.Problem>,ids:List<j.Json>,parts:List<String>,area:f64,}
record Walk {report:Report,pending:List<Rule>,}

fn issue(path:String,msg:String)->data.Problem {return data.error(path,msg,"");}
fn flag(v:j.Json,key:String)->Bool {return d.get(v,key)==j.boolean(true);}
fn task(row:j.Json,path:String,kind:String)->Rule {return Rule{value:row,path:path,kind:kind,inner:true,duplicate:false};}
fn bad(p:data.Problem)->Checks {return Checks{issues:[p],pending:[]};}
fn fieldChecks(row:j.Json,path:String,def:schema.Definition,extra:List<schema.Field>)->Checks {
    let all=extra.concat(def.need).concat(def.may);
    let allowed=["kind","do"].concat(all.map(fn(f)=>f.key));
    var issues:List<data.Problem>=val.known(row,path,allowed);
    let kind=if d.has(row,"kind") {d.text(row,"kind")} else {d.text(row,"do")};
    for f in def.need {
        if !d.has(row,f.key) {
            let hint=val.cat(["a ",kind," needs: ",val.join(def.need.map(fn(q)=>q.key))]);
            issues=issues.concat([data.error(val.child(path,f.key),"missing",hint)]);
        }
    }
    var pending:Buffer<Rule>=Buffer.empty();
    for f in all {
        if f.kind!=""&&d.has(row,f.key) {pending=pending.push(task(d.get(row,f.key),val.child(path,f.key),f.kind));}
    }
    return Checks{issues:issues,pending:pending.freeze()};
}
fn basic(rule:Rule,ctx:Context)->List<data.Problem> {
    if rule.kind=="mat" {return val.material(rule.value,rule.path,ctx.roles,ctx.colors);}
    return val.value(rule.value,rule.kind,rule.path);
}
fn enter(rule:Rule)->Checks {
    let row=rule.value;
    let path=rule.path;
    let kinds=schema.kinds();
    if !d.object(row)&&!refs.array(row) {
        return bad(data.error(path,"a solid is an object with a \"kind\"",string_concat("kinds: ",val.join(kinds))));
    }
    let k=d.display(row,"kind");
    if !schema.contains(kinds,k) {
        let hint=val.suggest(k,kinds,string_concat("kinds: ",val.join(kinds)));
        return bad(data.error(val.child(path,"kind"),val.cat(["no kind of solid called \"",k,"\""]),hint));
    }
    let first=fieldChecks(row,path,schema.solid(k),schema.common());
    return Checks{..first,pending:first.pending.concat([Rule{..rule,kind:"attachments"}])};
}
fn socket(row:j.Member)->Bool {
    let v=row.value;
    if !records.worldName(row.key)||!d.object(v)||!refs.only(v,["p","dir"])||!val.vector(d.get(v,"p"),3) {return false;}
    return !d.has(v,"dir")||frames.pointValue(d.get(v,"dir")).fold(fn(p)=>geom.len(p)>1e-9f64,fn(u)=>false);
}
fn exterior(row:j.Json,inner:Bool)->Bool {
    return d.text(row,"id")!=""&&!inner&&!flag(row,"carve")&&!flag(row,"ghost")&&!flag(row,"hold")&&d.text(row,"kind")!="ground";
}
fn modifiers(raw:j.Json,path:String)->List<Rule> {
    var ids:List<j.Json>=[];
    var pending:Buffer<Rule>=Buffer.empty();
    var i:u32=0;
    for row in refs.items(raw) {
        let id=d.get(row,"id");
        let dup=foldl(ids,false,fn(v)=>fn(exists)=>exists||v==id);
        pending=pending.push(Rule{..task(row,val.at(path,i),"modifier"),duplicate:dup});
        ids=ids.concat([id]);
        i=i+1;
    }
    return pending.freeze();
}
fn attachments(rule:Rule,ctx:Context)->Checks {
    let row=rule.value;
    let path=rule.path;
    let kind=d.text(row,"kind");
    let outer=exterior(row,rule.inner);
    var out:List<data.Problem>=[];
    if kind=="sweep" {
        let error=marks.sweep(row);
        if error!="" {out=[issue(path,error)];}
    }
    if d.has(row,"sockets") {
        let sockets=d.get(row,"sockets");
        let valid=outer&&!ctx.region&&d.object(sockets)&&foldl(d.fields(sockets),true,fn(item)=>fn(ok)=>ok&&socket(item));
        if !valid {out=out.concat([issue(val.child(path,"sockets"),"solid sockets need stable names and rest points, with optional nonzero directions")]);}
    }
    if d.has(row,"deliveryHelper")&&!outer {
        out=out.concat([issue(val.child(path,"deliveryHelper"),"A delivery helper needs a named, finite exterior solid")]);
    }
    let stack=modifiers(d.get(row,"modifiers"),val.child(path,"modifiers"));
    return Checks{issues:out.concat(surface(row,path,kind,outer)),pending:stack.concat([Rule{..rule,kind:"finish"}])};
}
fn surface(row:j.Json,path:String,kind:String,outer:Bool)->List<data.Problem> {
    var out:List<data.Problem>=[];
    if kind=="body-shape" {
        let half=assets.numbers(d.get(row,"half"));
        if !val.vector(d.get(row,"half"),3)||length(half.filter(fn(n)=>n<0f64))>0||
            (d.has(row,"collider")==d.has(row,"bend"))||d.has(row,"turn") {
            out=out.concat([issue(path,"Retain a collider or a bent box with finite half extents and a solid transform")]);
        } else {
            if d.has(row,"bend")&&length(half.filter(fn(n)=>n<=0f64))>0 {out=out.concat([issue(path,"Bent boxes need positive half extents")]);}
        }
    }
    if d.has(row,"bodySurface")&&kind!="box"&&!(kind=="body-shape"&&d.has(row,"bend")) {
        out=out.concat([issue(val.child(path,"bodySurface"),"A retained body surface needs a box or bent box")]);
    }
    if d.has(row,"surfaceState") {
        let err=charts.projection(d.get(row,"surfaceState")).fold(fn(p)=>"",fn(e)=>e);
        if err!="" {out=out.concat([issue(val.child(path,"surfaceState"),err)]);}
    }
    if !outer {
        for field in ["sdfPaint","sdfSpray","sdfProtection"] {
            if d.has(row,field) {
                let label=if field=="sdfPaint" {"SDF paint"} else {if field=="sdfSpray" {"Volume spray"} else {"SDF protection"}};
                out=out.concat([issue(val.child(path,field),string_concat(label," needs a named, finite exterior solid"))]);
            }
        }
    }
    return out;
}
fn modifier(rule:Rule)->Checks {
    let row=rule.value;
    let path=rule.path;
    if !d.object(row) {return bad(issue(path,"a modifier is an object"));}
    var out:List<data.Problem>=[];
    if rule.duplicate||!val.name(d.get(row,"id")) {
        out=[issue(val.child(path,"id"),"modifier IDs must be nonempty and unique within the stack")];
    }
    let k=d.text(row,"kind");
    let kinds=schema.modifiers();
    if !schema.contains(kinds,k) {
        let p=data.error(val.child(path,"kind"),"unknown sculpt modifier",string_concat("kinds: ",val.join(kinds)));
        return Checks{issues:out.concat([p]),pending:[]};
    }
    let first=fieldChecks(row,path,schema.operation(k,true),schema.modifierFields());
    return Checks{issues:out.concat(first.issues),pending:first.pending.concat([Rule{..rule,kind:"modifierEnd"}])};
}
fn optionCount(row:j.Json,keys:List<String>)->u32 {return length(keys.filter(fn(k)=>d.has(row,k)));}
fn whole(n:f64)->Bool {return n>0f64&&n==floor(n)&&n<=9007199254740991f64;}
fn stretch(v:j.Json)->Bool {
    return val.vector(v,3)&&foldl(assets.numbers(v),true,fn(n)=>fn(ok)=>ok&&n>=0.02f64&&n<=20f64);
}
fn deform(row:j.Json,path:String,modifier:Bool)->List<data.Problem> {
    let k=d.text(row,"kind");
    var out:List<data.Problem>=[];
    if k=="fold" {
        let n=optionCount(row,["polar","mirror","repeat"]);
        if !modifier&&n==0 {return [issue(path,"a fold needs one of polar, mirror, repeat")];}
        if modifier {
            if n!=1 {out=[issue(path,"a fold needs exactly one of polar, mirror or repeat")];}
            if d.has(row,"polar")&&!whole(d.number(d.get(row,"polar"))) {
                out=out.concat([issue(val.child(path,"polar"),"polar needs a positive whole repeat count")]);
            }
            let counts=d.get(row,"count");
            if d.has(row,"count")&&(!val.vector(counts,3)||length(assets.numbers(counts).filter(fn(v)=>!whole(v)))>0) {
                out=out.concat([issue(val.child(path,"count"),"repeat counts must be positive whole numbers")]);
            }
        }
    }
    if k=="warp" {
        let n=optionCount(row,["twist","bend","taper","stretch"]);
        if !modifier&&n==0 {return [issue(path,"a warp needs a twist, bend, taper, or stretch")];}
        if modifier&&(n!=1||d.number(d.get(row,"twist"))==0f64||d.number(d.get(row,"bend"))==0f64) {
            out=[issue(path,"a warp needs one nonzero twist or bend, a taper, or a stretch")];
        }
        if d.has(row,"stretch")&&(!stretch(d.get(row,"stretch"))||(!modifier&&n!=1)) {
            let tail=if modifier {""} else {" and its own warp"};
            out=out.concat([issue(val.child(path,"stretch"),string_concat("a stretch needs three axis factors from 0.02 to 20",tail))]);
        }
        let taper=d.get(row,"taper");
        if modifier&&d.has(row,"taper")&&(!val.vector(taper,2)||length(assets.numbers(taper).filter(fn(n)=>n<=0f64))>0) {
            out=out.concat([issue(val.child(path,"taper"),"taper needs two positive scale factors")]);
        }
    }
    return out;
}
fn modifierEnd(rule:Rule,ctx:Context)->List<data.Problem> {
    let row=rule.value;
    let path=rule.path;
    let k=d.text(row,"kind");
    var out:List<data.Problem>=[];
    if d.has(row,"do") {out=[issue(val.child(path,"do"),"a sculpt modifier uses kind")];}
    let cap=d.get(row,"cutSurface");
    if k=="mask"&&d.object(cap) {
        let at=val.child(path,"cutSurface");
        out=out.concat(val.known(cap,at,["material"]));
        if d.has(cap,"material") {out=out.concat(val.material(d.get(cap,"material"),val.child(at,"material"),ctx.roles,ctx.colors));}
    }
    if d.has(row,"snapGroup")&&(!d.has(row,"snap")||!val.name(d.get(row,"snapGroup"))) {
        out=out.concat([issue(val.child(path,"snapGroup"),"a named snap group needs snap settings")]);
    }
    if k=="clip-plane"&&frames.pointValue(d.get(row,"normal")).fold(fn(n)=>geom.len(n)<1e-8f64,fn(u)=>false) {
        out=out.concat([issue(val.child(path,"normal"),"a clip plane needs a nonzero normal")]);
    }
    return out.concat(deform(row,path,true));
}

fn naming(rule:Rule,seen:List<j.Json>)->List<data.Problem> {
    let row=rule.value;
    let path=rule.path;
    let id=d.get(row,"id");
    var out:List<data.Problem>=[];
    if d.has(row,"id")&&foldl(seen,false,fn(v)=>fn(found)=>found||v==id) {
        out=[issue(val.child(path,"id"),val.cat(["two solids are called \"",val.word(id),"\""]))];
    }
    for key in ["tags","prefabs"] {
        let list=d.get(row,key);
        if d.has(row,key)&&(!refs.array(list)||length(refs.items(list).filter(fn(v)=>!val.name(v)))>0) {
            out=out.concat([issue(val.child(path,key),string_concat(key," must be a list of names"))]);
        }
    }
    if d.has(row,"surfaceId")&&!val.name(d.get(row,"surfaceId")) {
        out=out.concat([issue(val.child(path,"surfaceId"),"surfaceId must be a name")]);
    }
    return out;
}
fn associations(rule:Rule,ctx:Context)->List<data.Problem> {
    let row=rule.value;
    let path=rule.path;
    let part=d.text(row,"part");
    let group=d.display(row,"group");
    let kind=d.text(row,"kind");
    var out:List<data.Problem>=[];
    if part!=""&&rule.inner {
        out=[data.error(val.child(path,"part"),"a solid inside another cannot be a part of its own","put \"part\" on the outer one")];
    }
    if d.has(row,"group")&&d.get(ctx.groups,group)==j.null() {
        let msg=val.cat(["no group called \"",group,"\""]);
        let hint=val.cat(["groups are declared at the top: \"groups\": { \"",group,"\": { \"blend\": 0.2 } }"]);
        out=out.concat([data.error(val.child(path,"group"),msg,hint)]);
    }
    if flag(row,"carve")&&part!="" {out=out.concat([issue(path,"a carving cannot be a moving part")]);}
    if flag(row,"separate")&&((kind!="ball"&&kind!="torus")||flag(row,"carve")||d.text(row,"group")!=""||flag(row,"hold")||rule.inner) {
        out=out.concat([issue(val.child(path,"separate"),"separate model geometry needs an independent ball or torus")]);
    }
    let asset=d.text(row,"asset");
    if kind=="mesh"&&refs.string(d.get(row,"asset"))&&!d.has(ctx.meshes,asset) {
        let hint=if length(d.fields(ctx.meshes))>0 {string_concat("meshes: ",val.join(val.keys(ctx.meshes)))} else {
            val.cat(["pass { assets: { \"",asset,"\": mesh } } when building"])};
        out=out.concat([data.error(val.child(path,"asset"),val.cat(["no mesh called \"",asset,"\" was handed in"]),hint)]);
    }
    return out;
}
fn area(row:j.Json,scale:f64,res:f64)->f64 {
    let raw=d.get(row,"r");
    let radius=d.number(raw);
    let half=frames.pointValue(d.get(row,"half"));
    let ground=if d.text(row,"kind")=="ground" {assets.num(row,"rad",8f64)*0.56f64} else {1f64};
    let rough=frames.pointValue(raw).fold(fn(p)=>r.max(p.x,r.max(p.y,p.z)),fn(u)=>half.fold(fn(p)=>geom.len(p),fn(t)=>ground));
    let width=scale*(if is_finite(radius) {radius} else {rough});
    return 12.6f64*(width*width)/(res*res);
}
fn finish(rule:Rule,ctx:Context,report:Report)->Report {
    let row=rule.value;
    let transform=frames.solidTransform(frames.field(row,"transform"));
    let scale=transform.fold(fn(t)=>t.fold(fn(v)=>v.scale,fn(u)=>1f64),fn(e)=>1f64);
    let error=transform.fold(fn(t)=>"",fn(e)=>e);
    var out:List<data.Problem>=report.issues;
    if error!="" {out=out.concat([issue(val.child(rule.path,"transform"),error)]);}
    if d.has(row,"restAffine") {
        let err=space.carrier(row).fold(fn(t)=>"",fn(e)=>e);
        if err!="" {out=out.concat([issue(val.child(rule.path,"restAffine"),err)]);}
    }
    if d.text(row,"kind")=="stroke"||d.text(row,"kind")=="fill" {
        let err=marks.drawing(row);
        if err!="" {out=out.concat([issue(rule.path,err)]);}
    }
    out=out.concat(naming(rule,report.ids)).concat(associations(rule,ctx)).concat(deform(row,rule.path,false));
    let res=d.number(d.get(row,"res"));
    if is_finite(res)&&res<0.03f64 {
        let msg=val.cat(["a grain of ",d.token(res)," is very fine"]);
        out=out.concat([data.warning(val.child(rule.path,"res"),msg,"most solids want 0.06 to 0.15; the count goes up with the square")]);
    }
    let part=d.text(row,"part");
    let parts=if part==""||rule.inner||schema.contains(report.parts,part) {report.parts} else {report.parts.concat([part])};
    let ids=if d.has(row,"id") {report.ids.concat([d.get(row,"id")])} else {report.ids};
    let extra=if rule.inner||flag(row,"carve") {0f64} else {area(row,scale,if is_finite(res) {res} else {ctx.res})};
    return Report{issues:out,ids:ids,parts:parts,area:report.area+extra};
}
fn checks(rule:Rule,ctx:Context)->Checks {
    if rule.kind=="solid" {return enter(rule);}
    if rule.kind=="attachments" {return attachments(rule,ctx);}
    if rule.kind=="modifier" {return modifier(rule);}
    if rule.kind=="modifierEnd" {return Checks{issues:modifierEnd(rule,ctx),pending:[]};}
    return Checks{issues:basic(rule,ctx),pending:[]};
}
// Use an explicit work list. Nested operands and disabled modifier tools
// must be validated before the enclosing solid's ID is registered.
fn step(state:Walk,ctx:Context)->Walk {
    let next=state.pending.at_or(0,task(j.null(),"",""));
    let rest=state.pending.drop(1);
    if next.kind=="finish" {return Walk{report:finish(next,ctx,state.report),pending:rest};}
    let more=checks(next,ctx);
    let all=Report{..state.report,issues:state.report.issues.concat(more.issues)};
    return Walk{report:all,pending:more.pending.concat(rest)};
}
fn inspect(rows:j.Json,ctx:Context)->Report {
    let empty=Report{issues:[],ids:[],parts:[],area:0f64};
    if !refs.array(rows) {
        let hint="for example [{ \"kind\": \"ground\", \"mat\": \"earth\" }, { \"kind\": \"ball\", \"at\": [0, 1, 0], \"r\": 1, \"mat\": \"stone\" }]";
        return Report{..empty,issues:[data.error("solids","a diorama needs a list of solids",hint)]};
    }
    let roots=refs.items(rows).map_indexed(fn(i)=>fn(s)=>Rule{..task(s,val.at("solids",i),"solid"),inner:false});
    let start=Walk{report:empty,pending:roots};
    let end=repeat_until(4294967295,start,fn(state)=>length(state.pending)==0,fn(i)=>fn(state)=>step(state,ctx));
    return end.report;
}
