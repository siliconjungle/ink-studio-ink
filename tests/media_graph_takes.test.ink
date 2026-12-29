module Studio.MediaGraphTakesTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_takes.ink" as takes;
import "../src/media_graph_take_reader.ink" as reader;
import "../src/media_graph_audio.ink" as audio;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;
import "media_graph_edit_audio.ink" as fx;

fn setup(source:audio.Audio,docs:j.Json,row:j.Json)->Result<takes.Build,String> {
    let state=takes.cache(j.object([v.whole("sampleRate",8000),d.member("sourceEdits",docs)]),[fx.asset("tap",source)])?;
    return takes.build(state,row);
}
fn tap(patch:List<j.Member>)->Result<takes.Build,String> {
    return setup(fx.tap(),j.object([]),d.overlay(fx.source("tap",4),patch));
}
fn reject(patch:List<j.Member>)->Bool {return tap(patch).fold(fn(x)=>false,fn(e)=>true);}
fn ready(result:Result<takes.Build,String>)->Result<reader.Playback,String> {
    return result.fold(fn(b)=>reader.prepare(b.take,b.take.last,[]),fn(e)=>Err(e));
}
fn near(r:reader.Ready,i:f64,target:f64)->Bool {
    let value=reader.read(r,i);
    return m.abs(value.left-target)<1e-10f64 && value.left==value.right;
}
fn test_pitch_shift_restores_native_length_and_reuses_recording()->Bool {
    let result=tap([v.whole("transpose",12)]);
    let probe=ready(result);
    let next=result.fold(fn(x)=>takes.build(x.state,d.overlay(fx.source("tap",5),[v.whole("transpose",12)])),fn(e)=>Err(e));
    return probe.fold(fn(x)=>near(x.ready,-4f64,0.1975063397204592f64) && near(x.ready,0f64,-0.09323418037647396f64) &&
        near(x.ready,11f64,0.002977828680009807f64),fn(e)=>false) &&
        next.fold(fn(x)=>length(x.state.pitches)==1 && x.state.pitchCost==24f64 && x.state.sourceCost==16f64 &&
            x.take.first== -5f64 && x.take.last==11f64 && x.take.gain==1f64,fn(e)=>false);
}
fn test_tail_warp_preserves_attack_and_decodes_only_on_demand()->Bool {
    let tail=j.object([v.whole("fromSample",8),v.whole("factor",2),v.str("mode","repitch"),v.whole("joinSamples",3)]);
    let result=tap([d.member("tail",tail)]);
    let early=result.fold(fn(x)=>reader.prepare(x.take,4f64,[]),fn(e)=>Err(e));
    let full=ready(result);
    let reused=result.fold(fn(x)=>takes.build(x.state,d.overlay(fx.source("tap",3),[d.member("tail",tail)])),fn(e)=>Err(e));
    return result.fold(fn(x)=>x.take.last==20f64 && x.take.first== -4f64 && x.state.tailCost==24f64,fn(e)=>false) &&
        early.fold(fn(x)=>length(x.cache)==0 && near(x.ready,0f64,0.1f64) && near(x.ready,3f64,-0.5f64),fn(e)=>false) &&
        full.fold(fn(x)=>length(x.cache)==1 && near(x.ready,4f64,0.1f64) && near(x.ready,5f64,0.19113192599345205f64) &&
            near(x.ready,6f64,0.1625f64) && near(x.ready,19f64,0.2926298337060349f64) &&
            reader.prepare(x.ready.take,16f64,x.cache).fold(fn(y)=>length(y.cache)==1,fn(e)=>false),fn(e)=>false) &&
        reused.fold(fn(x)=>length(x.state.tails)==1 && x.state.tailCost==24f64 && x.state.sourceCost==16f64,fn(e)=>false);
}
fn test_protected_slip_checks_source_handles_and_crossfades_before_pin()->Bool {
    let s=fx.at(fx.at(fx.at(fx.tone(8000,0f64),100,0.2f64),200,0.6f64),195,0.4f64);
    let row=d.overlay(fx.take("tap",200),[d.member("slip",fx.slip(-20f64,10))]);
    let played=ready(setup(s,j.object([]),row));
    let bad=setup(s,j.object([]),d.overlay(row,[d.member("slip",fx.slip(-61f64,10))]));
    let zero=tap([d.member("slip",fx.slip(0f64,1))]);
    return played.fold(fn(x)=>x.ready.take.cost==4f64 && near(x.ready,-100f64,0f64) && near(x.ready,-80f64,0.2f64) &&
        near(x.ready,-5f64,0.2f64) && near(x.ready,0f64,0.6f64),fn(e)=>false) &&
        bad==Err("Head slip exceeds handles or leaves no join before the sync") &&
        zero.fold(fn(x)=>x.take.cost==2f64 && d.get(x.take.report,"slip")==fx.slip(0f64,1),fn(e)=>false);
}
fn test_marker_trim_resamples_with_signed_ceiling_and_checks_document()->Bool {
    let docs=j.object([d.member("tap",fx.marker("impact",201,16000,400))]);
    let raw=d.overlay(fx.take("tap",200),d.fields(fx.marked("tap","impact")));
    let s=fx.tone(16000,0f64);
    let result=setup(s,docs,raw);
    return result.fold(fn(x)=>x.take.pin==201f64 && x.take.first== -60f64 && x.take.last==50f64 &&
        x.take.step==2f64 && d.text(x.take.report,"marker")=="impact",fn(e)=>false) &&
        setup(fx.tone(8000,0f64),docs,raw)==Err("Source edit does not match the editorial PCM") &&
        setup(s,docs,d.overlay(raw,[v.whole("toSample",201)]))==Err("Take trim would remove its sync sample") &&
        setup(s,docs,fx.marked("tap","no"))==Err("Unknown source sync marker no");
}
fn test_invalid_tail_slip_trim_and_resampling_boundaries()->Bool {
    let source=fx.source("tap",4);
    let decay=j.object([v.whole("fromSample",6),v.num("factor",0.5f64),v.whole("joinSamples",5)]);
    return !reject([d.member("tail",decay)]) && reject([d.member("tail",d.overlay(decay,[v.whole("joinSamples",6)]))]) &&
        reject([d.member("tail",d.overlay(decay,[v.whole("fromSample",4)]))]) && reject([d.member("tail",j.null())]) &&
        reject([v.whole("transpose",25)]) && reject([d.member("handles",fx.range(1,16))]) &&
        reject([d.member("slip",fx.slip(3f64,2))]) && reject([d.member("slip",fx.slip(0f64,0))]) &&
        reject([v.whole("toSample",4)]) && reject([v.whole("fromSample",5)]) && reject([v.whole("unused",4)]) &&
        setup(fx.tone(62,0f64),j.object([]),source)==Err("Editorial resampling ratio exceeds its range") &&
        setup(fx.tone(128001,0f64),j.object([]),source)==Err("Editorial resampling ratio exceeds its range") &&
        setup(fx.tone(128000,0f64),j.object([]),source).fold(fn(x)=>x.take.step==16f64,fn(e)=>false);
}
