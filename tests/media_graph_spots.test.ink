module Studio.MediaGraphSpotsTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_spots.ink" as spots;
import "media_graph_editorial_fixture.ink" as fx;

fn resolve(clock:Result<spots.Clock,String>,row:j.Json,offset:f64)->j.Json {
    return clock.fold(fn(c)=>spots.spot(c,row,offset).fold(fn(s)=>s,fn(e)=>j.text(e)),fn(e)=>j.text(e));
}
fn rejected(row:j.Json)->Bool {return spots.compile(row).fold(fn(c)=>false,fn(e)=>true);}
fn test_fractional_sample_boundaries_and_start_frame_ownership()->Bool {
    let shots=[fx.shot("A",3),d.overlay(fx.shot("B",6),[v.whole("inFrame",4)])];
    let picture=j.object([d.member("fps",fx.ratio(24000,1001)),v.whole("startFrame",2),v.entries("shots",shots)]);
    let c=spots.compile(d.overlay(fx.session([]),[d.member("picture",picture)]));
    let one=resolve(c,fx.frame(1),0f64);
    let shifted=resolve(c,fx.frame(0),334f64);
    let earlier=resolve(c,fx.frame(1),-1f64);
    let spans=c.fold(fn(x)=>spots.spans(x),fn(e)=>[]);
    let zero=spots.compile(fx.canonical([]));
    let floored=resolve(zero,fx.frame(0),333f64);
    return v.value(one,"sample")==334f64 && v.value(shifted,"frame")==1f64 && d.get(shifted,"timecode")==fx.ratio(167,4000) &&
        v.value(floored,"frame")==1f64 && v.value(floored,"anchorFrame")==0f64 && v.value(floored,"anchorSample")==0f64 &&
        v.value(earlier,"sample")==333f64 && v.value(earlier,"frame")==0f64 && v.value(earlier,"beat")==0.08325f64 &&
        v.value(spans.at_or(0,j.null()),"toSample")==1001f64 && v.value(spans.at_or(1,j.null()),"fromSample")==1001f64 &&
        v.value(spans.at_or(1,j.null()),"toSample")==3003f64 && v.value(resolve(c,fx.sourceFrame("B",4),0f64),"sample")==1001f64 &&
        v.value(resolve(c,j.object([v.num("seconds",0.2f64)]),0f64),"sample")==1600f64;
}
fn test_unresolved_addresses_preserve_causes_and_offsets()->Bool {
    let c=spots.compile(fx.canonical([]));
    let offset=resolve(c,fx.frame(1),-334f64);
    return d.text(offset,"issue")=="offset-outside-picture" && v.value(offset,"anchorSample")==333f64 &&
        v.value(offset,"offsetSamples")==-334f64 && d.text(resolve(c,fx.frame(60),0f64),"issue")=="outside-picture" &&
        d.text(resolve(c,fx.sourceFrame("door",62),1f64),"issue")=="source-frame-trimmed" &&
        d.text(resolve(c,fx.sourceFrame("missing",0),0f64),"issue")=="missing-shot" &&
        d.text(resolve(c,fx.event("missing:one/1.0"),0f64),"issue")=="missing-world-event" &&
        d.text(resolve(c,j.object([v.str("cue","none")]),0f64),"issue")=="missing-clock-cue" &&
        v.isString(resolve(c,fx.event("!invalid"),0f64)) && v.isString(resolve(c,j.object([v.num("samples",1.5f64)]),0f64)) &&
        v.isString(resolve(c,j.object([v.whole("seconds",3601)]),0f64)) &&
        v.isString(resolve(c,j.object([v.whole("seconds",0),v.whole("samples",10)]),0f64));
}
fn test_clock_cues_retain_source_coordinates_and_require_unique_clip()->Bool {
    let row=fx.cue();
    let other=d.overlay(row,[v.str("clip","other")]);
    let c=spots.compile(fx.mapped([row,other],[]));
    let address=j.object([v.str("cue","phrase")]);
    let placed=resolve(c,d.overlay(address,[v.str("clip","other")]),0f64);
    return d.text(resolve(c,address,0f64),"issue")=="ambiguous-clock-cue" && d.text(placed,"kind")=="clock-cue" &&
        d.text(placed,"clip")=="other" && v.value(placed,"sample")==28809f64 && v.value(placed,"frame")==17f64 &&
        v.value(placed,"beat")==1.2004f64 && d.get(placed,"timecode")==fx.ratio(3001,5000) &&
        d.get(placed,"original")==d.get(row,"original") && d.get(placed,"anchor")==d.get(row,"anchor");
}
fn test_clock_map_rejects_stale_projection_and_mismatched_identity()->Bool {
    let row=fx.cue();
    let at=d.overlay(d.get(row,"at"),[v.whole("sample",28810)]);
    let event=j.object([v.str("world","port"),v.str("branch","main"),v.str("id","12.0")]);
    let native=d.overlay(row,[d.member("anchor",j.object([d.member("event",event)])),v.str("beatId","ink:beat:port/main/12.0")]);
    let bad=d.overlay(native,[v.str("beatId","ink:beat:port/main/10.0")]);
    let projected=d.overlay(event,[v.str("beatId","ink:public-beat:port/main/12.0")]);
    let publicCue=d.overlay(row,[d.member("anchor",j.object([d.member("event",projected)]))]);
    let mapped=fx.mapped([native,publicCue],[]);
    let map=d.get(mapped,"clockMap");
    let cut=j.object([v.str("id","A"),v.whole("frame",2)]);
    let badClock=d.overlay(d.get(map,"clock"),[v.entries("cuts",[cut,cut])]);
    return !rejected(mapped) && rejected(fx.mapped([bad],[])) &&
        rejected(fx.mapped([d.overlay(row,[d.member("at",at)])],[])) && rejected(d.overlay(mapped,[v.whole("sampleRate",44100)])) &&
        rejected(d.overlay(mapped,[d.member("clockMap",d.overlay(map,[d.member("clock",badClock)]))]));
}
fn test_shot_ledger_and_time_budgets_are_strict()->Bool {
    let raw=fx.session([]);
    let a=fx.shot("A",2);
    let base=fx.picture([a]);
    let event=fx.entry("A",1);
    let duplicated=fx.world([event,event],[]);
    let conflict=fx.world([event],[v.str("A","B")]);
    let valid=fx.world([event],[v.str("A","A"),v.str("a:1/2","A")]);
    let max=d.overlay(base,[v.whole("startFrame",999999998)]);
    let tooLate=d.overlay(max,[v.whole("startFrame",999999999)]);
    let tooLong=d.overlay(max,[v.num("fps",0.001f64)]);
    return !rejected(d.overlay(raw,[d.member("picture",max),d.member("world",valid)])) &&
        rejected(d.overlay(raw,[d.member("picture",tooLate)])) && rejected(d.overlay(raw,[d.member("picture",tooLong)])) &&
        rejected(d.overlay(raw,[d.member("picture",fx.picture([a,a]))])) && rejected(d.overlay(raw,[d.member("world",conflict)])) &&
        rejected(d.overlay(raw,[d.member("world",duplicated)])) &&
        rejected(d.overlay(raw,[d.member("world",d.overlay(valid,[v.num("simulationRate",0.009f64)]))]));
}
