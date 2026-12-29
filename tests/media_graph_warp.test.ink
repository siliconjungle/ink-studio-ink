module Studio.MediaGraphWarpTests;
import "std:json" as j;
import "../src/media_graph_warp.ink" as warp;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as audio;
import "../src/portmedia_spectral.ink" as dsp;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;

fn fraction(a:u32,b:u32)->j.Json {return j.object([v.whole("numerator",a),v.whole("denominator",b)]);}
fn pin(from:u32,to:u32)->j.Json {return j.object([v.whole("sourceSample",from),v.whole("targetSample",to)]);}
fn picture()->audio.Audio {
    var data:Buffer<f64>=buffer_fill(40000,0f64);
    data=data.set(8000,0.8f64).set(8001,-0.6f64).set(8002,0.3f64).set(8003,-0.2f64);
    data=data.set(30000,0.7f64).set(30001,-0.55f64).set(30002,0.4f64).set(30003,-0.21f64);
    return audio.Audio{sampleRate:16000,channels:2,samples:data.freeze()};
}
fn options()->j.Json {
    let first=j.object([v.str("id","first"),v.whole("sourceSample",4000),v.whole("targetFrame",9)]);
    let second=j.object([v.str("id","second"),v.whole("sourceSample",15000),d.member("targetTime",fraction(7,8))]);
    return j.object([v.str("mode","beats"),v.flag("detect",false),d.member("fps",fraction(30000,1001)),
        v.whole("targetFrames",19000),v.entries("markers",[first,second])]);
}
fn region(samples:List<f64>,first:u32,n:u32)->List<f64> {return samples.drop(first).take(n);}
fn test_picture_and_rational_pins_keep_stereo_attacks()->Bool {
    let source=picture();
    let result=warp.warpAudio(source,options());
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let markers=v.rows(report,"markers");
    let first=markers.at_or(1,j.null());
    let second=markers.at_or(2,j.null());
    return length(data)==38000 && length(markers)==4 && d.get(report,"fps")==fraction(30000,1001) &&
        v.index(first,"targetSample")==4804 && v.index(second,"targetSample")==14000 && v.index(first,"targetFrame")==9 &&
        v.key(first)=="first" && v.key(second)=="second" && d.text(first,"kind")=="pin" &&
        region(data,9608,4)==region(source.samples,8000,4) && region(data,28000,4)==region(source.samples,30000,4) &&
        data.at_or(9606,1f64)==0f64 && data.at_or(27998,1f64)==0f64;
}
fn probe()->audio.Audio {
    let samples=buffer_fill(96,0f64).freeze().map_indexed(fn(i)=>fn(z)=>
        0.65f64*m.sin(6.283185307179586f64*f64_from_u32(i+1)/9f64)+0.05f64*m.cos(f64_from_u32(i)/8f64));
    return audio.Audio{sampleRate:1000,channels:1,samples:samples};
}
fn read(data:List<f64>,i:u32)->f64 {return data.at_or(i,99f64);}
fn close(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-10f64;}
fn rendered(mode:String)->List<f64> {
    let config=j.object([v.str("mode",mode),v.num("speed",0.8f64)]);
    let raw=if mode=="beats" {d.overlay(config,[v.flag("detect",false)])} else {config};
    return warp.warpFrame(probe(),raw).fold(fn(x)=>x.value.samples,fn(e)=>[]);
}
fn test_speech_and_filtered_varispeed_against_reference_samples()->Bool {
    let speech=rendered("speech");
    let repitch=rendered("repitch");
    let beats=rendered("beats");
    return length(speech)==120 && length(repitch)==120 && length(beats)==120 &&
        close(read(speech,23),-0.6111502197759503f64) && close(read(speech,56),0.6088086457506743f64) &&
        close(read(speech,90),0.37547495350569604f64) && close(read(speech,119),-0.5082490813954672f64) &&
        close(read(repitch,1),0.6411723244476614f64) && close(read(repitch,23),0.5055180801958141f64) &&
        close(read(repitch,56),0.38328272637540634f64) && close(read(repitch,119),-0.5495160379938019f64) &&
        close(read(beats,56),0.6006116251770516f64) && read(beats,95)==0f64 && read(beats,119)==0f64;
}
fn test_peak_locked_tonal_warp_and_initial_accumulator()->Bool {
    let tones=rendered("tones");
    let initial=buffer_fill(120,0f64).set(23,0.25f64).freeze();
    let pieces=[dsp.Piece{from:0f64,to:96f64,start:0f64,end:120f64,rate:0.8f64}];
    let direct=warp.warpTones(probe(),initial,pieces,false).fold(fn(x)=>x,fn(e)=>[]);
    return length(tones)==120 && length(direct)==120 && close(read(tones,0),0.44570714774437487f64) &&
        close(read(tones,23),-0.5711034928781188f64) && close(read(tones,56),0.6149807138409519f64) &&
        close(read(tones,119),0.3130974649998489f64) && close(read(direct,23),-0.3982059678688445f64) &&
        read(direct,0)==read(tones,0) && read(direct,119)==read(tones,119);
}
fn test_tonal_single_precision_scratch_and_invalid_shape()->Bool {
    let source=probe();
    let initial=buffer_fill(120,0f64).set(23,0.25f64).freeze();
    let pieces=[dsp.Piece{from:0f64,to:96f64,start:0f64,end:120f64,rate:0.8f64}];
    let result=warp.warpTones(source,initial,pieces,true).fold(fn(x)=>x,fn(e)=>[]);
    return read(result,0)==0.44570714235305786f64 && read(result,23)== -0.3982059955596924f64 &&
        read(result,119)==0.3130974769592285f64 && warp.warpTones(source,initial,[],false).fold(fn(x)=>false,fn(e)=>true);
}
fn strike(i:u32,center:u32)->f64 {
    if i<center || i>=center+400 {return 0f64;}
    let x=f64_from_u32(i-center);
    return 0.8f64*m.cos(x*2.6f64)*m.exp(-x*0.016f64);
}
fn attacks()->audio.Audio {
    let data=buffer_fill(16000,0f64).freeze().map_indexed(fn(i)=>fn(z)=>strike(i,1600)+strike(i,6200)+strike(i,10900));
    return audio.Audio{sampleRate:16000,channels:1,samples:data};
}
fn tempo()->j.Json {
    let change=j.object([v.whole("from",100),v.whole("to",140)]);
    return j.object([v.str("mode","beats"),d.member("tempo",change),d.member("detect",j.object([v.num("minGap",0.16f64)]))]);
}
fn test_tempo_warp_preserves_all_original_attack_samples()->Bool {
    let source=attacks();
    let result=warp.warpAudio(source,tempo());
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let target=v.index(report,"targetFrames");
    let hits=v.rows(report,"markers").filter(fn(row)=>d.text(row,"kind")=="transient");
    return target==11429 && length(data)==target && hits.map(fn(x)=>v.index(x,"sourceSample"))==[1600,6200,10900] &&
        hits.map(fn(x)=>v.index(x,"targetSample"))==[1143,4429,7786] &&
        close(v.value(hits.at_or(0,j.null()),"strength"),1.5847192431417674f64) &&
        region(data,1143,96)==region(source.samples,1600,96) && region(data,4429,96)==region(source.samples,6200,96) &&
        region(data,7786,96)==region(source.samples,10900,96);
}
fn rejected(source:audio.Audio,fields:List<j.Member>)->Bool {
    return warp.warpFrame(source,j.object(fields)).fold(fn(x)=>false,fn(e)=>true);
}
fn target(source:audio.Audio,fields:List<j.Member>)->u32 {
    let result=warp.warpAudio(source,j.object([v.flag("detect",false)].concat(fields)));
    return result.fold(fn(x)=>v.index(x.report,"targetFrames"),fn(e)=>0);
}
fn test_duration_speed_interval_bounds_and_last_pin()->Bool {
    let source=probe();
    let first=d.overlay(pin(0,0),[v.str("id","start")]);
    let last=d.overlay(pin(96,101),[v.str("id","end")]);
    let result=warp.warpAudio(source,j.object([v.flag("detect",false),v.entries("markers",[last,first])]));
    let marks=result.fold(fn(x)=>v.rows(x.report,"markers"),fn(e)=>[]);
    return marks.map(fn(row)=>v.key(row))==["start","end"] && result.fold(fn(x)=>length(x.value.samples)==101,fn(e)=>false) &&
        target(source,[v.num("speed",0.125f64)])==768 && target(source,[v.whole("speed",8)])==12 &&
        target(source,[v.whole("targetFrames",12)])==12 && rejected(source,[v.whole("targetFrames",11)]) &&
        rejected(source,[v.num("speed",8.01f64)]) && rejected(source,[v.entries("markers",[last]),v.whole("targetFrames",100)]) &&
        rejected(source,[v.entries("markers",[pin(0,1)])]) && rejected(source,[v.entries("markers",[pin(10,1)])]);
}
fn test_reject_bad_markers_modes_clocks_and_duration_conflicts()->Bool {
    let source=probe();
    let first=d.overlay(pin(8,8),[v.str("id","same")]);
    let second=d.overlay(pin(16,16),[v.str("id","same")]);
    let frame=j.object([v.whole("sourceSample",20),v.whole("targetFrame",1)]);
    let mixed=d.overlay(frame,[v.whole("targetSample",1)]);
    let broken=j.object([v.whole("targetFrames",120),v.whole("speed",2)]);
    return warp.warpFrame(source,broken)==Err("Choose a warp mode and at most one duration control") &&
        rejected(source,[v.entries("markers",[first,second])]) && rejected(source,[v.entries("markers",[frame])]) &&
        rejected(source,[v.entries("markers",[mixed]),v.whole("fps",24)]) && rejected(source,[v.whole("fps",1001)]) &&
        rejected(source,[v.entries("markers",[pin(10,22),pin(16,18)])]) && rejected(source,[v.entries("markers",[pin(12,12),pin(12,13)])]) &&
        rejected(source,[v.str("mode","other")]) && rejected(source,[v.str("mode","speech"),v.flag("detect",false)]) &&
        rejected(source,[v.entries("markers",buffer_fill(4097,j.null()).freeze())]) &&
        rejected(source,[d.member("detect",j.object([v.whole("size",15)]))]);
}
fn test_neutral_tones_speech_and_repitch_do_not_color_source()->Bool {
    let source=probe();
    let modes=["tones","speech","repitch"];
    return foldl(modes,true,fn(mode)=>fn(ok)=>ok && warp.warpAudio(source,j.object([v.str("mode",mode)]))
        .fold(fn(x)=>x.value.samples==source.samples && v.value(x.report,"gain")==1f64,fn(e)=>false));
}
fn test_authored_pin_suppresses_close_transient_and_retains_original_hit()->Bool {
    let source=attacks();
    let settings=d.overlay(tempo(),[v.entries("markers",[pin(1588,1600)])]);
    let result=warp.warpFrame(source,settings);
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let rows=result.fold(fn(x)=>v.rows(x.report,"markers"),fn(e)=>[]);
    let hits=rows.filter(fn(row)=>d.text(row,"kind")=="transient");
    return length(rows)==5 && d.text(rows.at_or(1,j.null()),"kind")=="pin" &&
        hits.map(fn(row)=>v.index(row,"sourceSample"))==[6200,10900] &&
        region(data,1600,96)==region(source.samples,1588,96);
}
