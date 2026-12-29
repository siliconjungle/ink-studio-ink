module Studio.MediaGraphMonitorTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_monitor.ink" as monitor;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_assets.ink" as assets;
import "../src/portmedia_core.ink" as core;
import "../src/js_math.ink" as m;

fn hook(i:u32)->f64 {return 0.14f64*m.sin(6.283185307179586f64*1100f64*f64_from_u32(i)/16000f64);}
fn stereo(side:Bool)->audio.Audio {
    var data:Buffer<f64>=Buffer.empty();
    for i in core.indices(8192) {
        let bass=if side {0f64} else {0.48f64*m.sin(6.283185307179586f64*65f64*f64_from_u32(i)/16000f64)};
        let x=hook(i)+bass;
        data=data.push(x).push(if side {-x} else {x});
    }
    return audio.Audio{sampleRate:16000,channels:2,samples:data.freeze()};
}
fn mode(s:String)->j.Json {return j.object([v.str("mode",s)]);}
fn test_opposite_phase_cancels_every_mono_sample()->Bool {
    let folded=monitor.preview(stereo(true),mode("mono"),None);
    let source=folded.fold(fn(x)=>d.get(x.report,"source"),fn(e)=>j.null());
    let correlation=v.value(source,"correlation");
    return correlation== -1f64 && d.get(source,"monoSilent")==j.boolean(true) &&
        folded.fold(fn(x)=>x.value.channels==1 && x.value.samples==buffer_fill(8192,0f64).freeze() &&
            d.get(d.get(x.report,"monitor"),"truePeakDbTP")==j.null(),fn(e)=>false);
}
fn test_focus_remains_aligned_as_small_speakers_roll_off_bass()->Bool {
    let center=stereo(false);
    let focus=audio.Audio{sampleRate:16000,channels:1,samples:core.indices(8192).map(fn(i)=>hook(i))};
    let one=monitor.preview(center,mode("small-speaker"),Some(focus));
    let report=one.fold(fn(row)=>row.report,fn(e)=>j.null());
    let before=v.value(d.get(report,"source"),"rmsDbFS");
    let after=v.value(d.get(report,"monitor"),"rmsDbFS");
    let change=v.value(d.get(report,"focus"),"changeDb");
    let original=v.value(d.get(report,"focus"),"originalRelativeDb");
    let monitored=v.value(d.get(report,"focus"),"monitorRelativeDb");
    return after<before-8f64 && change> -0.5f64 && monitored>original+8f64 &&
        before== -9.02859f64 && after== -19.911f64 && change== -0.01757f64 &&
        original== -11.05997f64 && monitored== -0.19513f64 &&
        v.index(d.get(report,"bandwidth"),"highHz")==4600 &&
        center.samples.at_or(14,0f64)==hook(7)+0.48f64*m.sin(6.283185307179586f64*65f64*7f64/16000f64);
}
fn pulse()->audio.Audio {
    return audio.Audio{sampleRate:8000,channels:1,samples:[1f64,1f64,1f64,1f64,-1f64,-1f64,-1f64,-1f64,
        1f64,1f64,1f64,-1f64,-1f64,0f64,-0.3f64,0.5f64,0f64,0f64]};
}
fn test_custom_graph_band_shared_trim_and_unmodified_stereo_default()->Bool {
    let s=pulse();
    let settings=j.object([v.str("mode","small-speaker"),v.whole("lowHz",100),v.whole("highHz",1800)]);
    let result=monitor.monitorMix(s,settings,[assets.Asset{name:"focus",source:s}]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let samples=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let dry=monitor.monitorMix(s,j.object([]),[]);
    return v.value(report,"outputGainDb")== -2.85356f64 && v.value(d.get(report,"focus"),"changeDb")== -4.06141f64 &&
        v.value(d.get(report,"focus"),"monitorRelativeDb")==0f64 && v.value(d.get(report,"monitor"),"truePeakDbTP")==0.00094f64 &&
        m.abs(samples.at_or(1,0f64)-0.5198147983039265f64)<1e-12f64 && samples.at_or(6,0f64)== -1f64 &&
        m.abs(samples.at_or(17,0f64)-0.12068287928595804f64)<1e-12f64 &&
        dry.fold(fn(x)=>x.value==s && d.text(x.report,"mode")=="stereo" && !d.has(x.report,"focus") &&
            !d.has(x.report,"bandwidth") && d.get(x.report,"source")==d.get(x.report,"monitor"),fn(e)=>false);
}
fn fails(x:Result<monitor.Output,String>)->Bool {return x.fold(fn(a)=>false,fn(e)=>true);}
fn test_bad_mode_reference_bandwidth_and_focus_alignment()->Bool {
    let s=pulse();
    let wrong=assets.Asset{name:"other",source:s};
    let options=mode("mono");
    return fails(monitor.monitorMix(s,options,[wrong])) && fails(monitor.preview(s,j.object([v.whole("lowHz",80)]),None)) &&
        fails(monitor.preview(s,mode("quad"),None)) && fails(monitor.preview(s,j.object([v.whole("trim",1)]),None)) &&
        fails(monitor.preview(s,j.object([v.str("mode","small-speaker"),v.whole("lowHz",1200),v.whole("highHz",2399)]),None)) &&
        fails(monitor.preview(s,j.object([v.str("mode","small-speaker"),v.whole("highHz",3841)]),None)) &&
        fails(monitor.monitorMix(s,options,[assets.Asset{name:"focus",source:audio.Audio{..s,sampleRate:16000}}])) &&
        fails(monitor.preview(s,options,Some(audio.Audio{..s,samples:s.samples.drop(1)})));
}
