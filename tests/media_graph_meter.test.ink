module Studio.MediaGraphMeterTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_meter.ink" as meter;
import "../src/media_graph_audio.ink" as audio;
import "../src/portmedia_core.ink" as core;
import "../src/js_math.ink" as m;

fn pcm(channels:u32,data:List<f64>)->audio.Audio {return audio.Audio{sampleRate:8000,channels:channels,samples:data};}
fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-12f64;}
fn burst(i:u32)->f64 {
    let envelope=if i>=1000 && i<2000 {0.96f64} else {0.05f64};
    return envelope*m.sin(3.141592653589793f64*f64_from_u32(i)/2f64+0.7853981633974483f64);
}
fn test_inter_sample_over_in_limiter_input()->Bool {
    let s=audio.Audio{sampleRate:16000,channels:1,samples:core.indices(4096).map(fn(i)=>burst(i))};
    let report=meter.meter(s,j.object([])).fold(fn(r)=>r,fn(e)=>j.null());
    let sample=v.value(report,"samplePeakDbFS");
    let peak=v.value(report,"truePeakDbTP");
    return sample< -3f64 && peak> -1f64 && sample== -3.36488f64 && peak== -0.25889f64 &&
        v.value(report,"rmsDbFS")== -9.45215f64 && v.value(report,"crestDb")==6.08728f64 &&
        v.value(report,"integratedLufs")== -6.05156f64 && v.index(report,"oversample")==8;
}
fn gated(i:u32)->f64 {
    let amplitude=if i<2200 {0.3f64} else {if i<7000 {0.0003f64} else {0.000003f64}};
    return amplitude*m.sin(f64_from_u32(i)*3.141592653589793f64*0.27f64);
}
fn test_lufs_uses_gated_overlapping_blocks_and_excludes_partial_hop()->Bool {
    let s=pcm(1,core.indices(9000).map(fn(i)=>gated(i)));
    let report=meter.meter(s,j.object([])).fold(fn(r)=>r,fn(e)=>j.null());
    return v.value(report,"integratedLufs")== -16.87594f64 && v.value(report,"rmsDbFS")== -19.58606f64 &&
        v.value(report,"truePeakDbTP")== -10.28295f64 && v.value(report,"monoLossDb")==0f64;
}
fn test_graph_window_isolated_from_adjacent_stereo_samples()->Bool {
    let s=pcm(2,[1f64,1f64,0.4f64,-0.1f64,0.5f64,0.3f64,0.7f64,0f64,-0.2f64,0.2f64,-1f64,1f64]);
    let window=j.object([v.whole("firstSample",1),v.whole("endSample",5)]);
    let report=meter.meterMix(s,window).fold(fn(r)=>r.value,fn(e)=>j.null());
    return v.index(report,"frames")==4 && v.index(report,"channels")==2 && v.index(report,"firstSample")==1 &&
        v.index(report,"endSample")==5 && v.value(report,"samplePeakDbFS")== -3.09804f64 &&
        v.value(report,"truePeakDbTP")== -2.33313f64 && v.value(report,"rmsDbFS")== -8.69666f64 &&
        v.value(report,"integratedLufs")== -4.59949f64 && v.value(report,"monoLossDb")== -2.48094f64 &&
        v.value(report,"correlation")==0.19296f64 && d.get(report,"monoSilent")==j.boolean(false);
}
fn test_empty_window_silence_and_missing_right_energy_use_nulls()->Bool {
    let s=pcm(2,[1f64,0f64]);
    let empty=meter.meterMix(s,j.object([v.whole("firstSample",1)])).fold(fn(r)=>r.value,fn(e)=>j.null());
    let left=meter.meter(s,j.object([])).fold(fn(r)=>r,fn(e)=>j.null());
    return d.get(empty,"monoSilent")==j.boolean(true) && v.index(empty,"frames")==0 &&
        d.get(empty,"rmsDbFS")==j.null() && d.get(empty,"integratedLufs")==j.null() &&
        d.get(empty,"monoLossDb")==j.null() && d.get(empty,"truePeakDbTP")==j.null() &&
        d.get(left,"correlation")==j.null() && v.value(left,"integratedLufs")==1.73116f64 &&
        v.value(left,"monoLossDb")== -3.0103f64 && v.value(left,"crestDb")==3.0103f64;
}
fn test_rejects_invalid_window_shape_rate_and_unnormalized_meter_input()->Bool {
    let s=pcm(1,[0f64,1f64]);
    return meter.meterMix(s,j.object([v.whole("firstSample",2),v.whole("endSample",1)])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meterMix(s,j.object([v.num("endSample",0.5f64)])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meter(s,j.object([v.whole("endSample",3)])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meter(s,j.object([v.whole("first",0)])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meter(pcm(3,[0f64,0f64,0f64]),j.object([])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meter(audio.Audio{..s,sampleRate:96001},j.object([])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.meter(pcm(1,[1.01f64]),j.object([])).fold(fn(x)=>false,fn(e)=>true);
}
fn test_decoded_peaks_are_unrounded_multichannel_and_include_overs()->Bool {
    let s=pcm(3,[-0.2f64,0.75f64,1.2f64,1.8f64,0.9f64,-0.1f64,0.1f64,-0.9f64,-1.2f64,1.8f64,0.9f64,-1f64]);
    let report=meter.peaks(audio.Audio{..s,sampleRate:1}).fold(fn(r)=>r,fn(e)=>j.null());
    let loud=meter.peaks(pcm(1,[0.95f64,0.95f64,-0.95f64,-0.95f64,0.95f64,0.95f64,-0.95f64,-0.95f64]));
    return v.index(report,"sampleOvers")==4 && v.index(report,"oversample")==8 &&
        near(v.value(report,"samplePeakDbFS"),5.105450102066121f64) &&
        near(v.value(report,"truePeakDbTP"),5.32348718433237f64) &&
        loud.fold(fn(r)=>v.index(r,"sampleOvers")==0 && near(v.value(r,"truePeakDbTP"),2.6213834204483084f64),fn(e)=>false);
}
fn test_peak_reader_enforces_float_and_interleaving_limits()->Bool {
    let s=audio.Audio{sampleRate:768000,channels:64,samples:buffer_fill(64,0f64).freeze()};
    return meter.peaks(s).fold(fn(r)=>d.get(r,"truePeakDbTP")==j.null() && d.get(r,"samplePeakDbFS")==j.null(),fn(e)=>false) &&
        meter.peaks(pcm(1,[3.4028234663852886e38f64])).fold(fn(x)=>true,fn(e)=>false) &&
        meter.peaks(pcm(1,[3.402823466385289e38f64])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.peaks(pcm(1,[m.nan()])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.peaks(pcm(2,[0f64])).fold(fn(x)=>false,fn(e)=>true) &&
        meter.peaks(pcm(65,buffer_fill(65,0f64).freeze())).fold(fn(x)=>false,fn(e)=>true) &&
        meter.peaks(pcm(1,[])).fold(fn(x)=>false,fn(e)=>true);
}
