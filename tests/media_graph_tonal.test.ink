module Studio.MediaGraphTonalTests;
import "../src/media_graph_tonal.ink" as tonal;
import "../src/media_graph_audio.ink" as audio;
import "../src/portmedia_core.ink" as core;
import "../src/portmedia_spectral.ink" as dsp;
import "../src/js_math.ink" as m;

fn signal(i:u32)->f64 {
    let t=f64_from_u32(quot_or(i,2,0));
    return if word_and(i,1)==0 {0.125f64*m.sin(t*0.72f64)} else {0.375f64*m.cos(t*0.36f64)};
}
fn test_stereo_phase_reference_and_piece_change_match_scalar_fft()->Bool {
    let data=buffer_fill(192,0f64).freeze().map_indexed(fn(i)=>fn(x)=>signal(i));
    let s=audio.Audio{sampleRate:4000,channels:2,samples:data};
    let r=core.Recording{samples:data,rate:4000f64,frames:96f64,channels:2};
    let pieces=[dsp.Piece{from:0f64,to:32f64,start:0f64,end:64f64,rate:0.5f64},
        dsp.Piece{from:32f64,to:96f64,start:64f64,end:96f64,rate:2f64}];
    let scratch=buffer_fill(192,0f64).set(60,0.25f64).freeze();
    let fast=tonal.tones(s,96f64,pieces,scratch,false);
    let scalar=dsp.tones(r,96f64,pieces,scratch,false);
    return dsp.reference(r)==1 && length(fast.data)==192 && fast==scalar;
}
