module AuthorDataTextTest;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_mutations.ink" as edit;
import "../src/portauthor_data_text.ink" as data;
// Node on stdin from Studio
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const A=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),read('p00-procedural'),read('p23-authoring-document')].join('\n')+'\nreturn KIT.authoring')();
// const base=A.document().snapshot();
// console.log(JSON.stringify(base),A.data.validate(JSON.stringify(base)),A.data.documentView(JSON.stringify(base)));
// for(const args of [[{a:1},[false,2]],[[1,{b:2}],[3,{c:4},5]],[{},'ab'],[{a:1},null],[1,{a:2}],[1,false],[[1,2],{0:3,3:5}],[null,{}]])try { console.log(args,JSON.stringify(A.data.merge(...args))) }catch(e){console.log(e.message)}
fn base()->String {return "{\"format\":\"ink-studio/authoring\",\"version\":1,\"id\":\"world\",\"seed\":1,\"nextId\":1,\"entities\":{},\"styles\":{},\"environment\":{}}";}
fn test_import()->Bool {
    let editor=d.empty(3);
    let checked=data.validateText(base());
    return checked==Ok(editor.current) && data.documentView(base()).snapshot==editor.current && data.serialize(editor)==Ok(base()) &&
        data.validateText("{\"format\":\"ink-studio/authoring\",\"version\":2}")==Err("Unsupported authoring document version: 2");
}
fn test_roundtrip()->Bool {
    let opened=data.open(base(),3);
    let room=d.create(opened,"room",[d.member("id",j.text("hall"))]);
    let lamps=j.array([j.boolean(false),j.null(),j.number("-0.25"),j.text("pine 🌲\n\"")]);
    let painted=edit.setEnvironment(room,j.object([d.member("lamps",lamps)]));
    let text=data.serialize(painted).fold(fn(v)=>v,fn(err)=>"");
    let again=data.open(text,3);
    return painted.error=="" && again.error=="" && again.current==painted.current &&
        d.undo(painted).current==room.current && d.get(d.get(again.current,"environment"),"lamps")==lamps;
}
fn test_reject()->Bool {
    let malformed=["[1,]","{\"x\":01}","{1:true}","{}{}","{\"x\":-3.}","[", "null false"];
    return length(malformed.filter(fn(v)=>data.parse(v).fold(fn(raw)=>true,fn(e)=>false)))==0 &&
        data.documentView("{\"nested\":[{\"constructor\":0}]}").error=="$.nested[0]: unsafe key constructor" &&
        data.parse("{\"a\":0,\"\\u0061\":1}")==Ok(j.object([d.member("a",j.number("1"))]));
}
fn test_merge_inputs()->Bool {
    let prior=j.array([j.number("1"),j.object([d.member("b",j.number("2"))])]);
    let patch=j.array([j.number("3"),j.object([d.member("c",j.number("4"))]),j.number("5")]);
    let merged=data.parse("[3,{\"b\":2,\"c\":4},5]");
    let base=j.object([d.member("a",j.number("1"))]);
    return edit.merge(prior,patch)==merged && edit.merge(base,j.array([j.boolean(false),j.number("2")]))==data.parse("{\"0\":false,\"1\":2,\"a\":1}") &&
        edit.merge(j.object([]),j.text("ab"))==data.parse("{\"0\":\"a\",\"1\":\"b\"}") &&
        edit.merge(base,j.null())==Err("Cannot convert undefined or null to object");
}
