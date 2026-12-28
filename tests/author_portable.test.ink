module Studio.AuthorPortable;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_references.ink" as refs;
import "../src/portauthor_portable.ink" as b;

// Run after the author_imports.test.ink probe with the pinned projectBundles.
// for(const [owner,ref] of [['rooms/a/b.json','..\\kit/./bell.wav'],['a/b','../'],['','  '],['','./水/../é.ogg'],['','a/../x ']])try{console.log(B.resolvePath(owner,ref))}catch(e){console.log(e.message)}
// const clip={frames:[{images:{body:'b'}},{time:3}]};
// const atlas={metadata:{name:'cast',cels:{replacements:[{images:{head:'h'},at:4}],transitions:[clip],silhouettes:[clip]}},images:{coat:'c'},unused:1};
// console.log(JSON.stringify(B.mapAtlasImages(atlas,x=>[x])));
fn test_resolve()->Bool {
    return b.resolvePath("rooms/a/b.json","..\\kit/./bell.wav")==Ok("rooms/kit/bell.wav") &&
        b.resolvePath("a/b.json","../../x")==Err("Project reference leaves the root: ../../x") &&
        b.resolvePath("a/b","../")==Err("Expected a project filename") &&
        b.resolvePath("","  ")==Err("Project references need local relative paths:   ") &&
        b.resolvePath("","./水/../é.ogg")==Ok("é.ogg") && b.resolvePath("","a/../x ")==Ok("x ");
}
fn field(key:String,v:j.Json)->j.Json {return j.object([d.member(key,v)]);}
fn atlas(h:j.Json,bod:j.Json,c:j.Json)->j.Json {
    let clip=field("frames",j.array([field("images",field("body",bod)),field("time",j.number("3"))]));
    let edit=j.object([d.member("at",j.number("4")),d.member("images",field("head",h))]);
    let cels=j.object([d.member("replacements",j.array([edit])),d.member("transitions",j.array([clip])),d.member("silhouettes",j.array([clip]))]);
    let metadata=j.object([d.member("name",j.text("cast")),d.member("cels",cels)]);
    return j.object([d.member("metadata",metadata),d.member("images",field("coat",c))]);
}
fn restore(mapped:j.Json)->j.Json {return b.mapAtlasImages(mapped,fn(v)=>refs.items(v).at_or(0,j.null()));}
fn test_atlas_roundtrip()->Bool {
    let original=atlas(j.text("h"),j.text("b"),j.text("c"));
    let source=d.overlay(original,[d.member("unused",j.number("1"))]);
    let mapped=b.mapAtlasImages(source,fn(v)=>j.array([v]));
    let expected=atlas(j.array([j.text("h")]),j.array([j.text("b")]),j.array([j.text("c")]));
    return mapped==expected && restore(mapped)==original;
}
