module Studio.MediaGraphSpectrumTests;
import "../src/media_graph_audio.ink" as a;
import "../src/media_graph_clock.ink" as c;
import "../src/media_graph_spectrum.ink" as f;
import "../src/js_math.ink" as m;

fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<=1e-10f64;}
fn probe(i:u32)->f64 {
    let n=f64_from_u32(quot_or(i,2,0));
    let right=word_and(i,1)==1;
    return m.sin(6.283185307179586f64*n*choose(right,1024f64,128f64)/8192f64)*choose(right,0.25f64,0.75f64);
}
fn stereo()->a.Audio {
    return a.Audio{sampleRate:8192,channels:2,samples:buffer_fill(6144,0f64).freeze().map_indexed(fn(i)=>fn(v)=>probe(i))};
}
fn config()->f.Settings {
    return f.Settings{size:Some(1024f64),window:"hann",bands:[
        f.Band{name:"low",low:80f64,high:200f64},f.Band{name:"high",low:950f64,high:1100f64}]};
}
fn atRate(hz:f64)->a.Selection {
    return a.Selection{..a.defaults(),timing:c.Options{..c.defaults(),fps:Some(c.rate(hz))}};
}
fn levels(bands:List<f.Peak>,lo:f64,hi:f64)->Bool {
    let empty=f.Peak{name:"",peak:-1f64};
    let low=bands.at_or(0,empty);
    let high=bands.at_or(1,empty);
    return low.name=="low" && high.name=="high" && near(low.peak,lo) && near(high.peak,hi);
}
fn checkScan(scan:f.Scan)->Bool {
    let rows=scan.value.channels;
    let blank=f.Channel{channel:a.mix(),dominantHz:0f64,bands:[]};
    return scan.value.report.timing.frame==1f64 && scan.value.windowFirstSample==1024f64 &&
        scan.spectrum.height==2 && scan.spectrum.channels==1 && length(scan.spectrum.data)==1026 &&
        rows.map(fn(x)=>x.dominantHz)==[128f64,1024f64] &&
        levels(rows.at_or(0,blank).bands,0.75f64,0f64) && levels(rows.at_or(1,blank).bands,0f64,0.25f64) &&
        levels(scan.bands,0.75f64,0.25f64) && near(scan.spectrum.data.at_or(513+128,0f64),0.25f64);
}
fn test_stereo_graph_fft_resolves_independent_bins()->Bool {
    let scan=f.fftFrame(stereo(),atRate(8f64),config(),c.Context{time:0.16f64,take:None});
    let width=scan.fold(fn(x)=>x.spectrum.width,fn(e)=>0);
    return width==513 && scan.fold(fn(x)=>checkScan(x),fn(e)=>false);
}
fn test_stereo_series_shares_frame_and_band_peaks()->Bool {
    let s=stereo();
    let o=atRate(8f64);
    let rows=f.series(s,o,f.Batch{first:1f64,count:Some(1f64),fft:Some(config())});
    let meter=a.analyze(s,o).fold(fn(r)=>r.rms,fn(e)=>0f64);
    return near(meter,sqrt(0.625f64/4f64)) &&
        rows.fold(fn(values)=>length(values)==1 && foldl(values,true,fn(r)=>fn(ok)=>ok &&
            r.value.report.firstSample==1024f64 && near(r.rms,meter) &&
            r.spectral.fold(fn(x)=>levels(x.bands,0.75f64,0.25f64) &&
                x.channels.map(fn(q)=>q.dominantHz)==[128f64,1024f64],fn(u)=>false)),fn(e)=>false);
}
fn dc()->a.Audio {return a.Audio{sampleRate:16,channels:1,samples:buffer_fill(16,0.5f64).freeze()};}
fn test_dc_nyquist_zero_padding_and_out_of_range_bands()->Bool {
    let o=atRate(1f64);
    let settings=f.Settings{window:"rect",size:Some(16f64),bands:[f.Band{name:"dc",low:0f64,high:0.1f64},
        f.Band{name:"hi",low:8f64,high:9f64},f.Band{name:"beyond",low:12f64,high:15f64}]};
    let alternating=dc().samples.map_indexed(fn(i)=>fn(v)=>choose(word_and(i,1)==1,-v,v));
    let hi=f.fft(a.Audio{..dc(),samples:alternating},o,settings);
    let base=f.fft(dc(),o,settings);
    let padded=f.fft(dc(),o,f.defaults());
    return base.fold(fn(s)=>s.bands.map(fn(x)=>x.peak)==[0.5f64,0f64,0f64],fn(e)=>false) &&
        hi.fold(fn(s)=>s.bands.map(fn(x)=>x.peak)==[0f64,0.5f64,0f64],fn(e)=>false) &&
        padded.fold(fn(s)=>s.value.fftSize==32 && s.value.windowFirstSample==-8f64 &&
            s.value.channels.map(fn(x)=>x.dominantHz)==[0.5f64],fn(e)=>false);
}
fn test_reject_invalid_fft_configuration()->Bool {
    let s=dc();
    let o=atRate(1f64);
    let cfg=f.defaults();
    let invalid="Invalid FFT size, window or band count";
    let ranges="FFT bands need increasing frequency ranges";
    let b=f.Band{name:"bad",low:8f64,high:8f64};
    let named=f.Band{..b,name:"constructor",high:9f64};
    return f.fft(s,o,f.Settings{..cfg,size:Some(2000f64)})==Err(invalid) &&
        f.fft(s,o,f.Settings{..cfg,size:Some(15f64)})==Err(invalid) &&
        f.fft(s,o,f.Settings{..cfg,size:Some(65537f64)})==Err(invalid) &&
        f.fft(s,o,f.Settings{..cfg,window:"triangle"})==Err(invalid) &&
        f.fft(s,o,f.Settings{..cfg,bands:[b]})==Err(ranges) && f.fft(s,o,f.Settings{..cfg,bands:[named]})==Err(ranges) &&
        f.fft(a.Audio{..s,channels:17,samples:[]},o,f.Settings{..cfg,size:Some(65536f64)})==Err(invalid);
}
fn continuity(rows:List<f.Row>)->Bool {
    var index:f64=200f64;
    var previous:f64=320320f64;
    var ok:Bool=length(rows)==100;
    for row in rows {
        let info=row.value.report;
        ok=ok && info.firstSample==previous && info.firstSample==floor(index*48000f64*1001f64/30000f64) &&
            row.rms==0f64 && row.spectral==None;
        previous=info.endSample;
        index=index+1f64;
    }
    return ok && previous==480480f64;
}
fn test_series_fractional_frame_partition()->Bool {
    let s=a.Audio{sampleRate:48000,channels:1,samples:[]};
    let o=a.Selection{..a.defaults(),timing:c.Options{..c.defaults(),fps:Some(c.ratio(30000f64,1001f64))}};
    let rows=f.series(s,o,f.Batch{..f.batch(),first:200f64,count:Some(100f64)});
    return rows.fold(fn(values)=>continuity(values),fn(e)=>false);
}
fn test_series_graph_default_duration_and_limits()->Bool {
    let timing=c.Options{..c.defaults(),fps:Some(c.rate(3f64)),origin:Some(0.25f64)};
    let o=a.Selection{..a.defaults(),timing:timing,offset:c.seconds(0.5f64)};
    let result=f.seriesOutput(dc(),o,f.batch());
    let starts=result.fold(fn(r)=>r.value.map(fn(row)=>row.value.report.firstSample),fn(e)=>[]);
    let large=a.Audio{..dc(),sampleRate:768000};
    return starts==[-4f64,1f64,6f64,12f64] &&
        f.series(dc(),o,f.Batch{..f.batch(),count:Some(14401f64)})==Err("Invalid audio analysis range") &&
        f.series(dc(),o,f.Batch{..f.batch(),first:0.5f64})==Err("Invalid audio analysis range") &&
        f.series(large,atRate(0.001f64),f.Batch{..f.batch(),count:Some(1f64)})==Err("Audio series exceeds the transform budget") &&
        f.series(dc(),o,f.Batch{..f.batch(),count:Some(0f64)})==Ok([]);
}
