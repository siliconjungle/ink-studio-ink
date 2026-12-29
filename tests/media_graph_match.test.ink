module Studio.MediaGraphMatchTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_meter.ink" as meter;
import "../src/media_graph_match.ink" as ab;
import "../src/media_graph_audio.ink" as audio;
import "../src/portmedia_core.ink" as core;
import "../src/js_math.ink" as m;

fn near(a:f64,b:f64)->Bool {return m.abs(a-b)<1e-12f64;}
fn take(data:List<f64>)->ab.Print {
    return ab.Print{value:audio.Audio{sampleRate:8000,channels:1,samples:data},headroom:None};
}
fn dry()->ab.Print {return take([0.5f64,0.5f64,-0.5f64,-0.5f64]);}
fn wet()->ab.Print {
    return ab.Print{..take([-0.75f64,-0.75f64,0.75f64,0.75f64,0.1f64,0f64]),headroom:Some(0.5f64)};
}
fn options()->j.Json {return j.object([v.num("targetLufs",-9f64),v.num("ceilingDbTP",-3f64)]);}
fn test_match_reverses_headroom_and_pads_before_measurement()->Bool {
    let out=ab.match([dry(),wet()],options());
    let report=out.fold(fn(x)=>x.report,fn(e)=>j.null());
    let prints=out.fold(fn(x)=>x.audio,fn(e)=>[]);
    let first=prints.at_or(0,ab.empty()).samples;
    let second=prints.at_or(1,ab.empty()).samples;
    let rows=v.rows(report,"takes");
    let a=rows.at_or(0,j.null());
    let b=rows.at_or(1,j.null());
    return length(prints)==2 && length(first)==6 && first.drop(4)==[0f64,0f64] &&
        near(first.at_or(0,0f64),0.3503837886947763f64) && near(second.at_or(4,0f64),0.04716675469384918f64) &&
        d.text(report,"matching")=="integratedLufs" && v.value(report,"matchingLufs")== -9f64 &&
        d.get(report,"matchingRmsDbFS")==j.null() && v.value(d.get(b,"before"),"truePeakDbTP")==6.24139f64 &&
        v.value(a,"gainDb")== -3.08852f64 && v.value(b,"gainDb")== -12.54788f64 &&
        v.value(d.get(a,"playback"),"integratedLufs")== -9f64 && v.value(d.get(b,"playback"),"integratedLufs")== -9f64;
}
fn test_compare_uses_common_difference_trim_and_separate_raw_effect_trim()->Bool {
    let out=ab.compare(dry(),wet(),options());
    let report=out.fold(fn(x)=>x.report,fn(e)=>j.null());
    let difference=d.get(report,"difference");
    let effect=d.get(report,"effect");
    let details=d.get(report,"takes");
    return v.value(report,"matchingLufs")== -11.64111f64 && v.value(difference,"sharedGainDb")== -2.64111f64 &&
        d.text(effect,"polarity")=="processed-minus-bypass" && v.value(effect,"gainDb")== -11.72432f64 &&
        v.value(d.get(details,"bypass"),"gainDb")== -5.72963f64 && v.value(d.get(details,"rack"),"gainDb")== -15.18899f64 &&
        out.fold(fn(x)=>x.difference.samples==core.subtract(x.value.samples,x.bypass.samples) &&
            near(x.difference.samples.at_or(0,0f64),-0.5195173372706974f64) &&
            near(x.effect.samples.at_or(4,0f64),0.05185779911526053f64),fn(e)=>false);
}
fn test_subgate_first_print_controls_rms_and_silent_print_disables_matching()->Bool {
    let quiet=ab.match([take([0.00001f64,-0.00001f64,0.00002f64]),take([0.5f64,0.2f64])],j.object([]));
    let a=quiet.fold(fn(x)=>x.report,fn(e)=>j.null());
    let silent=ab.match([dry(),take([])],j.object([v.num("ceilingDbTP",-12f64)]));
    let b=silent.fold(fn(x)=>x.report,fn(e)=>j.null());
    let rows=v.rows(b,"takes");
    return d.text(a,"matching")=="rmsDbFS" && v.value(a,"matchingRmsDbFS")== -96.9897f64 &&
        v.value(v.rows(a,"takes").at_or(1,j.null()),"gainDb")== -86.84247f64 &&
        d.get(b,"matching")==j.null() && d.get(b,"matchingLufs")==j.null() && d.get(b,"matchingRmsDbFS")==j.null() &&
        v.value(rows.at_or(0,j.null()),"gainDb")== -8.63542f64 && v.value(rows.at_or(1,j.null()),"gainDb")==0f64 &&
        silent.fold(fn(x)=>x.audio.at_or(1,ab.empty()).samples==buffer_fill(4,0f64).freeze(),fn(e)=>false);
}
fn tone(n:u32,scale:f64)->audio.Audio {
    let phase=6.283185307179586f64/48000f64;
    return audio.Audio{sampleRate:48000,channels:1,samples:core.indices(n).map(fn(i)=>scale*m.sin(phase*700f64*f64_from_u32(i)))};
}
fn test_identical_quiet_prints_match_rms_and_null_exactly()->Bool {
    let tiny=ab.Print{value:tone(960,0.00003f64),headroom:None};
    let result=ab.compare(tiny,tiny,j.object([]));
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let matching=d.text(report,"matching");
    let silence=buffer_fill(960,0f64).freeze();
    return matching=="rmsDbFS" && v.value(report,"matchingRmsDbFS")== -93.46787f64 &&
        result.fold(fn(x)=>x.bypass==tiny.value && x.value==tiny.value && x.difference.samples==silence &&
            x.effect.samples==silence,fn(e)=>false);
}
fn level(s:audio.Audio,property:String)->f64 {
    return meter.meter(s,j.object([])).fold(fn(report)=>v.value(report,property),fn(e)=>m.nan());
}
fn verify(x:ab.Comparison)->Bool {
    let a=level(x.bypass,"integratedLufs");
    let b=level(x.value,"integratedLufs");
    return m.abs(a-b)<0.00003f64 && v.index(x.report,"frames")==2600 &&
        x.difference==ab.subtract(x.value,x.bypass) && level(x.effect,"rmsDbFS")> -10f64 &&
        v.value(d.get(x.report,"effect"),"gainDb")== -1.36881f64;
}
fn test_matched_gain_preserves_difference_and_unmatched_effect()->Bool {
    let phrase=tone(2400,0.35f64);
    let boost=core.gain(12f64);
    let headroom=1f64/(0.35f64*boost);
    let data=phrase.samples.map(fn(x)=>x*boost*headroom).concat(buffer_fill(200,0f64).freeze());
    let original=ab.Print{value:phrase,headroom:None};
    let processed=ab.Print{value:audio.Audio{..phrase,samples:data},headroom:Some(headroom)};
    return ab.compare(original,processed,j.object([])).fold(fn(x)=>verify(x),fn(e)=>false);
}
fn fails(out:Result<ab.Matched,String>)->Bool {return out.fold(fn(x)=>false,fn(e)=>true);}
fn test_count_format_target_and_ceiling_limits()->Bool {
    let empty=take([]);
    let stereo=ab.Print{..empty,value:audio.Audio{..empty.value,channels:2}};
    let nine=buffer_fill(9,empty).freeze();
    let lower=j.object([v.num("targetLufs",-36f64),v.num("ceilingDbTP",-0.1f64)]);
    return ab.match(nine,lower).fold(fn(x)=>length(x.audio)==9,fn(e)=>false) &&
        fails(ab.match([],lower)) && fails(ab.match(nine.concat([empty]),lower)) &&
        fails(ab.match([empty,stereo],lower)) && fails(ab.match([dry()],j.object([v.num("ceilingDbTP",0f64)]))) &&
        fails(ab.match([dry()],j.object([v.num("targetLufs",-36.1f64)]))) &&
        ab.compare(dry(),wet(),j.object([v.whole("frames",6)])).fold(fn(x)=>false,fn(e)=>true) &&
        ab.compare(dry(),ab.Print{..wet(),value:tone(6,0.3f64)},options()).fold(fn(x)=>false,fn(e)=>true);
}
