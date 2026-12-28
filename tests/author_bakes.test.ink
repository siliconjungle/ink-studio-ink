module StudioAuthorBakesTest;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_bakes.ink" as b;
// Run node on stdin from Studio against the pinned original.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const B=Function('KIT',read('p23-bake-cache')+';return KIT.authoring.bakeCache')({authoring:{}});
// const prior={extra:1,back:new Int32Array(),data:new Float32Array(16),moving:new Int32Array(),count:1,fine:new Float32Array(1),pix:new Float32Array(2)};
// const next={...prior,data:new Float32Array(16),fine:new Float32Array([-0]),pix:new Float32Array(3)};
// next.data[2]=-0;const diff=B.frameDiff(prior,next);
// console.log(Object.keys(B.pack(prior)),B.isPacked(prior),diff.changedRows,diff.changedFineRows,diff.changedPatternRows);
// let cache=B.create({maxBytes:28});const kind='w';
// cache.write(kind,'a',1);cache.write(kind,'b',2);console.log(cache.read(kind,'a'));cache.write(kind,'c',3); console.log(cache.read(kind,'b'),cache.stats());
// console.log(B.signature({z:-0,a:[null,true,'🌲']}),B.sceneKey({camera:1,name:'hall',id:'t'},false,{}));
// cache=B.create({maxBytes:200});cache.write('w','🌲',{ink:[1,'🌲']});console.log(cache.stats());
fn floats(name:String,values:List<u32>)->b.Channel {return b.words(name,"Float32Array",values);}
fn buffers()->List<b.Channel> {
    return [b.field("extra",j.number("1")),b.words("back","Int32Array",[]),b.words("moving","Int32Array",[]),b.field("count",j.number("1"))];
}
fn original()->List<b.Channel> {
    let zeros:Buffer<u32>=buffer_fill(16,0);
    return buffers().concat([floats("data",zeros.freeze()),floats("fine",[0]),floats("pix",[0,0])]);
}
fn test_pack()->Bool {
    let packed=b.pack(original());
    return packed.map(fn(row)=>row.name)==["data","count","pix","fine","moving","back"] && b.isPacked(packed) &&
        !b.isPacked(buffers()) && !b.isPacked(packed.take(5));
}
fn test_diff()->Bool {
    let words:Buffer<u32>=buffer_fill(16,0);
    let next=buffers().concat([floats("data",words.set(2,2147483648).freeze()),floats("fine",[2147483648]),floats("pix",[0,0,0])]);
    let changed=b.frameDiff(original(),next);
    let anim=next.concat([b.field("anim",j.array([]))]);
    return changed.fold(fn(v)=>v.previousWorld==original() && v.changedRows==[0] && v.changedFineRows==Some([0]) && v.changedPatternRows==None,fn(unit)=>false) &&
        b.frameDiff(original(),anim)==None && b.frameDiff(original(),buffers())==None;
}
fn test_signature()->Bool {
    let value=j.object([d.member("z",j.number("-0")),d.member("a",j.array([j.null(),j.boolean(true),j.text("🌲")]))]);
    return b.signature(value)=="[1,[\"object\",[[\"z\",[\"number\",\"-0\"]],[\"a\",[\"array\",[[\"null\"],[\"boolean\",true],[\"string\",\"🌲\"]]]]]]]";
}
fn test_scene()->Bool {
    let scene=j.object([d.member("camera",j.number("1")),d.member("name",j.text("hall")),d.member("id",j.text("t"))]);
    let empty=j.object([]);
    let globals=j.object([d.member("INK_FINE",j.boolean(true))]);
    let key=b.sceneKey(scene,j.boolean(false),empty,empty);
    return key=="[1,[\"array\",[[\"object\",[[\"id\",[\"string\",\"t\"]]]],[\"boolean\",false],[\"object\",[]],[\"array\",[[\"undefined\"],[\"undefined\"],[\"undefined\"],[\"undefined\"],[\"undefined\"],[\"undefined\"],[\"undefined\"]]]]]]" &&
        key!=b.sceneKey(scene,j.boolean(false),empty,globals);
}
fn test_cache()->Bool {
    let start=b.create(Some(28f64));
    let first=b.write(start,"w",Some("a"),b.data(j.number("1")));
    let second=b.write(first,"w",Some("b"),b.data(j.number("2")));
    let hit=b.read(second,"w",Some("a"));
    let third=b.write(hit.cache,"w",Some("c"),b.data(j.number("3")));
    let miss=b.read(third,"w",Some("b"));
    let report=b.stats(miss.cache);
    let counts=d.get(d.get(report,"byKind"),"w");
    return hit.value==Some(b.data(j.number("1"))) && miss.value==None && d.get(report,"entries")==j.number("2") &&
        miss.cache.bytes==28f64 && d.get(counts,"hits")==j.number("1") && d.get(counts,"misses")==j.number("1") &&
        d.get(counts,"stored")==j.number("3") && b.clear(miss.cache)==start;
}
fn test_limit()->Bool {
    let json=j.object([d.member("ink",j.array([j.number("1"),j.text("🌲")]))]);
    let stored=b.write(b.create(Some(200f64)),"w",Some("🌲"),b.data(json));
    let world=b.baked(original());
    let saved=b.write(b.create(None),"scene",Some("t"),world);
    return stored.bytes==142f64 && b.write(stored,"w",Some("🌲"),world)==stored &&
        b.read(saved,"scene",Some("t")).value==Some(world) && b.create(Some(-1f64)).error=="Invalid bake cache byte limit";
}
// const storage={read:(kind,key)=>key==='ok'?7:9,write:()=>true};
// const remote=B.create({maxBytes:0,storage});
// remote.write('mesh','a',11);
// console.log(remote.read('mesh','ok',x=>x===7),remote.read('mesh','bad',x=>x===7),remote.read('mesh',undefined),remote.stats());
// const local=B.create({maxBytes:100,storage}); console.log(local.read('mesh','ok'),local.read('mesh','ok',()=>false),local.stats());
fn loadValue(req:b.Request)->Option<b.Value> {return Some(b.data(j.number(if req.input=="ok" {"7"} else {"9"})));}
fn validValue(v:b.Value)->Bool {return v.json==j.number("7");}
fn remote(cache:b.Cache,input:Option<String>)->b.Read {
    return b.readThrough(cache,"mesh",input,fn(req)=>loadValue(req),fn(v)=>validValue(v));
}
fn test_external()->Bool {
    let start=b.create(Some(0f64));
    let stored=b.writeThrough(start,"mesh",Some("a"),b.data(j.number("11")),fn(w)=>w.request.input=="a" && w.value.json==j.number("11"));
    let hit=remote(stored,Some("ok"));
    let invalid=remote(hit.cache,Some("bad"));
    let absent=remote(invalid.cache,None);
    let report=d.get(d.get(b.stats(absent.cache),"byKind"),"mesh");
    return hit.value==Some(b.data(j.number("7"))) && invalid.value==None && absent.value==None && length(absent.cache.entries)==0 &&
        report==j.object([d.member("hits",j.number("1")),d.member("misses",j.number("2")),d.member("stored",j.number("1"))]);
}
fn test_local()->Bool {
    let first=remote(b.create(Some(100f64)),Some("ok"));
    let second=b.readThrough(first.cache,"mesh",Some("ok"),fn(req)=>None,fn(v)=>false);
    let report=d.get(d.get(b.stats(second.cache),"byKind"),"mesh");
    return second.value==first.value && second.cache.bytes==22f64 && d.get(report,"hits")==j.number("2") && d.get(report,"stored")==j.number("0");
}
