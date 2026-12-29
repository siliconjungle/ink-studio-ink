module Studio.MediaGraphWarp;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as kernel;
import "portmedia_spectral.ink" as dsp;
import "portmedia_formula.ink" as formula;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "media_graph_warp_map.ink" as warp;
import "media_graph_tonal.ink" as tonal;
import "js_math.ink" as m;

record Output {value:audio.Audio,report:j.Json,}
fn recording(s:audio.Audio)->kernel.Recording {
    return kernel.Recording{samples:s.samples,channels:s.channels,frames:f64_from_u32(audio.frames(s)),rate:f64_from_u32(s.sampleRate)};
}
fn checked(result:dsp.Render)->Result<dsp.Render,String> {
    if result.error==5 {return Err("Varispeed exceeds its filter budget");}
    if result.error==6 {return Err("Speech warp exceeds its waveform search budget");}
    if result.error==7 {return Err("Tonal warp exceeds its transform budget");}
    if result.error!=0 {return Err("Audio warp produced a nonfinite sample");}
    return Ok(result);
}
// The caller-owned tonal scratch buffer becomes the initial accumulator.
// Single-precision scratch rounds each overlap-add write in the kernel.
pub fn warpTones(source:audio.Audio,initial:List<f64>,pieces:List<dsp.Piece>,single:Bool)->Result<List<f64>,String> {
    let s=audio.audio(source)?;
    if length(pieces)==0 || rem_or(length(initial),s.channels,1)!=0 {return Err("Expected warp pieces and a whole number of output frames");}
    let frames=f64_from_u32(quot_or(length(initial),s.channels,0));
    let scratch=if single {initial.map(fn(x)=>m.fround(x))} else {initial};
    let result=checked(tonal.tones(s,frames,pieces,scratch,single))?;
    return Ok(if single {result.data.map(fn(x)=>m.fround(x))} else {result.data});
}
// Beat mode copies attacks unchanged, fades shortened ends, then pads to
// the next pin. Read each region once to avoid repeated full-source scans.
fn beatChunk(s:audio.Audio,piece:dsp.Piece)->List<f64> {
    let frames=piece.end-piece.start;
    let count=m.min(piece.to-piece.from,frames);
    let tail=if piece.rate==1f64 {0f64} else {formula.beat_fade(f64_from_u32(s.sampleRate),count)};
    let data=s.samples.drop(v.natural(piece.from)*s.channels).take(v.natural(count)*s.channels);
    let first=v.natural(count-tail)*s.channels;
    let faded=data.drop(first).map_indexed(fn(i)=>fn(x)=>x*((tail-f64_from_u32(quot_or(i,s.channels,0))-1f64)/tail));
    let padding=buffer_fill(v.natural(frames-count)*s.channels,0f64).freeze();
    return data.take(first).concat(faded).concat(padding);
}
fn beats(s:audio.Audio,plan:dsp.WarpMap)->dsp.Render {
    if plan.neutral {return dsp.rendered(s.samples);}
    var data:Buffer<f64>=Buffer.empty();
    for piece in plan.pieces {
        for sample in beatChunk(s,piece) {data=data.push(sample);}
    }
    return dsp.rendered(data.freeze());
}
pub fn warpAudio(input:audio.Audio,options:j.Json)->Result<Output,String> {
    let s=audio.audio(input)?;
    let plan=warp.build(s,options)?;
    let result=if plan.mode=="beats" {beats(s,plan.map)} else {
        if plan.mode=="tones" && !plan.map.neutral {dsp.normalize(tonal.tones(s,plan.map.target,plan.map.pieces,[],false))}
        else {dsp.warp(recording(s),plan.map,plan.mode)}
    };
    let out=checked(result)?;
    let report=d.overlay(plan.report,[v.num("gain",out.gain)]);
    return Ok(Output{value:audio.Audio{..s,samples:out.data},report:report});
}
pub fn warpFrame(source:audio.Audio,options:j.Json)->Result<Output,String> {return warpAudio(source,options);}
