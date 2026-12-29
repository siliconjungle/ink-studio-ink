module Studio.MediaGraphRoomTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_room.ink" as room;
import "../src/media_graph_audio.ink" as audio;
import "../src/js_math.ink" as m;
import "media_graph_post_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn jump(data:List<f64>)->f64 {
    var previous:f64=data.at_or(0,0f64);
    var peak:f64=0f64;
    for x in data {peak=m.max(peak,m.abs(x-previous));previous=x;}
    return peak;
}
fn test_seeded_room_match_repeats_and_reaches_reference_across_loop_joins()->Bool {
    let donor=fx.tone(1600,135f64,0.013f64);
    let reference=fx.tone(1200,240f64,0.036f64);
    let settings=j.object([d.member("donor",pcm.range(100,1300)),d.member("reference",pcm.range(0,1200)),
        v.whole("frames",7400),v.whole("crossfadeSamples",210),v.whole("seed",93)]);
    let result=room.matchRoom(donor,reference,settings);
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let gains=v.rows(report,"bandGainDb").map(fn(x)=>d.number(x));
    let error=m.abs(v.value(report,"referenceDbFS")-v.value(report,"outputDbFS"));
    return length(data)==7400 && result.fold(fn(x)=>x.value.sampleRate==8000,fn(e)=>false) && error<0.01f64 &&
        near(v.value(report,"referenceDbFS"),-31.884249941294073f64) && near(v.value(report,"makeupDb"),9.30867946045401f64) &&
        near(gains.at_or(0,0f64),-2.5349488103656697f64) && near(gains.at_or(1,0f64),2.489982464840611f64) &&
        near(gains.at_or(2,0f64),4.991157270907564f64) && jump(data)<0.012f64 &&
        near(data.at_or(0,0f64),0.03766144043250688f64) && near(data.at_or(210,0f64),-0.034315659398371855f64) &&
        near(data.at_or(7399,0f64),0.010092360860633191f64) && room.matchRoom(donor,reference,settings)==result;
}
fn signal(i:u32)->f64 {
    let frame=quot_or(i,2,0);
    return if word_and(i,1)==0 {(f64_from_u32(rem_or(frame,9,0))-4f64)/8f64} else {(f64_from_u32(rem_or(frame,13,0))-6f64)/10f64};
}
fn stereo()->audio.Audio {
    let data=buffer_fill(256,0f64).freeze().map_indexed(fn(i)=>fn(x)=>signal(i));
    return audio.Audio{sampleRate:8000,channels:2,samples:data};
}
fn mono()->audio.Audio {
    let data=buffer_fill(128,0f64).freeze().map_indexed(fn(i)=>fn(x)=>(f64_from_u32(rem_or(i,17,0))-8f64)/10f64);
    return pcm.mono(96000,data);
}
fn settings()->j.Json {
    return j.object([d.member("donor",pcm.range(0,128)),d.member("reference",pcm.range(0,128)),v.whole("frames",170),
        v.num("seed",4294967295f64),v.whole("maxLevelDb",0),v.whole("maxBandDb",3)]);
}
fn test_stereo_rotation_default_overlap_and_limited_band_gain()->Bool {
    let result=room.matchRoom(stereo(),mono(),settings());
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let gains=v.rows(report,"bandGainDb").map(fn(x)=>d.number(x));
    return length(data)==340 && v.value(report,"channels")==2f64 && v.value(report,"crossfadeSamples")==31f64 &&
        gains.at_or(0,0f64)==3f64 && near(gains.at_or(1,0f64),0.49809483086072626f64) && gains.at_or(2,0f64)==3f64 &&
        v.value(report,"makeupDb")==0f64 && near(v.value(report,"shapedDbFS"),-7.8234548379834825f64) &&
        near(data.at_or(0,0f64),0.09663944086574607f64) && near(data.at_or(1,0f64),0.3395466991763632f64) &&
        near(data.at_or(193,0f64),0.189243959145679f64) && data.take(146)==data.drop(194) &&
        near(data.at_or(339,0f64),-0.22263940623464717f64);
}
fn invalid(patch:j.Member)->Bool {
    return room.matchRoom(stereo(),mono(),d.overlay(settings(),[patch])).fold(fn(x)=>false,fn(e)=>true);
}
fn test_quiet_ranges_frame_limits_and_silence_rejection()->Bool {
    let quiet=pcm.mono(96000,buffer_fill(128,0f64).freeze());
    let reason="Invalid room length, match limits, or silent reference";
    return room.matchRoom(stereo(),quiet,settings())==Err(reason) && room.matchRoom(quiet,mono(),settings())==Err(reason) &&
        invalid(d.member("donor",pcm.range(0,127))) && invalid(v.whole("frames",0)) && invalid(v.whole("frames",960001)) &&
        invalid(v.whole("crossfadeSamples",7)) && !invalid(v.whole("crossfadeSamples",42)) && invalid(v.whole("crossfadeSamples",43)) &&
        invalid(v.num("seed",4294967296f64)) && invalid(v.whole("maxBandDb",25)) && invalid(v.whole("maxLevelDb",37)) &&
        invalid(v.whole("unsupported",1));
}
