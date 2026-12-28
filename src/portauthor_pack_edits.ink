module StudioAuthorPackEdits;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_references.ink" as a;
import "portauthor_families.ink" as f;
import "portauthor_packages.ink" as p;
import "portauthor_pack_media.ink" as media;
import "portauthor_pack_catalog.ink" as cat;
import "portauthor_packs.ink" as packs;
import "portauthor_mutations.ink" as edits;

fn increment(row:j.Json,key:String)->j.Member {
    return d.member(key,j.number(d.token(p.increment(f.number(row,key)))));
}
fn update(pack:j.Json,kind:String,rows:List<j.Json>)->d.View {
    return packs.manifest(d.overlay(pack,[increment(pack,"revision"),d.member(kind,j.array(rows))]));
}
fn revise(input:j.Json,kind:String,id:String,changes:j.Json,fields:List<String>,unknown:String,invalid:String)->d.View {
    let normalized=packs.manifest(input);
    if normalized.error!="" {return normalized;}
    let pack=normalized.snapshot;
    let rows=f.values(pack,kind);
    let previous=f.find(rows,id);
    if previous==j.null() {return f.fail(string_concat(unknown,id));}
    if !a.only(changes,fields) {return f.fail(invalid);}
    let merged=d.overlay(previous,d.fields(changes));
    let staged=packs.manifest(d.overlay(pack,[d.member(kind,j.array(packs.replace(rows,merged)))]));
    if staged.error!="" {return staged;}
    let next=f.find(f.values(staged.snapshot,kind),id);
    if packs.equal(previous,next) {return normalized;}
    let value=if kind=="families" {d.overlay(next,[increment(previous,"version")])} else {next};
    return update(pack,kind,packs.replace(rows,value));
}
pub fn reviseFamily(input:j.Json,id:String,changes:j.Json)->d.View {
    return revise(input,"families",id,changes,["label","tags","bounds","sockets","variants"],
        "Unknown asset family: ","Asset revision needs editable family fields");
}
pub fn reviseEnvironment(input:j.Json,id:String,changes:j.Json)->d.View {
    return revise(input,"environments",id,changes,["label","settings","aesthetic"],
        "Unknown environment preset: ","Environment revision needs a label, settings or aesthetic");
}
pub fn reviseLook(input:j.Json,id:String,changes:j.Json)->d.View {
    return revise(input,"looks",id,changes,["label","params","stack","palette","lightingRamp","mask","stage","paletteStage","order","weight"],
        "Unknown look asset: ","Look revision needs editable look fields");
}
pub fn savePaletteLook(value:j.Json,input:Option<j.Json>)->d.View {
    let normalized=input.fold(fn(row)=>packs.manifest(row),fn(unit)=>f.ok(j.null()));
    if normalized.error!="" {return normalized;}
    let pack=normalized.snapshot;
    let id=d.text(value,"id");
    let name=media.namespace(id);
    if pack!=j.null() && d.text(pack,"id")!=name {return f.fail(string_concat("Palette look must belong to pack ",d.text(pack,"id")));}
    if !a.only(value,["id","label","palette"]) || !media.owned(id,None) || !d.has(value,"palette") {
        return f.fail("A palette finding needs a namespaced ID and approved ramp or palette settings");
    }
    if length(f.values(value,"palette"))==0 {return f.fail("An approved palette needs at least one swatch");}
    let rows=f.values(pack,"looks");
    let previous=f.find(rows,id);
    let label=if d.has(value,"label") {d.get(value,"label")} else {d.get(previous,"label")};
    let policy=j.object([d.member("palette",d.get(value,"palette"))]);
    let changes=j.object([d.member("label",label),d.member("palette",policy)]);
    if previous!=j.null() {return reviseLook(pack,id,changes);}
    let next=media.look(d.overlay(changes,[d.member("id",j.text(id))]),name);
    if next.error!="" {return next;}
    if pack!=j.null() {return update(pack,"looks",rows.concat([next.snapshot]));}
    return packs.manifest(j.object([d.member("format",j.text("ink-studio/asset-pack")),d.member("version",j.number("1")),
        d.member("id",j.text(name)),d.member("revision",j.number("1")),d.member("title",d.get(next.snapshot,"label")),
        d.member("looks",j.array([next.snapshot]))]));
}

// Store a portable bundle with the selection in the same undoable environment
// patch. Replacing the entire map also removes disabled replacement chains.
pub fn installed(s:d.Editor)->List<j.Json> {
    return f.values(d.get(d.get(s.current,"environment"),"assetBundle"),"packs");
}
pub fn exportBundle(s:d.Editor,ids:Option<List<String>>)->d.View {return packs.bundle(installed(s),ids);}
pub fn restore(s:d.Editor,base:List<j.Json>)->cat.Selection {
    let env=d.get(s.current,"environment");
    let catalog=cat.create(base,installed(s));
    return cat.compile(catalog,f.strings(d.get(env,"assetPacks")));
}
pub fn install(s:d.Editor,base:List<j.Json>,payload:j.Json,enabled:List<String>)->d.Editor {
    let result=packs.merge(installed(s),payload);
    if result.error!="" {return d.Editor{..s,error:result.error};}
    let catalog=cat.create(base,result.packs);
    let active=cat.compile(catalog,enabled);
    if active.error!="" {return d.Editor{..s,error:active.error};}
    let archive=j.object([d.member("format",j.text("ink-studio/asset-bundle")),d.member("version",j.number("1")),d.member("packs",j.array(result.packs))]);
    let env=d.overlay(d.get(s.current,"environment"),[d.member("assetBundle",archive),d.member("assetPacks",j.array(enabled.map(fn(id)=>j.text(id)))),
        d.member("assetReplacements",active.replacements)]);
    return edits.write(s,"Install asset packs",[d.member("environment",env)],[]);
}
