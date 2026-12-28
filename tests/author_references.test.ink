module Studio.AuthorReferences;
import "../src/portauthor_references.ink" as a;
import "../src/portauthor_document.ink" as d;
import "std:json" as j;

// Pinned Node probe in studio. Use R=A.assetReferences.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const A=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','pu0-world-data','p23-custom-properties','p23z-asset-references','p91-asset-meshes','p92-asset-textures'].map(read)].join('\n')+'\nreturn KIT.authoring')();
fn ref()->j.Json {return j.object([d.member("asset",j.text("town/Bell")),d.member("revision",j.number("3"))]);}
fn row()->j.Json {return d.overlay(ref(),[d.member("kind",j.text("sound")),d.member("file",j.text("../Bell.SOUND.JSON"))]);}
fn registry(entries:List<j.Json>)->j.Json {
    return j.object([d.member("format",j.text("ink-studio/asset-registry")),d.member("version",j.number("1")),d.member("entries",j.array(entries))]);
}
fn test_slots()->Bool {
    let invalid=j.object([d.member("asset",j.number("1")),d.member("revision",j.number("0"))]);
    return a.key(ref())=="town/Bell@3" && a.isRef(invalid) && !a.validRef(invalid) && a.validRef(ref()) &&
        a.validSlots(j.object([d.member("sound",ref())])) && !a.validSlots(j.object([d.member("audio",ref())])) &&
        !a.validRef(row()) && a.localFile("../x") && !a.localFile(" ../x") && !a.localFile("bell.wav ") && !a.localFile("/x");
}
fn test_compile()->Bool {
    let draft=a.compile(registry([row()]),true);
    let changed=d.overlay(row(),[d.member("revision",j.number("4")),d.member("kind",j.text("rig"))]);
    return draft.error=="" && a.bind(draft,ref(),Some(["sound"])).snapshot==row() &&
        a.compile(registry([row()]),false).error=="Invalid asset registry entry. Use a namespaced ID, exact revision, typed local file and SHA-256." &&
        a.compile(registry([row(),row()]),true).error=="Duplicate asset revision town/Bell@3" &&
        a.compile(registry([row(),changed]),true).error=="Asset kind changed across revisions of town/Bell" &&
        a.bind(draft,ref(),Some(["scene","rig"])).error=="town/Bell@3 has kind sound. Expected scene or rig.";
}
fn digest(value:j.Json,hash:String)->j.Json {return d.overlay(value,[d.member("sha256",j.text(hash))]);}
fn test_digest_bind()->Bool {
    let sha="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    let entry=digest(row(),sha);
    let published=a.compile(registry([entry]),false);
    let other=digest(ref(),"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb");
    return a.bind(published,digest(ref(),sha),None).snapshot==entry &&
        a.bind(published,other,None).error=="Asset reference SHA-256 does not match registry for town/Bell@3";
}
fn field(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn style(value:j.Json)->j.Json {return field("style",field("finish",field("look",field("effectPalettes",value))));}
fn test_restore_visual()->Bool {
    let scene=d.overlay(style(ref()),[d.member("cameraRig",ref())]);
    let resolved=a.visual(scene,"scene",fn(q)=>j.text(q.kind));
    let edited=d.overlay(resolved,[d.member("cameraRig",j.text("edited"))]);
    let saved=a.restoreScene(edited,scene,resolved,fn(q)=>q.current==q.resolved);
    let world=a.visual(field("visual",field("cameraRig",ref())),"world",fn(q)=>j.text(q.kind));
    return resolved==d.overlay(style(j.text("effect")),[d.member("cameraRig",j.text("rig"))]) &&
        saved==d.overlay(style(ref()),[d.member("cameraRig",j.text("edited"))]) && world==field("visual",field("cameraRig",j.text("rig")));
}
