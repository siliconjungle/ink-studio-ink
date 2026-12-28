module StudioAuthorPrefabReviewTest;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_families.ink" as f;
import "../src/portauthor_references.ink" as a;
import "../src/portauthor_tile_palette.ink" as m;
import "../src/portauthor_prefab_review.ink" as review;
import "../src/portauthor_scene_layers.ink" as layers;
// Original probe via node from Studio
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const K=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),...['p00-procedural','p23-authoring-document','kc-data','pu0-world-data','p23-procedural-parts','p23-parameter-bindings','p23-scene-prefabs'].map(read)].join('\n')+'\nreturn KIT')();
// const P=K.authoring.scenePrefabs, def=(revision,ids)=>K.procedural.model.prefab({model:'shed',revision,sections:{solids:ids.map(id=>({id,value:{},...(['left','right'].includes(id)&&{splitFrom:'wall'})}))}});
// const before={hut:def(1,['roof','wall'])},after={hut:def(2,['right','roof','left'])},scene={instances:{home:{prefab:'hut',overrides:[{path:'/solids/wall/tone'},{path:['solids','roof','x']}]},echo:{mirror:{source:'home'}}}};
// console.log(JSON.stringify(P.review(scene,before,after)[0]));
// const links=rows=>({instances:new Map([['home',{resolved:{...rows.hut,motion:{},effects:{}}}]])});
// const spec={solids:[{}],parameterBindings:{controls:{x:1},bindings:[{parameter:'x',path:'/solids/1/x'},{parameter:'x',path:['solids',2,'y']}]}};
// console.log(P.indexedTargets(spec,links(before),links(after)));
fn obj(k:String,v:j.Json)->j.Json {return j.object([d.member(k,v)]);}
fn definition(rev:u32,ids:List<String>)->j.Json {
    let solids=j.object(ids.map(fn(id)=>d.member(id,j.object([]))));
    let members=j.object(ids.map(fn(id)=>d.member(id,if id=="left" || id=="right" {j.text("wall")} else {j.null()})));
    let generation=j.object([d.member("version",m.integer(1)),m.text("model","shed"),d.member("sections",obj("solids",members))]);
    return obj("hut",j.object([d.member("revision",m.integer(rev)),d.member("solids",solids),d.member("generation",generation)]));
}
fn old()->j.Json {return definition(1,["roof","wall"]);}
fn next()->j.Json {return definition(2,["right","roof","left"]);}
fn source()->j.Json {
    let edits=j.array([obj("path",j.text("/solids/wall/tone")),obj("path",m.strings(["solids","roof","x"]))]);
    let home=j.object([m.text("prefab","hut"),d.member("overrides",edits)]);
    let echo=obj("mirror",obj("source",j.text("home")));
    return obj("instances",j.object([d.member("home",home),d.member("echo",echo)]));
}
fn test_review()->Bool {
    let report=review.review(source(),old(),next());
    let rows=a.items(report.snapshot);
    let home=rows.at_or(0,j.null());
    let generation=d.get(home,"generation");
    let overrides=f.values(home,"overrides");
    return rows.map(fn(v)=>d.text(v,"instance"))==["home","echo"] && d.get(generation,"ok")==j.boolean(true) &&
        d.get(home,"ok")==j.boolean(false) && d.get(overrides.at_or(0,j.null()),"descendants")==m.strings(["left","right"]) &&
        overrides.map(fn(v)=>d.text(v,"status"))==["split","preserved"] && d.get(rows.at_or(1,j.null()),"overrides")==j.array(overrides);
}
fn test_conflict()->Bool {
    let invalid=definition(2,["left","roof"]);
    let report=review.review(source(),old(),invalid);
    let generation=d.get(a.items(report.snapshot).at_or(0,j.null()),"generation");
    let conflicts=f.values(generation,"conflicts");
    let local=m.set(source(),"prefabs",old());
    return d.get(generation,"ok")==j.boolean(false) && d.text(conflicts.at_or(0,j.null()),"id")=="wall" &&
        d.text(conflicts.at_or(0,j.null()),"reason")=="A split needs multiple descendants in the same model and must retire the source ID" &&
        review.review(local,old(),invalid).snapshot==j.array([]);
}
fn spec()->j.Json {
    let paths=[j.text("/solids/1/x"),j.array([j.text("solids"),m.integer(2),j.text("y")])];
    let bindings=paths.map(fn(path)=>j.object([m.text("parameter","x"),d.member("path",path)]));
    let program=j.object([d.member("controls",obj("x",m.integer(1))),d.member("bindings",j.array(bindings))]);
    let home=obj("prefab",j.text("hut"));
    return j.object([m.text("id","hall"),d.member("solids",j.array([j.object([])])),d.member("instances",obj("home",home)),d.member("parameterBindings",program)]);
}
fn renamed(v:review.Address)->review.Address {return review.Address{..v,name:if v.name=="roof" {"right"} else {"roof"}};}
fn test_indices()->Bool {
    let scene=spec();
    let left=review.resolved(scene,old());
    let right=review.resolved(scene,next());
    let report=review.indexedTargets(scene,left,right,fn(v)=>v);
    let paths=a.items(report.snapshot).map(fn(row)=>d.get(row,"path"));
    return paths==[m.strings(["solids","1","x"]),j.array([j.text("solids"),m.integer(2),j.text("y")])] &&
        a.items(report.snapshot).map(fn(v)=>d.text(v,"reason"))==["indexed-parameter-target-moved","indexed-parameter-target-moved"];
}
fn test_remapped()->Bool {
    let scene=spec();
    let remapped=review.indexedTargets(scene,review.resolved(scene,old()),review.resolved(scene,next()),fn(v)=>renamed(v));
    return remapped.snapshot==j.array([]);
}
fn test_reopened()->Bool {
    let editor=layers.install(d.empty(4),spec(),old());
    let restored=d.restoreSession(d.empty(4),d.exportSession(editor));
    let report=review.inspect(restored,old(),next());
    return restored.error=="" && length(f.values(report.snapshot,"conflicts"))==2 && length(f.values(report.snapshot,"instances"))==1;
}
