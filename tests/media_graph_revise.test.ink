module Studio.MediaGraphReviseTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_revise.ink" as edit;
import "../src/media_graph_mix.ink" as mix;
import "../src/media_graph_assets.ink" as bank;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;

fn change(op:String,fields:List<j.Member>)->j.Json {return j.object([v.str("op",op),v.str("clip","contact")].concat(fields));}
fn doc(n:u32)->j.Json {return fx.session([pcm.clip("contact",fx.frame(n))]);}
fn first(value:j.Json)->j.Json {return v.rows(value,"clips").at_or(0,j.null());}
fn main()->List<bank.Asset> {
    let s=pcm.at(pcm.at(pcm.at(pcm.tone(8000,0f64),100,0.2f64),200,0.6f64),225,0.4f64);
    return [pcm.asset("main",s)];
}
fn slip(delta:f64)->j.Json {return change("slip-head",[d.member("slip",pcm.slip(delta,10))]);}
fn value(result:Result<edit.Output,String>)->j.Json {return result.fold(fn(o)=>o.value,fn(e)=>j.text(e));}
fn at(data:List<f64>,index:u32)->f64 {return data.at_or(2*index,-8f64);}
fn samples(result:Result<mix.Output,String>)->List<f64> {return result.fold(fn(o)=>o.value.samples,fn(e)=>[]);}
fn test_trim_protected_slip_preserves_pinned_transient_and_tail()->Bool {
    let project=doc(12);
    let assets=main();
    let trim=change("trim",[v.whole("fromSample",60),v.whole("toSample",320)]);
    let fades=j.object([v.whole("inSamples",8),v.whole("outSamples",12),v.str("curve","equal-power")]);
    let changes=j.array([trim,slip(-20f64),change("fades",[d.member("fades",fades)])]);
    let before=samples(mix.render(project,assets,j.object([])));
    let revised=edit.revise(project,assets,changes);
    let after=mix.render(value(revised),assets,j.object([v.flag("stems",true)]));
    let rendered=samples(after);
    let span=after.fold(fn(x)=>d.get(first(x.report),"range"),fn(e)=>j.null());
    let stem=after.fold(fn(x)=>bank.find(x.stems,"foley").fold(fn(s)=>at(s.samples,3840),fn(u)=>-1f64),fn(e)=>-1f64);
    let original=d.get(d.get(first(project),"takes"),"original");
    return span==pcm.range(3700,3960) && at(before,3740)==0.2f64 && at(rendered,3740)==0f64 && at(rendered,3760)==0.2f64 &&
        before.drop(7680).take(200)==rendered.drop(7680).take(200) && stem==0.6f64 && v.value(original,"fromSample")==80f64;
}
fn test_forward_slip_joins_early_and_invalid_trims_do_not_commit()->Bool {
    let project=doc(12);
    let assets=main();
    let revised=edit.reviseEditorial(project,assets,j.array([slip(40f64)]));
    let rendered=samples(mix.render(value(revised),assets,j.object([])));
    let cut=change("trim",[v.whole("fromSample",201)]);
    return at(rendered,3800)==0f64 && at(rendered,3700)==0f64 && at(rendered,3840)==0.6f64 &&
        edit.reviseEditorial(project,assets,j.array([slip(-61f64)]))==Err("Head slip exceeds handles or leaves no join before the sync") &&
        edit.revise(project,assets,j.array([slip(20f64),cut]))==Err("Take trim would remove its sync sample") && project==doc(12);
}
fn assets()->List<bank.Asset> {
    return [pcm.asset("main",pcm.tone(8000,0.1f64)),pcm.asset("alternate",pcm.at(pcm.tone(8000,0.5f64),220,0.8f64))];
}
fn comp(from:f64,to:f64,fade:u32)->j.Json {
    return j.object([v.str("take","bright"),v.num("fromOffset",from),v.num("toOffset",to),v.whole("fadeSamples",fade)]);
}
fn put(source:j.Json)->j.Json {return change("put-take",[v.str("take","bright"),d.member("source",source)]);}
fn selection(source:j.Json)->j.Json {
    let trimmed=change("trim",[v.str("take","bright"),v.whole("fromSample",50)]);
    let range=change("comp",[v.entries("ranges",[comp(-3f64,9f64,2)])]);
    return j.array([put(source),trimmed,range]);
}
fn test_alternate_comp_uses_its_own_sync_and_fade_endpoints()->Bool {
    let source=pcm.take("alternate",220);
    let result=edit.revise(doc(4),assets(),selection(source));
    let rendered=samples(mix.render(value(result),assets(),j.object([])));
    let from=v.value(source,"fromSample");
    let copied=d.get(d.get(first(value(result)),"takes"),"bright");
    return from==80f64 && v.value(copied,"fromSample")==50f64 && at(rendered,1277)==0.1f64 &&
        m.abs(at(rendered,1278)-0.3f64)<1e-9f64 && at(rendered,1280)==0.8f64 &&
        m.abs(at(rendered,1287)-0.3f64)<1e-9f64 && at(rendered,1288)==0.1f64 && at(rendered,1289)==0.1f64;
}
fn test_graph_rejects_overlap_and_switches_to_the_cleared_alternate()->Bool {
    let base=value(edit.reviseEditorial(doc(4),assets(),selection(pcm.take("alternate",220))));
    let overlap=change("comp",[v.entries("ranges",[comp(0f64,5f64,0),comp(3f64,7f64,0)])]);
    let changes=j.array([change("comp",[v.entries("ranges",[])]),change("take",[v.str("take","bright")])]);
    let result=edit.reviseEditorial(base,assets(),changes);
    return edit.reviseEditorial(base,assets(),j.array([overlap]))==Err("Comp ranges may not overlap") &&
        at(samples(mix.render(value(result),assets(),j.object([]))),1280)==0.8f64;
}
fn test_ordered_graph_batch_can_select_then_insert_and_drop_then_readd()->Bool {
    let original=pcm.clip("contact",fx.frame(0));
    let project=fx.session([original,pcm.clip("second",fx.frame(1))]);
    let changes=j.array([change("remove-clip",[]),j.object([v.str("op","add-clip"),d.member("clip",original)]),
        change("take",[v.str("take","bright")]),put(pcm.take("alternate",220)),
        change("spot",[d.member("spot",fx.frame(2))]),change("nudge",[v.whole("offsetSamples",4)]),
        change("handles",[d.member("handles",pcm.range(40,320))]),change("trim",[v.whole("fromSample",40),v.whole("toSample",320)]),
        change("fades",[]),change("fades",[d.member("fades",j.null())])]);
    let result=edit.reviseEditorial(project,assets(),changes);
    let rows=result.fold(fn(x)=>v.rows(x.report,"clips"),fn(e)=>[]);
    let last=rows.at_or(1,j.null());
    let source=d.get(last,"source");
    return rows.map(fn(x)=>v.key(x))==["second","contact"] && d.text(last,"take")=="bright" &&
        v.value(d.get(last,"spot"),"sample")==644f64 && d.get(source,"handles")==pcm.range(40,320) &&
        d.get(source,"range")==pcm.range(40,320) && first(project)==original;
}
fn test_clear_tail_pitch_slip_and_offset_in_one_transaction()->Bool {
    let project=doc(2);
    let tail=j.object([v.whole("fromSample",220),v.num("factor",1.5f64)]);
    let edits=j.array([change("nudge",[v.whole("offsetSamples",10)]),change("nudge",[v.whole("offsetSamples",0)]),
        slip(-61f64),change("slip-head",[d.member("slip",j.null())]),change("transpose",[v.whole("semitones",5)]),
        change("transpose",[v.whole("semitones",0)]),change("stretch-tail",[d.member("tail",tail)]),
        change("stretch-tail",[d.member("tail",j.null())])]);
    let result=edit.revise(project,main(),edits);
    return value(result)==project && edit.revise(project,main(),j.array([change("transpose",[v.whole("semitones",25)])]))==Err("Invalid take transposition") &&
        edit.revise(project,main(),j.array([change("stretch-tail",[])]))==Err("Invalid tail stretch edit") &&
        edit.revise(project,main(),j.array([change("slip-head",[])]))==Err("Invalid head slip edit");
}
fn test_unknown_ids_malformed_edits_and_edit_count_limit()->Bool {
    let project=doc(2);
    let again=j.object([v.str("op","add-clip"),d.member("clip",first(project))]);
    let unsafe=put(d.overlay(pcm.take("main",200),[v.whole("constructor",1)]));
    return edit.revise(project,main(),j.array([again]))==Err("New editorial clip needs a unique ID") &&
        edit.revise(project,main(),j.array([change("remove-clip",[]),change("remove-clip",[])]))==Err("Unknown editorial clip") &&
        edit.revise(project,main(),j.array([change("trim",[v.str("take","bad"),v.whole("toSample",200)])]))==Err("Unknown editorial take") &&
        edit.revise(project,main(),j.array([change("fades",[])]))==Err("Missing editorial fade data") &&
        edit.revise(project,main(),j.array([unsafe]))==Err("$: unsafe key constructor") &&
        edit.revise(project,main(),j.array(buffer_fill(513,j.null()).freeze()))==Err("Expected a bounded editorial edit list") &&
        edit.revise(project,main(),j.null())==Err("Expected a bounded editorial edit list");
}
