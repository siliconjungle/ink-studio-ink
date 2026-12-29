module Studio.MediaGraphTransientTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as a;
import "../src/media_graph_transients.ink" as t;
import "../src/media_graph_sample_play.ink" as play;
import "../src/media_graph_sample_edit.ink" as edit;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;
fn settings()->j.Json {return j.object([v.whole("size",16),v.whole("hop",4),v.num("minGap",0.001f64),v.str("name","Accent")]);}
fn impulse(at:u32)->a.Audio {
    return a.Audio{sampleRate:1000,channels:2,samples:buffer_fill(128,0f64).set(at*2+1,0.8f64).freeze()};
}
fn test_right_channel_attack_position_and_strength()->Bool {
    let scan=t.detectTransients(impulse(8),settings());
    let row=scan.fold(fn(x)=>x.events.at_or(0,j.null()),fn(e)=>j.null());
    let detected=d.get(row,"detected");
    let strength=v.value(detected,"strength");
    let code=j.object([v.whole("numerator",8),v.whole("denominator",1000)]);
    return v.key(row)=="hit-8" && d.text(row,"name")=="Accent" && d.get(row,"timecode")==code &&
        v.value(detected,"sample")==8f64 && v.value(detected,"channel")==1f64 && m.abs(strength-1.5911208973783777f64)<1e-12f64 &&
        scan.fold(fn(x)=>v.index(x.report,"frames")==17 && v.index(x.report,"count")==1 && v.rows(x.value,"events")==x.events,fn(e)=>false);
}
fn test_detector_graph_finds_last_sample_and_ignores_silence()->Bool {
    let s=impulse(63);
    let graph=t.detect(s,settings());
    let origin=graph.fold(fn(x)=>d.get(x.events.at_or(0,j.null()),"detected"),fn(e)=>j.null());
    let quiet=t.detect(a.Audio{..s,samples:buffer_fill(128,0f64).freeze()},settings());
    let empty=t.detectTransients(a.Audio{sampleRate:12000,channels:1,samples:[]},j.object([]));
    let events=empty.fold(fn(x)=>x.events,fn(e)=>[j.null()]);
    return events==[] && v.value(origin,"sample")==63f64 && m.abs(v.value(origin,"strength")-1.8601157425668893f64)<1e-12f64 &&
        quiet.fold(fn(x)=>length(x.events)==0,fn(e)=>false) && empty.fold(fn(x)=>v.index(x.report,"frames")==0,fn(e)=>false);
}
fn test_propose_slices_keeps_immutable_source_and_attack_strength()->Bool {
    let source=impulse(8);
    let settingsRow=j.object([d.member("detect",settings()),d.member("source",j.object([v.str("id","shot")]))]);
    let result=t.proposeSampleSlices(source,settingsRow);
    let doc=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let marker=v.rows(doc,"markers").at_or(0,j.null());
    let slice=play.render(source,doc,j.object([v.str("slice","hit-8")]));
    let plain=t.create(source,j.object([]));
    return v.key(marker)=="hit-8" && v.index(marker,"at")==8 && d.text(marker,"kind")=="attack" &&
        m.abs(v.value(marker,"strength")-1.5911208973783777f64)<1e-12f64 && v.key(d.get(doc,"source"))=="shot" &&
        slice.fold(fn(x)=>x.value.samples==source.samples.drop(16),fn(e)=>false) &&
        plain.fold(fn(x)=>length(v.rows(x,"markers"))==0 && v.key(d.get(x,"source"))=="recording",fn(e)=>false);
}
fn test_detection_settings_and_sample_source_rejections()->Bool {
    let source=a.Audio{sampleRate:12000,channels:1,samples:[]};
    let invalid="Invalid transient detection settings";
    return t.detectTransients(source,j.object([v.whole("size",100)]))==Err(invalid) &&
        t.detectTransients(source,j.object([v.whole("hop",0)]))==Err(invalid) &&
        t.detectTransients(source,j.object([v.whole("minStrength",0)]))==Err(invalid) &&
        t.detectTransients(source,j.object([v.str("name","x\n")]))==Err(invalid) &&
        t.detect(source,j.object([v.whole("channel",2)]))==Err("Choose all channels, a mix, or a zero-based channel index") &&
        t.create(source,j.object([]))==Err("Invalid sample edit source") &&
        t.proposeSampleSlices(source,j.object([v.whole("detect",0)]))==Err("Invalid sample slice options");
}
fn pulse(i:u32,center:u32)->f64 {
    if i<center || i>=center+125 {return 0f64;}
    let x=f64_from_u32(i-center);
    return 0.75f64*m.cos(x*1.79f64)*m.exp(-x*0.019f64);
}
fn hits()->a.Audio {
    return a.Audio{sampleRate:8000,channels:1,samples:buffer_fill(8000,0f64).freeze().map_indexed(fn(i)=>fn(z)=>pulse(i,960)+pulse(i,3360)+pulse(i,5920))};
}
fn test_original_detector_proposals_marker_edits_and_slice_pcm()->Bool {
    let pcm=hits();
    let detect=j.object([v.num("minGap",0.16f64),v.whole("sensitivity",2)]);
    let source=t.create(pcm,j.object([d.member("detect",detect)])).fold(fn(x)=>x,fn(e)=>j.null());
    let positions=v.rows(source,"markers").map(fn(x)=>v.index(x,"at"));
    let changes=[j.object([v.str("op","move"),v.str("id","hit-960"),v.whole("at",957)]),
        j.object([v.str("op","delete"),v.str("id","hit-3360")]),
        j.object([v.str("op","add"),v.str("id","second"),v.whole("at",3358),v.str("kind","attack")]),
        j.object([v.str("op","splitHit"),v.str("id","hit-960"),v.whole("body",972),v.whole("tail",1032),
            v.str("bodyId","body"),v.str("tailId","tail")])];
    let doc=edit.edit(source,changes).fold(fn(x)=>x,fn(e)=>j.null());
    let preview=play.audition(pcm,doc,j.object([v.str("marker","hit-960"),v.whole("before",16),v.whole("after",80)]));
    let center=preview.fold(fn(x)=>v.index(x.report,"center"),fn(e)=>0);
    let body=play.render(pcm,doc,j.object([v.str("slice","body")]));
    return center==16 && positions==[960,3360,5920] && preview.fold(fn(x)=>x.value.samples==pcm.samples.drop(941).take(96),fn(e)=>false) &&
        body.fold(fn(x)=>x.value.samples==pcm.samples.drop(972).take(60),fn(e)=>false) &&
        v.index(v.rows(source,"markers").at_or(0,j.null()),"at")==960;
}
fn test_full_second_final_sample_attack_with_default_settings()->Bool {
    let source=a.Audio{sampleRate:12000,channels:1,samples:buffer_fill(12000,0f64).set(11999,0.8999999761581421f64).freeze()};
    let scan=t.detectTransients(source,j.object([]));
    let positions=scan.fold(fn(x)=>x.events.map(fn(row)=>v.index(d.get(row,"detected"),"sample")),fn(e)=>[]);
    return positions==[11999];
}
