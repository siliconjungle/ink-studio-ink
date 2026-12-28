module Studio.AuthorMutations;
import "../src/portauthor_json.ink" as safe;
import "../src/portauthor_generation.ink" as g;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/portauthor_mutations.ink" as m;

// Reproduce with Node in Studio using the pinned authoring sources.
// const read=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/kit/'+n+'.js'],{encoding:'utf8'});
// const m=read('k0-math');
// const src=n=>require('child_process').execFileSync('git',['-C','../../ink-studio','show','ee23e527e767bd90a47edc8a817c6774dbfd7a83:src/'+n+'.js'],{encoding:'utf8'});
// const A=Function('const KIT={};\n'+[m.slice(m.indexOf('(function (K)')),src('story-document'),src('story-inventory'),...['p00-procedural','p23-authoring-document','p23z-asset-references','p23zz-story-exchange','p24-project-bundles'].map(read)].join('\n')+'\nreturn KIT.authoring')();
// const doc=A.document(null,{historyLimit:6});
// doc.create('room',{id:'hall'});
// const specs=[{key:'west',type:'door',parameters:{paint:{tone:'blue',rough:1},tags:['a','b']}},{key:'east',type:'door'}];
// const job={owner:'hall',rule:'gates',specs};
// const before=doc.snapshot(),project=A.projectDerived(before,[job]);
// const ids=doc.derive('hall','gates',specs);
// console.log(ids,JSON.stringify(project)===JSON.stringify(doc.snapshot()),JSON.stringify(project.entities[ids[0]]));
// doc.update(ids[0],{parameters:{paint:{tone:'red'},tags:['c']},overrides:{locked:true}});
// doc.derive('hall','gates',[{...specs[0],parameters:{paint:{rough:2,shine:true},tags:['d']}}]);
// console.log(JSON.stringify(doc.get(ids[0])),doc.get(ids[1]));
// doc.promote(ids[0],{parent:null,parameters:{label:'entry'}});
// console.log(JSON.stringify(doc.get(ids[0])),doc.get('hall').overrides,doc.derive('hall','gates',specs));
// for (const f of [()=>doc.allow('hall','gates','west'),()=>doc.update('hall',{seed:99}),()=>A.projectDerived(before,[{...job,specs:[specs[0],specs[0]]}]),()=>A.projectDerived(before,[{...job,owner:'lost'}])])try{f()}catch(e){console.log(e.message)}
// console.log(A.data.merge({a:{b:2,c:3},list:[1,2]}, {a:{b:null},list:[3]}));
fn field(key:String,value:j.Json)->j.Json {return j.object([d.member(key,value)]);}
fn str(key:String,value:String)->j.Member {return d.member(key,j.text(value));}
fn num(key:String,n:String)->j.Member {return d.member(key,j.number(n));}
fn test_merge()->Bool {
    let base=j.object([d.member("a",j.object([num("b","2"),num("c","3")])),d.member("list",j.array([j.number("1"),j.number("2")]))]);
    let patch=j.object([d.member("a",field("b",j.null())),d.member("list",j.array([j.number("3")]))]);
    let expected=j.object([d.member("a",j.object([d.member("b",j.null()),num("c","3")])),d.member("list",j.array([j.number("3")]))]);
    return m.merge(base,patch)==Ok(expected) && m.merge(base,j.object([]))==Ok(base);
}
fn hall()->d.Editor {return d.create(d.empty(6),"room",[str("id","hall")]);}
fn test_style_transaction()->Bool {
    let before=hall();
    let draft=m.update(d.begin(before,"Style room"),"hall",field("styleRef",j.text("rain")));
    let painted=m.setStyle(draft,"rain",field("shade",j.text("grey")));
    let result=d.commit(m.setEnvironment(painted,field("light",field("sky",j.number("2")))));
    let blocked=m.removeStyle(result,"rain");
    return result.error=="" && result.revision==2f64 && d.undo(result).current==before.current &&
        blocked.error=="Missing style rain on hall" && blocked.current==result.current &&
        m.update(result,"hall",field("seed",j.number("99"))).error=="Cannot update identity field: seed";
}
// const d=A.document(null,{historyLimit:6});d.create("room",{id:"hall"});
// d.begin("Style room");d.update("hall",{styleRef:"rain"});d.setStyle("rain",{shade:"grey"});d.setEnvironment({light:{sky:2}});d.commit();
// try{d.removeStyle("rain")}catch(e){console.log(e.message)}
// console.log(d.snapshot().styles,d.snapshot().environment);
// const gate={owner:"hall",rule:"gates",specs:[{key:"west",type:"door"}]};
// const lamp={owner:"@/hall/gates/west",rule:"fixtures",specs:[{key:"lamp",type:"light"}]};
// const state=A.projectDerived(d.snapshot(),[gate,lamp]);console.log(Object.keys(state.entities),state.entities['@/hall/gates/west'].styleRef);
// const clear=A.projectDerived(state,[{...gate,specs:[]}]);console.log(Object.keys(clear.entities));
// for(const jobs of [[{}],[{owner:'hall'}],[{...gate,specs:[{type:'door'}]}],[{...gate,specs:[{type:'door',key:'x',parent:'unknown'}]}]])try{A.projectDerived(d.snapshot(),jobs)}catch(e){console.log(e.message)}
fn west()->String {return "@/hall/gates/west";}
fn east()->String {return "@/hall/gates/east";}
fn door(name:String)->j.Json {return j.object([str("key",name),str("type","door")]);}
fn spec(paint:j.Json,tags:List<j.Json>)->j.Json {
    let params=j.object([d.member("paint",paint),d.member("tags",j.array(tags))]);
    return d.overlay(door("west"),[d.member("parameters",params)]);
}
fn gates()->j.Json {
    let westDoor=spec(j.object([str("tone","blue"),num("rough","1")]),[j.text("a"),j.text("b")]);
    return j.array([westDoor,door("east")]);
}
fn job(owner:String,rule:String,specs:j.Json)->j.Json {
    return j.object([str("owner",owner),str("rule",rule),d.member("specs",specs)]);
}
fn get(spec:j.Json,id:String)->j.Json {return d.get(d.get(spec,"entities"),id);}
fn test_projection()->Bool {
    let before=hall();
    let view=g.projectDerived(before.current,j.array([job("hall","gates",gates())]));
    let result=g.derive(before,"hall","gates",gates());
    let row=get(view.snapshot,west());
    return view.error=="" && result.editor.current==view.snapshot && result.ids==[west(),east()] &&
        d.get(row,"seed")==j.number("548441114") && d.text(row,"parent")=="hall" &&
        d.text(d.get(row,"derived"),"key")=="west" && d.undo(result.editor).current==before.current;
}
fn regenerate()->d.Editor {
    let first=g.derive(hall(),"hall","gates",gates());
    let values=j.object([d.member("paint",field("tone",j.text("red"))),d.member("tags",j.array([j.text("c")]))]);
    let patch=j.object([d.member("parameters",values),d.member("overrides",field("locked",j.boolean(true)))]);
    let painted=m.update(first.editor,west(),patch);
    let door2=spec(j.object([num("rough","2"),d.member("shine",j.boolean(true))]),[j.text("d")]);
    return g.derive(painted,"hall","gates",j.array([door2])).editor;
}
fn test_regenerate()->Bool {
    let next=regenerate();
    let row=get(next.current,west());
    let paint=j.object([num("rough","2"),d.member("shine",j.boolean(true)),str("tone","red")]);
    return next.error=="" && get(next.current,east())==j.null() && d.get(row,"seed")==j.number("548441114") &&
        d.get(d.get(row,"parameters"),"paint")==paint && d.get(row,"locked")==j.boolean(true) &&
        d.get(d.get(row,"parameters"),"tags")==j.array([j.text("c")]);
}
fn test_promote()->Bool {
    let patch=j.object([d.member("parent",j.null()),d.member("parameters",field("label",j.text("entry")))]);
    let promoted=m.promote(regenerate(),west(),patch);
    let next=g.derive(promoted,"hall","gates",gates());
    let row=get(next.editor.current,west());
    return promoted.error=="" && next.ids==[east()] && !d.has(row,"derived") && d.get(row,"overrides")==j.object([]) &&
        d.get(row,"parent")==j.null() && d.text(d.get(row,"parameters"),"label")=="entry" &&
        d.allow(promoted,"hall","gates","west").error=="The slot is occupied by promoted detail";
}
fn test_cascade()->Bool {
    let base=m.setStyle(hall(),"rain",field("shade",j.text("grey")));
    let styled=m.update(base,"hall",field("styleRef",j.text("rain")));
    let gate=job("hall","gates",j.array([door("west")]));
    let lamp=job(west(),"fixtures",j.array([j.object([str("key","lamp"),str("type","light")])]));
    let generated=g.projectDerived(styled.current,j.array([gate,lamp]));
    let cleared=g.projectDerived(generated.snapshot,j.array([job("hall","gates",j.array([]))]));
    return d.text(get(generated.snapshot,west()),"styleRef")=="rain" &&
        d.text(get(generated.snapshot,"@/%40%2Fhall%2Fgates%2Fwest/fixtures/lamp"),"parent")==west() && cleared.snapshot==styled.current;
}
fn test_invalid_jobs()->Bool {
    let s=hall();
    let both=j.array([door("west"),door("west")]);
    let invalid=g.derive(s,"hall","gates",both);
    let lost=d.overlay(door("x"),[str("parent","unknown")]);
    return invalid.editor.error=="Missing or duplicate generated key: west" && invalid.editor.current==s.current && invalid.ids==[] &&
        g.projectDerived(s.current,j.array([job("lost","gates",gates())])).error=="Unknown entity: lost" &&
        g.projectDerived(s.current,j.array([job("hall","gates",j.array([lost]))])).error=="Missing or self parent: @/hall/gates/x" &&
        g.projectDerived(s.current,j.array([j.object([])])).error=="Derived projections need valid owners" &&
        g.projectDerived(s.current,j.array([field("owner",j.text("hall"))])).error=="A generation rule needs a name and child specifications";
}
// const data=A.data,v=A.document().snapshot();
// for(const test of [()=>data.clone({nested:[{constructor:true}]}),()=>data.clone({bad:[Infinity]}),()=>data.documentView({...v,version:2}),()=>data.patchDocumentView(v,{metadata:{environment:{prototype:0}}}),()=>data.merge({x:1},{settings:{constructor:3}}),()=>data.validate({...v,styleRef:'nope',entities:{x:{id:'x',type:'p',seed:1,parent:null,anchor:null,overrides:{},parameters:{}}}})])try{test()}catch(e){console.log(e.message)}
fn test_clone()->Bool {
    let nested=field("nested",j.array([field("constructor",j.boolean(true))]));
    let overflow=field("bad",j.array([j.number("1e400")]));
    let patch=field("settings",field("constructor",j.number("3")));
    return safe.clone(gates())==Ok(gates()) && safe.clone(nested)==Err("$.nested[0]: unsafe key constructor") &&
        safe.clone(overflow)==Err("$.bad[0]: expected finite JSON data") &&
        m.merge(field("x",j.number("1")),patch)==Err("$.settings: unsafe key constructor");
}
fn test_import_validation()->Bool {
    let v=d.empty(2).current;
    let invalid=d.overlay(v,[num("version","2")]);
    let patch=d.Patch{metadata:[d.member("environment",field("prototype",j.number("0")))],upserts:[],removed:[]};
    let bad=d.patchDocumentView(d.documentView(v),patch);
    let entity=j.object([str("id","x"),str("type","p"),num("seed","1"),d.member("parent",j.null()),d.member("anchor",j.null()),
        d.member("overrides",j.object([])),d.member("parameters",j.object([]))]);
    let broken=d.overlay(v,[d.member("entities",field("x",entity))]);
    return bad.error=="$.environment: unsafe key prototype" && d.documentView(invalid).error=="Unsupported authoring document version: 2" &&
        d.validate(broken)=="Missing style undefined on x";
}
// const base=A.document().snapshot();
// for(const f of [()=>data.clone({child:{prototype:3}},'room'),()=>data.patchDocumentView(base,{removed:['constructor']}),()=>data.patchDocumentView(base,{metadata:{entities:{}}}),()=>data.patchDocumentView(base,{upserts:[]}),()=>data.patchDocumentView(base,{metadata:{seed:7}}),()=>data.validate(base)])try{console.log(f().seed)}catch(e){console.log(e.message)}
fn test_patch_envelope()->Bool {
    let base=d.empty(3).current;
    let issue="Invalid document view patch";
    let next=d.patchView(base,field("metadata",field("seed",j.number("7"))));
    return d.validateData(base)==Ok(base) && d.get(next.snapshot,"seed")==j.number("7") && d.get(base,"seed")==j.number("1") &&
        d.patchView(base,field("removed",j.array([j.text("constructor")]))).error==issue &&
        d.patchView(base,field("metadata",field("entities",j.object([])))).error==issue &&
        d.patchView(base,field("upserts",j.array([]))).error==issue &&
        safe.cloneAt(field("child",field("prototype",j.number("3"))),"room")==Err("room.child: unsafe key prototype");
}
