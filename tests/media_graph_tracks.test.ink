module Studio.MediaGraphTrackTests;
import "std:json" as j;
import "../src/media_graph_tracks.ink" as tracks;
import "../src/media_graph_cues.ink" as cues;
import "../src/media_graph_input.ink" as input;
import "../src/media_graph_time.ink" as time;
import "../src/media_graph_records.ink" as v;
import "../src/animation_timecode.ink" as tc;
import "../src/portauthor_document.ink" as d;

fn ratio(n:f64,q:f64)->j.Json {return j.object([v.num("numerator",n),v.num("denominator",q)]);}
fn score()->j.Json {
    let first=j.object([v.str("id","before"),v.str("name","Offstage"),v.whole("time",0)]);
    let next=j.object([v.str("id","seed"),v.str("name","Seed"),d.member("timecode",ratio(1f64,3f64))]);
    return cues.makeMusicalEvents([first,next]).fold(fn(x)=>x,fn(e)=>j.null());
}
fn channel()->String {return "stem:drums:envelope";}
fn stems()->j.Json {
    let other=j.object([v.num("time",0.1f64),v.str("channel","stem:other:envelope"),v.str("kind","pulse"),v.whole("value",1)]);
    let set=j.object([v.num("time",0.2f64),v.str("channel",channel()),v.str("kind","set"),v.num("value",0.1f64)]);
    let hit=j.object([v.num("time",0.5f64),v.str("channel",channel()),v.str("kind","pulse"),d.member("value",j.object([v.num("level",0.8f64)]))]);
    return input.document(j.object([]),[other,set,hit]);
}
fn named(key:String,source:j.Json,fields:List<j.Member>)->j.Member {
    return d.member(key,j.object([d.member("source",source)].concat(fields)));
}
fn drums()->j.Member {return named("drums",stems(),[v.entries("channels",[j.text(channel())])]);}
fn first()->j.Json {return j.object([named("first",score(),[d.member("offset",ratio(-1f64,6f64))])]);}
fn rows(set:tracks.ResultSet)->List<tracks.Event> {return set.events.fold(fn(xs)=>xs,fn(e)=>[]);}
fn test_named_track_filter_original_pulse_indices_and_exact_shift()->Bool {
    let state=tracks.cueTrackCompiler(5f64);
    let music=tracks.cueTrackEvents(state,first());
    let imported=tracks.cueTrackEvents(music.state,j.object([named("score",score(),[]),drums()]));
    let details=rows(imported).map(fn(x)=>x.detail);
    let payload=d.get(details.at_or(0,j.null()),"value");
    let expected=j.object([v.num("level",0.8f64)]);
    let seed=rows(music).map(fn(x)=>x.detail).at_or(0,j.null());
    return payload==expected && rows(music).map(fn(x)=>x.id)==["seed"] &&
        rows(music).map(fn(x)=>x.time)==[tc.div(time.number(1f64),time.number(6f64))] &&
        d.text(seed,"cueTrack")=="first" && d.text(seed,"name")=="Seed" && d.text(seed,"cueId")=="seed" &&
        v.value(seed,"sourceTime")==1f64/3f64 && d.get(seed,"sourceTimecode")==ratio(1f64,3f64) &&
        rows(imported).map(fn(x)=>x.id)==["pulse-2","before","seed"] &&
        rows(imported).map(fn(x)=>x.kind)==["audio-trigger","music-cue","music-cue"] &&
        imported.state.scanned==7f64 && imported.state.imported==4f64;
}
fn test_nested_import_limits_persist_across_failures()->Bool {
    let start=tracks.cueTrackCompiler(2f64);
    let firstRun=tracks.cueTrackEvents(start,first());
    let failed=tracks.cueTrackEvents(firstRun.state,j.object([named("score",score(),[])]));
    let retry=tracks.cueTrackEvents(failed.state,j.object([drums()]));
    let exact=tracks.cueTrackEvents(tracks.Compiler{..start,scanned:99998f64},first());
    let over=tracks.cueTrackEvents(exact.state,first());
    let beyond=tracks.cueTrackEvents(start,j.object([named("late",score(),[v.whole("offset",1000000000)])]));
    return failed.events==Err("Timeline cue tracks exceed the time or event budget") && failed.state.imported==3f64 &&
        retry.state.imported==4f64 && retry.events==failed.events && exact.state.scanned==100000f64 && length(rows(exact))==1 &&
        over.events==Err("Timeline cue tracks exceed their source event budget") && over.state.scanned==100002f64 &&
        beyond.events==failed.events && beyond.state.imported==1f64;
}
fn rejects(entry:j.Member)->Bool {
    let start=tracks.cueTrackCompiler(99f64);
    let outcome=tracks.cueTrackEvents(start,j.object([entry]));
    return outcome.events.fold(fn(x)=>false,fn(e)=>true) && outcome.state==start;
}
fn test_reject_invalid_sources_names_and_channel_filters()->Bool {
    let inputName=j.text(channel());
    let wrong=d.overlay(stems(),[v.whole("version",2)]);
    let tooMany=buffer_fill(33,0).freeze().map_indexed(fn(i)=>fn(z)=>named(v.token(f64_from_u32(i)),wrong,[]));
    let invalid=tracks.cueTrackEvents(tracks.cueTrackCompiler(50f64),j.object(tooMany));
    return rejects(named("bad:name",score(),[])) && rejects(named("constructor",score(),[])) &&
        rejects(named("x",wrong,[])) && rejects(named("x",score(),[v.entries("channels",[inputName])])) &&
        rejects(named("x",stems(),[v.entries("channels",[inputName,inputName])])) &&
        rejects(named("x",stems(),[v.entries("channels",[])])) && invalid.events==Err("Expected up to 32 named timeline cue tracks");
}
