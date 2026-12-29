module Studio.MediaGraphStemTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_stems.ink" as stems;
import "../src/media_graph_assets.ink" as assets;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_clock.ink" as clock;
import "../src/media_graph_replay.ink" as replay;
import "../src/media_graph_time.ink" as time;
import "../src/animation_timecode.ink" as tc;
import "../src/js_math.ink" as m;

fn mono(name:String,rate:u32,values:List<f64>)->assets.Asset {
    return assets.Asset{name:name,source:audio.Audio{sampleRate:rate,channels:1,samples:values}};
}
fn settings(name:String,fields:List<j.Member>)->j.Member {return d.member(name,j.object(fields));}
fn lane(attack:f64,release:f64,threshold:f64,reset:f64)->j.Member {
    return settings("envelope",[v.num("attack",attack),v.num("release",release),v.num("threshold",threshold),v.num("resetThreshold",reset)]);
}
fn at(seconds:f64)->replay.Options {
    return replay.Options{..replay.defaults(),timing:clock.Options{..clock.defaults(),time:Some(seconds)}};
}
fn ctx(seconds:f64)->clock.Context {return clock.Context{time:seconds,take:None};}
fn take(frame:u32)->replay.Options {
    let rate=tc.div(time.number(30000f64),time.number(1001f64));
    let mark=clock.Take{frame:frame,picture:rate};
    return replay.Options{..replay.defaults(),timing:clock.Options{..clock.defaults(),take:Some(mark)}};
}
fn listen(result:Result<stems.Bank,String>,options:replay.Options)->Result<stems.Sample,String> {
    let bank=result?;
    return stems.sample(bank,options);
}
fn value(result:Result<stems.Sample,String>,key:String)->j.Json {return result.fold(fn(x)=>d.get(x.value,key),fn(e)=>j.null());}
fn level(result:Result<stems.Sample,String>,key:String)->f64 {return v.value(value(result,key),"envelope");}
fn gate(result:Result<stems.Sample,String>,key:String)->j.Json {return d.get(d.get(value(result,key),"gates"),"envelope");}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-9f64;}
fn test_independent_envelopes_hysteresis_and_rewind()->Bool {
    let drums=mono("drums",10,[0.8f64,0.8f64,0.45f64,0.45f64,0.25f64,0.8f64,0f64]);
    let swell=assets.Asset{..drums,name:"swell"};
    let mode=j.object([settings("drums",[lane(0f64,0f64,0.6f64,0.35f64)]),settings("swell",[lane(0.2f64,0.4f64,0.48f64,0.4f64)])]);
    let bank=stems.stemControls([drums,swell],mode,10f64);
    let one=listen(bank,at(0.1f64));
    let two=listen(bank,at(0.2f64));
    let events=bank.fold(fn(x)=>v.rows(x.recording,"events"),fn(e)=>[]);
    let open=gate(listen(bank,at(0.4f64)),"drums");
    let reset=gate(listen(bank,at(0.5f64)),"drums");
    let end=listen(bank,at(0.9f64));
    let initial=value(listen(bank,at(0.075f64)),"drums");
    return open==j.boolean(true) && reset==j.boolean(false) && near(level(one,"drums"),0.8f64) &&
        near(level(one,"swell"),0.8f64*(1f64-m.exp(-0.5f64))) && near(level(two,"swell"),0.8f64*(1f64-m.exp(-1f64))) &&
        events.map(fn(row)=>v.value(row,"time"))==[0.1f64,0.2f64,0.6f64] &&
        events.map(fn(row)=>d.text(row,"channel"))==["stem:drums:envelope","stem:swell:envelope","stem:drums:envelope"] &&
        level(end,"drums")==0f64 && level(end,"swell")>0f64 && listen(bank,at(0.2f64))==two &&
        initial==j.object([v.whole("envelope",0),settings("bands",[]),settings("gates",[v.flag("envelope",false)])]);
}
fn test_partial_block_exact_boundary_and_release_after_end()->Bool {
    let offset=settings("offset",[v.whole("numerator",1),v.whole("denominator",30000)]);
    let mode=j.object([settings("kick",[offset,lane(0f64,0.2f64,0.5f64,0.5f64)])]);
    let bank=stems.stemControls([mono("kick",30,[1f64])],mode,20f64);
    let first=listen(bank,take(0));
    let next=listen(bank,take(1));
    let row=next.fold(fn(x)=>x.events.at_or(0,j.null()),fn(e)=>j.null());
    let code=d.get(row,"timecode");
    let expected=j.object([v.whole("numerator",1001),v.whole("denominator",30000)]);
    let tail=listen(bank,at(1001f64/30000f64+0.2f64));
    return code==expected && level(first,"kick")==0f64 && first.fold(fn(x)=>x.events==[],fn(e)=>false) &&
        level(next,"kick")==1f64 && listen(bank,take(2)).fold(fn(x)=>x.events==[],fn(e)=>false) &&
        near(level(tail,"kick"),m.exp(-1f64)) && gate(tail,"kick")==j.boolean(false) && listen(bank,take(1))==next;
}
fn graphRows()->List<assets.Asset> {
    return [mono("bass",10,[0.9f64,0.9f64,0f64]),mono("hats",10,[0f64,0.5f64,0f64])];
}
fn graphMode()->j.Json {
    return j.object([settings("bass",[lane(0f64,0f64,0.7f64,0.7f64)]),settings("hats",[lane(0f64,0f64,0.4f64,0.4f64)])]);
}
fn test_graph_cache_replay_output_and_reset()->Bool {
    let options=replay.Options{..replay.defaults(),timing:clock.Options{..clock.defaults(),fps:Some(clock.rate(10f64))}};
    let state=stems.instantiate();
    let first=stems.evaluate(state,graphRows(),graphMode(),10f64,options,ctx(0.1f64));
    let cached=first.fold(fn(x)=>x.state,fn(e)=>state);
    let next=stems.evaluate(cached,graphRows(),graphMode(),10f64,options,ctx(0.2f64));
    let again=stems.evaluate(cached,graphRows(),graphMode(),10f64,options,ctx(0.1f64));
    let channel=first.fold(fn(x)=>d.text(x.outputs.events.at_or(0,j.null()),"channel"),fn(e)=>"");
    let second=next.fold(fn(x)=>x.outputs.events,fn(e)=>[]);
    let source=first.fold(fn(x)=>x.outputs.recording,fn(e)=>j.null());
    let pulses=replay.evaluate(replay.instantiate(),source,options,ctx(0.2f64)).fold(fn(x)=>x.outputs.pulses,fn(e)=>[]);
    let changed=stems.evaluate(cached,graphRows(),graphMode(),5f64,options,ctx(0.1f64));
    return channel=="stem:bass:envelope" && d.text(second.at_or(0,j.null()),"channel")=="stem:hats:envelope" &&
        second==pulses && next.fold(fn(x)=>x.outputs.recording==source && x.state==cached,fn(e)=>false) && first==again &&
        stems.clear(cached)==state && changed.fold(fn(x)=>x.state!=cached && v.index(x.outputs.report,"rate")==5,fn(e)=>false);
}
fn test_invalid_stem_names_rate_channels_thresholds_and_bands()->Bool {
    let row=mono("bass",10,[0f64]);
    let empty=j.object([]);
    let unknown=j.object([settings("hats",[])]);
    let bad=j.object([settings("bass",[lane(0f64,0f64,0.3f64,0.5f64)])]);
    let band=settings("bands",[settings("envelope",[v.entries("hz",[j.number("20"),j.number("40")])])]);
    let inner=settings("bands",[settings("high",[v.entries("hz",[j.number("20"),j.number("20")])])]);
    let settingsA=j.object([settings("bass",[v.whole("channel",1)])]);
    let result=stems.evaluate(stems.instantiate(),[row],bad,10f64,replay.defaults(),ctx(0f64));
    return result==Err("Invalid stem follower timing or thresholds for envelope") &&
        stems.stemControls([row],unknown,10f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([row],settingsA,10f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([row,row],empty,10f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([assets.Asset{..row,name:"a:b"}],empty,10f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([row],empty,241f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([row],j.object([settings("bass",[band])]),10f64).fold(fn(x)=>false,fn(e)=>true) &&
        stems.stemControls([row],j.object([settings("bass",[inner])]),10f64)==Err("FFT bands need increasing frequency ranges");
}
fn opposite(name:String,hz:f64)->assets.Asset {
    var samples:Buffer<f64>=Buffer.empty();
    for i in 0..1024 {
        let x=if i<384 {0f64} else {0.8f64*m.sin(6.283185307179586f64*f64_from_u32(i)*hz/1024f64)};
        samples=samples.push(x);
        samples=samples.push(-x);
    }
    return assets.Asset{name:name,source:audio.Audio{sampleRate:1024,channels:2,samples:samples.freeze()}};
}
fn analysis(name:String,channel:String)->j.Member {
    let low=settings("low",[v.entries("hz",[j.number("48"),j.number("82")]),v.num("threshold",0.5f64),v.whole("attack",0),v.num("release",0.1f64)]);
    let high=settings("high",[v.entries("hz",[j.number("230"),j.number("282")]),v.num("threshold",0.4f64),v.whole("attack",0),v.num("release",0.25f64)]);
    return settings(name,[v.str("channel",channel),settings("fft",[v.whole("size",128)]),settings("bands",[low,high])]);
}
fn band(result:Result<stems.Sample,String>,key:String,name:String)->f64 {
    return v.value(d.get(value(result,key),"bands"),name);
}
fn test_trailing_spectra_isolate_opposite_phase_channels()->Bool {
    let bass=opposite("bass",64f64);
    let hats=opposite("hats",256f64);
    let mix=assets.Asset{..bass,name:"mix"};
    let mode=j.object([analysis("bass","all"),analysis("hats","all"),analysis("mix","mix")]);
    let bank=stems.stemControls([bass,hats,mix],mode,32f64);
    let early=listen(bank,at(0.36f64));
    let full=listen(bank,at(0.75f64));
    let cancel=band(full,"mix","low");
    let events=bank.fold(fn(x)=>v.rows(x.recording,"events"),fn(e)=>[]);
    return cancel==0f64 && level(full,"mix")==0f64 && band(early,"bass","low")==0f64 && band(early,"hats","high")==0f64 &&
        near(band(full,"bass","low"),0.8f64) && near(band(full,"hats","high"),0.8f64) &&
        band(full,"hats","low")<0.002f64 && band(full,"bass","high")<0.002f64 &&
        events.map(fn(row)=>d.text(row,"channel"))==["stem:hats:high","stem:bass:low"] &&
        foldl(events,true,fn(row)=>fn(ok)=>ok && v.value(row,"time")>0.375f64);
}
fn test_channel_peak_negative_offset_and_empty_sources()->Bool {
    let stem=assets.Asset{name:"tap",source:audio.Audio{sampleRate:10,channels:2,samples:[0f64,1f64,0f64,0.8f64,0f64,0f64,0f64,0f64,0f64,0.9f64]}};
    let track=settings("envelope",[v.whole("attack",0),v.whole("release",0),v.num("threshold",0.85f64),v.str("measure","peak")]);
    let mode=j.object([settings("tap",[v.whole("channel",1),v.num("offset",-0.25f64),track])]);
    let bank=stems.stemControls([stem,mono("empty",10,[])],mode,5f64);
    let events=bank.fold(fn(x)=>v.rows(x.recording,"events"),fn(e)=>[]);
    let start=listen(bank,at(0f64));
    return length(events)==1 && v.value(events.at_or(0,j.null()),"time")==0.25f64 &&
        level(start,"tap")==1f64 && level(start,"empty")==0f64 && level(listen(bank,at(0.25f64)),"tap")==0.9f64;
}
