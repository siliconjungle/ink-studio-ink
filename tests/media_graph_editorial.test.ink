module Studio.MediaGraphEditorialTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_editorial.ink" as edit;
import "../src/media_graph_assets.ink" as bank;
import "../src/portauthor_document.ink" as d;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;

fn assets(rate:u32)->List<bank.Asset> {return [pcm.asset("main",pcm.tone(rate,0f64))];}
fn canonical()->j.Json {
    let source=d.overlay(pcm.take("main",200),d.fields(pcm.marked("main","impact")));
    let rows=[pcm.withTake("shot",fx.sourceFrame("door",19),source),pcm.clip("picture",fx.frame(2)),pcm.clip("world",fx.event("lock")),
        pcm.clip("beat",j.object([v.whole("beat",3)])),pcm.clip("sample",j.object([v.whole("samples",16)]))];
    return d.overlay(fx.canonical(rows),[d.member("sourceEdits",j.object([d.member("main",pcm.marker("impact",201,16000,400))]))]);
}
fn placed(rows:List<j.Json>,i:u32)->j.Json {return d.get(rows.at_or(i,j.null()),"spot");}
fn test_exact_marker_picture_world_beat_and_sample_positions()->Bool {
    let session=canonical();
    let result=edit.inspect(session,assets(16000));
    let report=result.fold(fn(x)=>x,fn(e)=>j.text(e));
    let clips=v.rows(report,"clips");
    let shot=clips.at_or(0,j.null());
    let source=d.get(shot,"source");
    let spot=placed(clips,0);
    let sample=v.value(spot,"sample");
    let world=j.object([v.str("kind","event"),v.str("event","lock"),v.str("eventId","33.0"),v.whole("tick",33),
        v.whole("sample",2640),v.whole("frame",7),d.member("timecode",fx.ratio(33,100)),v.num("beat",0.66f64)]);
    return v.value(report,"frames")==20020f64 && v.value(report,"pictureFrames")==60f64 && length(clips)==5 &&
        v.value(source,"sourceSync")==201f64 && v.value(source,"sourceRate")==16000f64 && d.text(source,"marker")=="impact" &&
        d.get(spot,"timecode")==fx.ratio(17017,24000) && v.value(spot,"frame")==17f64 && sample==5672f64 &&
        d.get(shot,"range")==pcm.range(5612,5722) && v.value(placed(clips,1),"sample")==667f64 && placed(clips,2)==world &&
        v.value(placed(clips,3),"sample")==16000f64 && v.value(placed(clips,4),"sample")==16f64 &&
        edit.inspect(session,assets(8000))==Err("Source edit does not match the editorial PCM");
}
fn test_graph_reports_clipped_edges_and_unresolved_alternates()->Bool {
    let first=d.overlay(pcm.clip("first",fx.frame(0)),[d.member("track",j.null())]);
    let last=pcm.clip("last",j.object([v.whole("samples",15999)]));
    let missing=pcm.clip("lost",fx.event("removed"));
    let result=edit.inspectEditorial(fx.session([first,last,missing]),assets(8000));
    let rows=result.fold(fn(o)=>v.rows(o.value,"clips"),fn(e)=>[]);
    let a=rows.at_or(0,j.null());
    let b=rows.at_or(1,j.null());
    let c=rows.at_or(2,j.null());
    let empty=edit.inspectEditorial(fx.session([]),[]);
    return length(rows)==3 && d.text(a,"track")=="main" && d.get(a,"range")==pcm.range(0,100) &&
        v.value(d.get(a,"clipped"),"head")==120f64 && d.get(b,"range")==pcm.range(15879,16000) &&
        v.value(d.get(b,"clipped"),"tail")==99f64 && !d.has(c,"range") && !d.has(c,"clipped") &&
        d.text(placed(rows,2),"issue")=="missing-world-event" && empty.fold(fn(o)=>v.value(o.value,"frames")==16000f64,fn(e)=>false);
}
fn section(name:String,from:f64,to:f64,fade:u32)->j.Json {
    return j.object([v.str("take",name),v.num("fromOffset",from),v.num("toOffset",to),v.whole("fadeSamples",fade)]);
}
fn alternate(ranges:List<j.Json>)->j.Json {
    let options=j.object([d.member("original",pcm.take("main",200)),d.member("bright",pcm.take("main",220))]);
    return d.overlay(pcm.clip("contact",fx.frame(4)),[d.member("takes",options),v.entries("comp",ranges)]);
}
fn test_comp_ranges_sort_and_validate_both_source_extents()->Bool {
    let a=section("bright",-3f64,9f64,2);
    let b=section("bright",9f64,80f64,35);
    let result=edit.inspect(fx.session([alternate([b,a])]),assets(8000));
    let row=result.fold(fn(x)=>v.rows(x,"clips").at_or(0,j.null()),fn(e)=>j.text(e));
    let comp=v.rows(row,"comp");
    let first=comp.at_or(0,j.null());
    let last=comp.at_or(1,j.null());
    let overlap=section("bright",0f64,20f64,2);
    return length(comp)==2 && v.value(first,"fromOffset")== -3f64 && v.value(first,"sourceSync")==220f64 &&
        d.text(first,"asset")=="main" && d.text(first,"curve")=="linear" && v.value(last,"toOffset")==80f64 &&
        v.items(d.get(row,"alternates"))==[j.text("bright")] &&
        edit.inspect(fx.session([alternate([overlap,a])]),assets(8000))==Err("Comp ranges may not overlap") &&
        edit.inspect(fx.session([alternate([d.overlay(b,[v.whole("toOffset",81)])])]),assets(8000))==Err("Comp range and fades must fit both takes");
}
fn bad(row:j.Json)->Bool {return edit.inspectEditorial(fx.session([row]),assets(8000)).fold(fn(o)=>false,fn(e)=>true);}
fn test_graph_rejects_unknown_alternate_even_when_unselected_and_invalid_fades()->Bool {
    let row=alternate([]);
    let options=d.overlay(d.get(row,"takes"),[d.member("unused",pcm.take("absent",200))]);
    let fades=j.object([v.whole("inSamples",100),v.whole("outSamples",120),v.str("curve","equal-power")]);
    let tooWide=d.overlay(fades,[v.whole("outSamples",121)]);
    let comp=section("bright",0f64,3f64,2);
    return edit.inspectEditorial(fx.session([row]),[])==Err("Missing audio source main") &&
        bad(d.overlay(row,[d.member("takes",options)])) && bad(d.overlay(row,[v.str("take","unknown")])) &&
        !bad(d.overlay(row,[d.member("fades",fades)])) && bad(d.overlay(row,[d.member("fades",tooWide)])) &&
        bad(d.overlay(row,[v.num("gain",4.01f64)])) && bad(d.overlay(row,[v.num("offsetSamples",0.5f64)])) &&
        bad(alternate([comp])) && bad(alternate([section("original",0f64,3f64,1)])) &&
        bad(alternate(buffer_fill(129,comp).freeze())) && bad(d.overlay(row,[v.whole("unknown",1)]));
}
fn test_session_names_counts_and_unloaded_assets()->Bool {
    let row=pcm.clip("a",fx.frame(0));
    let session=fx.session([row]);
    let x=assets(8000);
    let unused=pcm.asset("ignored",pcm.mono(8000,[2f64]));
    return edit.inspect(fx.session([row,row]),x)==Err("Invalid or duplicate editorial clip") &&
        edit.inspect(fx.session(buffer_fill(513,j.null()).freeze()),x)==Err("Expected a bounded audio editorial session") &&
        edit.inspect(d.overlay(session,[v.whole("sampleRate",7999)]),x)==Err("Expected a bounded audio editorial session") &&
        edit.inspect(session,x.concat(x))==Err("Expected distinct editorial asset names") &&
        edit.inspect(d.overlay(session,[d.member("sourceEdits",j.object([v.whole("bad.id",1)]))]),x)==Err("Invalid source edit table") &&
        edit.inspect(session,x.concat([unused])).fold(fn(o)=>length(v.rows(o,"clips"))==1,fn(e)=>false);
}

fn lane(i:u32)->j.Json {
    let id=string_concat("lane",d.token(f64_from_u32(i)));
    return d.overlay(pcm.withTake(id,fx.frame(0),pcm.source("main",0)),[v.str("track",id)]);
}
fn test_track_budget_counts_distinct_names_in_first_seen_order()->Bool {
    let rows=buffer_fill(49,0).freeze().map_indexed(fn(i)=>fn(x)=>lane(i));
    let same=d.overlay(lane(49),[v.str("track","lane1")]);
    let allowed=fx.session(rows.take(48).concat([same]));
    let sources=[pcm.asset("main",pcm.mono(8000,[0.5f64]))];
    let plan=edit.compile(allowed,sources);
    return plan.fold(fn(x)=>length(x.tracks)==48 && x.tracks.at_or(2,"")=="lane2" && length(x.clips)==49,fn(e)=>false) &&
        edit.inspect(fx.session(rows),sources)==Err("Editorial exceeds its track budget");
}
