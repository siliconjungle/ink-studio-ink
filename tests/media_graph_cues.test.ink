module Studio.MediaGraphCueTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_cues.ink" as cues;
import "../src/media_graph_replay.ink" as replay;
import "../src/media_graph_clock.ink" as c;
import "../src/media_graph_time.ink" as time;
import "../src/animation_timecode.ink" as tc;
import "../src/portauthor_document.ink" as d;
fn coordinate(n:u32,q:u32)->j.Json {return j.object([v.whole("numerator",n),v.whole("denominator",q)]);}
fn detection()->j.Json {return j.object([v.whole("sample",5000),v.whole("sampleRate",12000),v.num("strength",0.7f64),v.whole("channel",0)]);}
fn cue(id:String,name:String,at:f64)->j.Json {return j.object([v.str("id",id),v.str("name",name),v.num("time",at)]);}
fn hit()->j.Json {
    return j.object([v.str("id","a"),v.str("name","Hit"),d.member("timecode",coordinate(5,12)),d.member("detected",detection())]);
}
fn reference()->j.Json {
    return cues.makeMusicalEvents([hit(),cue("b","Hit",0.75f64),cue("c","Hit",1f64)]).fold(fn(x)=>x,fn(e)=>j.null());
}
fn edits()->List<j.Json> {
    return [j.object([v.str("op","move"),v.str("id","a"),v.num("time",1.25f64)]),
        j.object([v.str("op","rename"),v.str("id","a"),v.str("name","Glass accent")]),
        j.object([v.str("op","delete"),v.str("id","b")]),
        d.overlay(cue("opening","Opening",0f64),[v.str("op","add")])];
}
fn test_cue_edits_retain_detection_while_replacing_timing()->Bool {
    let source=reference();
    let result=cues.editMusicalEvents(source,edits(),j.object([]));
    let events=result.fold(fn(x)=>x.events,fn(e)=>[]);
    let last=events.at_or(2,j.null());
    let kept=d.get(last,"detected");
    let original=d.get(v.rows(source,"events").at_or(0,j.null()),"detected");
    let value=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    return kept==original && kept==detection() && !d.has(last,"timecode") && cues.musicalEventTrack(value)==Ok(value) &&
        events.map(fn(x)=>v.key(x))==["opening","c","a"] &&
        events.map(fn(x)=>v.value(x,"time"))==[0f64,1f64,1.25f64] &&
        events.map(fn(x)=>d.text(x,"name"))==["Opening","Hit","Glass accent"] &&
        d.get(v.rows(source,"events").at_or(0,j.null()),"timecode")==coordinate(5,12);
}
fn observed(recording:j.Json,options:replay.Options)->Result<replay.Sample,String> {
    let player=replay.inputReplay(recording)?;
    return replay.sample(player,options);
}
fn test_edit_graph_emits_timeline_and_pulse_payloads()->Bool {
    let result=cues.editEvents(reference(),edits(),j.object([]));
    let timeline=result.fold(fn(x)=>x.timeline,fn(e)=>j.null());
    let take=result.fold(fn(x)=>x.recording,fn(e)=>j.null());
    let options=replay.Options{..replay.defaults(),timing:c.Options{..c.defaults(),time:Some(1.25f64)},from:Some(c.seconds(1f64))};
    let pulses=observed(take,options).fold(fn(x)=>x.pulses,fn(e)=>[]);
    let row=pulses.at_or(0,j.null());
    let event=v.rows(timeline,"events").at_or(2,j.null());
    return length(pulses)==1 && d.text(row,"channel")=="music:cue" && d.text(d.get(row,"value"),"name")=="Glass accent" &&
        d.get(row,"value")==d.get(event,"detail") && d.text(event,"kind")=="music-cue" &&
        d.text(v.rows(timeline,"markers").at_or(2,j.null()),"label")=="Glass accent";
}
fn readAt(take:j.Json,frame:u32)->Result<replay.Sample,String> {
    let picture=tc.div(time.number(30000f64),time.number(1001f64));
    let clock=c.Options{..c.defaults(),take:Some(c.Take{frame:frame,picture:picture})};
    return observed(take,replay.Options{..replay.defaults(),timing:clock});
}
fn test_exact_cue_graph_after_seek_and_rewind()->Bool {
    let boundary=coordinate(1001,30000);
    let source=cues.makeMusicalEvents([cue("downbeat","Downbeat",0.01f64)]).fold(fn(x)=>x,fn(e)=>j.null());
    let change=j.object([v.str("op","move"),v.str("id","downbeat"),d.member("timecode",boundary)]);
    let result=cues.editEvents(source,[change],j.object([v.flag("exact",true)]));
    let take=result.fold(fn(x)=>x.recording,fn(e)=>j.null());
    let code=result.fold(fn(x)=>d.get(x.events.at_or(0,j.null()),"timecode"),fn(e)=>j.null());
    let timeline=result.fold(fn(x)=>x.timeline,fn(e)=>j.null());
    let first=readAt(take,1);
    return code==boundary && d.get(v.rows(timeline,"markers").at_or(0,j.null()),"time")==boundary &&
        d.get(v.rows(timeline,"events").at_or(0,j.null()),"time")==boundary &&
        readAt(take,0).fold(fn(x)=>length(x.pulses)==0,fn(e)=>false) &&
        first.fold(fn(x)=>x.pulses.map(fn(row)=>d.text(d.get(row,"value"),"name"))==["Downbeat"],fn(e)=>false) &&
        readAt(take,2).fold(fn(x)=>length(x.pulses)==0,fn(e)=>false) && readAt(take,1)==first;
}
fn test_track_guards_and_atomic_edits()->Bool {
    let before=reference();
    let remove=j.object([v.str("op","delete"),v.str("id","a")]);
    let missing=d.overlay(remove,[v.str("id","unknown")]);
    let duplicate=d.overlay(cue("a","Duplicate",2f64),[v.str("op","add")]);
    let invalid=d.overlay(hit(),[d.member("detected",d.overlay(detection(),[v.whole("channel",64)]))]);
    return cues.editMusicalEvents(before,[remove,missing],j.object([]))==Err("Invalid musical cue edit or ID for delete") &&
        cues.editMusicalEvents(before,[duplicate],j.object([]))==Err("Invalid musical cue edit or ID for add") &&
        cues.musicalEventTrack(before)==Ok(before) && cues.makeMusicalEvents([hit(),hit()])==Err("Duplicate musical cue ID") &&
        cues.makeMusicalEvents([invalid])==Err("Invalid transient detection metadata") &&
        cues.makeMusicalEvents([d.overlay(hit(),[v.whole("time",1)])]).fold(fn(x)=>false,fn(e)=>true) &&
        cues.makeMusicalEvents([cue("a:b","bad",0f64)]).fold(fn(x)=>false,fn(e)=>true) &&
        cues.musicalEventTrack(d.overlay(before,[v.whole("version",2)])).fold(fn(x)=>false,fn(e)=>true);
}
