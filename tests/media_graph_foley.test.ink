module Studio.MediaGraphFoleyTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_foley.ink" as foley;
import "../src/media_graph_revise.ink" as edit;
import "../src/media_graph_mix.ink" as mix;
import "media_graph_foley_fixture.ink" as fx;
import "media_graph_editorial_fixture.ink" as picture;

fn result(r:Result<foley.Output,String>)->j.Json {return r.fold(fn(o)=>o.report,fn(e)=>j.text(e));}
fn contacts(r:Result<foley.Output,String>)->List<j.Json> {return v.rows(result(r),"contacts");}
fn test_seeded_pairs_keep_clip_ids_and_aliases_across_reversed_ledger()->Bool {
    let a=foley.plan(fx.example(false),fx.assets());
    let b=foley.plan(fx.example(true),fx.assets());
    let close=contacts(a);
    let distant=contacts(b);
    let skipped=d.get(result(a),"skipped");
    let ids=close.map(fn(x)=>d.text(x,"clip"));
    return skipped==j.object([v.whole("outside-picture",1)]) && close.map(fn(x)=>d.text(x,"event"))==["heel","60.0"] &&
        close.map(fn(x)=>v.index(d.get(x,"spot"),"sample"))==[2066,4000] && close.map(fn(x)=>d.text(x,"performance"))==["heel","heel"] &&
        close.map(fn(x)=>d.text(x,"performance"))==distant.map(fn(x)=>d.text(x,"performance")) &&
        ids==["foley-284e4773-6822de38","foley-239ff351-1a2aa942"] && ids==distant.map(fn(x)=>d.text(x,"clip")) &&
        d.text(close.at_or(0,j.null()),"take")=="close-heel" && d.text(distant.at_or(0,j.null()),"take")=="distant-heel" &&
        v.rows(close.at_or(0,j.null()),"alternates")==[j.text("distant-heel"),j.text("close-toe"),j.text("distant-toe")];
}
fn tap(project:j.Json)->f64 {
    let result=mix.render(project,fx.assets(),j.object([]));
    return result.fold(fn(x)=>x.value.samples.at_or(4132,0f64),fn(e)=>-1f64);
}
fn test_spot_graph_produces_editable_takes_with_independent_sync_markers()->Bool {
    let result=foley.spotFoley(fx.example(false),fx.assets());
    let project=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let contact=contacts(result).at_or(0,j.null());
    let id=d.text(contact,"clip");
    let take=j.object([v.str("op","take"),v.str("clip",id),v.str("take","distant-heel")]);
    let distant=edit.revise(project,fx.assets(),j.array([take])).fold(fn(x)=>x.value,fn(e)=>j.null());
    let spot=j.object([v.str("op","spot"),v.str("clip",id),d.member("spot",picture.frame(9))]);
    let edited=edit.revise(distant,fx.assets(),j.array([spot]));
    let first=edited.fold(fn(x)=>v.rows(x.report,"clips").at_or(0,j.null()),fn(e)=>j.null());
    return tap(project)==0.3f64 && tap(distant)==0.16f64 && d.get(v.rows(distant,"clips").at_or(0,j.null()),"spot")==picture.event("heel") &&
        v.value(d.get(first,"spot"),"sample")==2400f64 && v.value(d.get(first,"source"),"sourceSync")==4f64;
}
fn test_graph_filters_nested_fields_then_orders_ties_by_event_and_binding()->Bool {
    let details=j.object([v.entries("a/b",[j.object([v.flag("ok",true),v.num("value",0.75f64)])])]);
    let b=fx.event(5,"5.1",[d.member("context",details)]);
    let a=fx.event(5,"5.0",[d.member("context",details)]);
    let source=fx.envelope([b,a]);
    let aliases=j.object([v.str("z","5.0"),v.str("a","5.0")]);
    let world=d.overlay(d.get(source,"world"),[d.member("aliases",aliases)]);
    let grade=j.object([v.entries("path",[j.text("context"),j.text("a/b"),j.number("0"),j.text("value")]),v.str("op","gte"),v.num("value",0.75f64)]);
    let where=j.object([v.entries("all",[j.object([v.str("path","/context/a~1b/0/ok"),v.flag("value",true)]),grade])]);
    let first=d.overlay(fx.rule(where),[v.num("gain",0.5f64)]);
    let other=d.overlay(first,[v.str("id","another"),v.str("perspective","distant")]);
    let input=d.overlay(source,[d.member("world",world),v.entries("bindings",[first,other])]);
    let output=foley.spotFoley(input,fx.assets());
    let rows=contacts(output);
    let clips=output.fold(fn(x)=>v.rows(x.value,"clips"),fn(e)=>[]);
    return rows.map(fn(x)=>d.text(x,"event"))==["a","a","5.1","5.1"] &&
        rows.map(fn(x)=>d.text(x,"binding"))==["contact","another","contact","another"] &&
        rows.map(fn(x)=>d.text(x,"perspective"))==["close","distant","close","distant"] &&
        clips.map(fn(x)=>v.value(x,"gain"))==[0.25f64,0.25f64,0.25f64,0.25f64] && v.distinct(clips.map(fn(x)=>v.key(x)));
}
fn test_invalid_binding_material_strength_and_missing_microphone()->Bool {
    let missing=fx.envelope([fx.event(31,"31.0",[v.str("material","stone")])]);
    let loud=fx.envelope([fx.event(31,"31.0",[v.num("strength",1.01f64)])]);
    let base=fx.envelope([]);
    let one=fx.kit([d.member("heel",v.omit(fx.pair("heel","room"),["distant"]))]);
    let binding=v.rows(base,"bindings").at_or(0,j.null());
    let duplicate=d.overlay(base,[v.entries("bindings",[binding,binding])]);
    return foley.plan(missing,fx.assets())==Err("Foley binding contact needs a kit action") &&
        foley.plan(loud,fx.assets())==Err("Foley strength must be in [0,1]") &&
        foley.plan(d.overlay(base,[d.member("kit",one)]),[])==Err("Each Foley performance needs a named close and distant take") &&
        foley.plan(duplicate,[])==Err("Invalid Foley event binding") &&
        foley.plan(d.overlay(base,[v.num("seed",4294967296f64)]),[])==Err("Expected a Foley kit, picture, committed world ledger, and bindings");
}
fn test_graph_skips_invalid_contact_outside_picture_but_validates_selected_alternates()->Bool {
    let outside=fx.envelope([fx.event(120,"120.0",[v.str("material","stone"),v.whole("strength",9)])]);
    let plan=foley.spotFoley(outside,[]);
    let source=fx.envelope([fx.event(2,"2.0",[])]);
    let bad=fx.rule(j.object([v.entries("any",[j.object([v.str("path","/action"),v.str("value","step")]),j.object([v.str("op","bad")])])]));
    let where=d.overlay(source,[v.entries("bindings",[bad])]);
    let partial=fx.assets().take(3);
    return length(contacts(plan))==0 && d.get(result(plan),"skipped")==j.object([v.whole("outside-picture",1)]) &&
        foley.spotFoley(where,[])==Err("Unknown condition operator bad") &&
        foley.spotFoley(source,partial)==Err("Missing audio source room-toe");
}
