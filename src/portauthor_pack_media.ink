module StudioAuthorPackMedia;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_families.ink" as f;
import "portauthor_packages.ink" as p;
import "portauthor_catalog.ink" as c;
import "portauthor_properties.ink" as props;

fn namespace(id:String)->String {
    let bytes=a.bytes(id);
    let n=string_byte_len(id);
    let end:u32=repeat_until(n,0,fn(i)=>bytes.at_or(i,0)==47,fn(i)=>fn(k)=>k+1);
    return string_slice(id,0,end).fold(fn(v)=>v,fn(e)=>"");
}
fn owned(id:String,pack:Option<String>)->Bool {
    return p.identifier(a.bytes(id),true) && pack.fold(fn(name)=>namespace(id)==name,fn(unit)=>true);
}
pub fn image(row:j.Json,pack:Option<String>)->d.View {
    let id=d.text(row,"id");
    if !a.only(row,["id","width","height","pixels"]) || !owned(id,pack) {
        return f.fail("An environment image needs a namespaced ID and RGBA data");
    }
    let pixels=f.vector(row,"pixels");
    if !c.dimensions(f.number(row,"width"),f.number(row,"height"),f64_from_u32(length(pixels))) || !c.pixels(pixels) {
        return f.fail(string_concat("Invalid environment image dimensions or RGBA bytes: ",id));
    }
    return f.ok(j.object(["id","width","height","pixels"].map(fn(k)=>d.member(k,d.get(row,k)))));
}
pub fn references(settings:j.Json)->d.View {
    let bands=f.values(d.get(d.get(settings,"look"),"horizonBands"),"bands");
    let images=bands.map(fn(b)=>d.get(b,"image")).filter(fn(v)=>d.has(v,"asset"));
    var valid:Bool=true;
    for ref in images {
        if !a.only(ref,["asset","revision"]) || !owned(d.text(ref,"asset"),None) || (d.has(ref,"revision") && !p.revision(f.number(ref,"revision"))) {
            valid=false;
        }
    }
    if !valid {return f.fail("An environment image reference needs an asset ID and optional positive pack revision");}
    return f.ok(j.array(images));
}
pub fn requireImage(packs:List<j.Json>,ref:j.Json)->d.View {
    let id=d.text(ref,"asset");
    let key=namespace(id);
    let pack=f.find(packs,key);
    let row=f.find(f.values(pack,"environmentImages"),id);
    if row==j.null() {return f.fail(string_concat("Unknown environment image: ",id));}
    let version=f.number(pack,"revision");
    if d.has(ref,"revision") && f.number(ref,"revision")!=version {
        let msg=string_concat(string_concat("Environment image ",id)," requires pack revision ");
        return f.fail(string_concat(string_concat(msg,d.token(f.number(ref,"revision"))),string_concat(", installed ",d.token(version))));
    }
    return f.ok(j.object([d.member("image",row),d.member("pack",j.text(key)),d.member("revision",d.get(pack,"revision"))]));
}
fn aesthetic(value:j.Json)->Bool {
    let tags=f.strings(d.get(value,"tags"));
    var valid:Bool=a.only(value,["description","tags"]) && f.label(d.text(value,"description"),400)!="" && length(tags)>0 && length(tags)<=24;
    for tag in tags {valid=valid && p.identifier(a.bytes(tag),false);}
    return valid && p.distinct(tags.map(fn(tag)=>a.slot(tags,tag)));
}
pub fn definition(row:j.Json,pack:Option<String>)->d.View {
    let label=f.label(d.text(row,"label"),100);
    if !a.only(row,["id","label","settings","aesthetic"]) || !owned(d.text(row,"id"),pack) || label=="" {
        return f.fail("An environment needs a namespaced ID, label and settings");
    }
    let settings=d.get(row,"settings");
    if !a.only(settings,c.fields().concat(["look"])) || !a.only(props.mapAt(settings,"look"),c.lookFields()) {
        return f.fail("Environment settings must use the portable environment or look fields");
    }
    if length(d.fields(settings))==0 {return f.fail("Environment settings cannot be empty");}
    let refs=references(settings);
    if refs.error!="" {return refs;}
    let base=j.object([d.member("id",d.get(row,"id")),d.member("label",j.text(label)),d.member("settings",settings)]);
    if !d.has(row,"aesthetic") {return f.ok(base);}
    let style=d.get(row,"aesthetic");
    if !aesthetic(style) {return f.fail("An aesthetic needs a description and unique lowercase tags");}
    let desc=f.label(d.text(style,"description"),400);
    let normalized=j.object([d.member("description",j.text(desc)),d.member("tags",d.get(style,"tags"))]);
    return f.ok(d.overlay(base,[d.member("aesthetic",normalized)]));
}
fn coefficient(group:String,key:String,value:j.Json)->Bool {
    let pair=a.only(value,["dry","wet"]);
    let dry=if pair {f.number(value,"dry")} else {d.number(value)};
    return c.property(group,key,dry,f.number(value,"wet"),pair,true);
}
fn material(row:j.Json,pack:String)->d.View {
    let label=f.label(d.text(row,"label"),100);
    let id=d.text(row,"id");
    if !a.only(row,c.materials().concat(["id","label","sounds"])) || !owned(id,Some(pack)) || label=="" {
        return f.fail("A physical material needs a name within its asset pack and a label");
    }
    var error:String="";
    for group in c.materials() {
        if error=="" && d.has(row,group) {
            let value=d.get(row,group);
            let fields=c.subfields(group);
            let msg=string_concat(string_concat("Invalid physical material ",id),string_concat(" ",group));
            if length(fields)==0 {
                if !coefficient(group,"",value) {error=msg;}
            } else {
                if !a.only(value,fields) || !c.shape(group,props.keys(value)) {error=msg;}
                for field in d.fields(value) {
                    if error=="" && !coefficient(group,field.key,field.value) {error=string_concat(msg,string_concat(".",field.key));}
                }
                if error!="" && (group=="fatigue" || group=="plastic") {error=string_concat("Invalid structural material ",group);}
            }
        }
    }
    if error!="" {return f.fail(error);}
    let sounds=props.mapAt(row,"sounds");
    if !a.only(sounds,["step","roll","impact","fracture"]) || length(d.fields(sounds).filter(fn(q)=>!c.name(a.bytes(f.string(q.value)),false,true)))>0 {
        return f.fail(string_concat("Invalid physical material sound cue on ",id));
    }
    return f.ok(d.overlay(row,[d.member("label",j.text(label))]));
}
// Palette-only policies. Do not silently discard unsupported render stages.
fn look(row:j.Json,pack:String)->d.View {
    let label=f.label(d.text(row,"label"),100);
    if !a.only(row,["id","label","params","palette"]) || !owned(d.text(row,"id"),Some(pack)) || label=="" || !a.only(props.mapAt(row,"params"),[]) {
        return f.fail("A look needs a namespaced ID, label and color stack, palette or lighting ramp");
    }
    let policy=d.get(row,"palette");
    let colors=f.values(policy,"palette");
    if !a.only(policy,["palette"]) || length(colors)==0 || length(colors.filter(fn(v)=>!c.color(a.bytes(f.string(v)))))>0 {
        return f.fail("Expected a palette of hexadecimal swatches");
    }
    return f.ok(j.object([d.member("id",d.get(row,"id")),d.member("label",j.text(label)),d.member("params",j.object([])),d.member("palette",policy)]));
}
