module Studio.MediaGraphAudioTests;
import "../src/media_graph_audio.ink" as a;
import "../src/media_graph_clock.ink" as c;
import "../src/js_math.ink" as m;

fn shot()->a.Audio {
    return a.Audio{sampleRate:8,channels:2,samples:[-0.5f64,0.5f64,-0.75f64,0.75f64,-1f64,1f64]};
}
fn near(x:f64,y:f64)->Bool {return m.abs(x-y)<1e-12f64;}
fn test_normalized_interleaved_audio_and_buffer_validation()->Bool {
    let s=shot();
    let msg="Expected bounded interleaved normalized audio";
    return a.audio(s)==Ok(s) && a.audioBuffer(8f64,2f64,s.samples)==Ok(a.Output{value:s}) &&
        a.audio(a.Audio{..s,samples:[0f64]})==Err(msg) && a.audio(a.Audio{..s,samples:[0f64,m.nan()]})==Err(msg) &&
        a.audio(a.Audio{..s,samples:[-1.1f64,0f64]})==Err(msg) && a.audio(a.Audio{..s,sampleRate:0})==Err(msg) &&
        a.audioBuffer(48000f64,1.5f64,[])==Err(msg) && a.audioBuffer(768001f64,1f64,[])==Err(msg) &&
        a.audioBuffer(768000f64,65f64,[])==Err(msg) &&
        a.audioBuffer(768000f64,64f64,[]).fold(fn(v)=>v.value.channels==64,fn(e)=>false);
}
fn test_frame_padding_and_trim()->Bool {
    let s=shot();
    let o=a.Selection{timing:c.at(1f64,c.rate(2f64)),offset:c.seconds(0.75f64),channel:a.channel(1)};
    let padded=a.audioWindow(s,o,"zero");
    let first=padded.fold(fn(x)=>x.report.firstSample,fn(e)=>99f64);
    let trimmed=a.audioWindow(s,o,"trim");
    let mixed=a.Selection{..a.defaults(),timing:c.at(0f64,c.rate(2f64)),channel:a.mix()};
    let prev=a.Selection{..a.defaults(),timing:c.at(-1f64,c.rate(2f64))};
    let silent=a.analyze(s,prev).fold(fn(x)=>x.rms,fn(e)=>-1f64);
    return first==-2f64 && silent==0f64 &&
        padded.fold(fn(x)=>x.value.samples==[0f64,0f64,0.5f64,0.75f64] && x.report.available==2f64,fn(e)=>false) &&
        trimmed.fold(fn(x)=>x.value.samples==[0.5f64,0.75f64] && x.report.sampleCount==4f64,fn(e)=>false) &&
        a.audioWindow(s,mixed,"zero").fold(fn(x)=>x.value.samples==[0f64,0f64,0f64,0f64],fn(e)=>false) &&
        a.window(s,o,"zero",c.Context{time:5f64,take:None})==padded;
}
fn test_window_layout_offset_and_sample_budget()->Bool {
    let s=shot();
    let o=a.Selection{..a.defaults(),timing:c.at(0f64,c.rate(0.5f64))};
    let big=a.Audio{..s,sampleRate:768000};
    return a.audioWindow(big,o,"zero")==Err("Audio window exceeds the sample budget") &&
        a.audioWindow(big,o,"trim").fold(fn(x)=>x.value==big,fn(e)=>false) &&
        a.audioWindow(s,o,"none")==Err("Audio padding needs zero or trim") &&
        a.audioWindow(s,a.Selection{..o,channel:a.channel(2)},"trim")==Err("Choose all channels, a mix, or a zero-based channel index") &&
        a.audioWindow(s,a.Selection{..o,offset:c.seconds(m.nan())},"zero")==Err("Audio offset must be finite seconds");
}
fn test_graph_frame_energy_includes_padded_silence()->Bool {
    let s=shot();
    let o=a.Selection{..a.defaults(),timing:c.at(0f64,c.rate(2f64))};
    let result=a.analyzeFrame(s,o,c.Context{time:7f64,take:None});
    let zero=a.Stats{channel:a.mix(),rms:0f64,peak:0f64,mean:0f64};
    let left=result.fold(fn(x)=>x.value.channels.at_or(0,zero),fn(e)=>zero);
    let right=result.fold(fn(x)=>x.value.channels.at_or(1,zero),fn(e)=>zero);
    let rms=result.fold(fn(x)=>x.rms,fn(e)=>0f64);
    let sub=a.Selection{..o,timing:c.at(0f64,c.rate(1000f64))};
    return result==a.analyze(s,o) && near(rms,0.673145600891813f64) && near(left.rms,rms) &&
        right.mean==0.5625f64 && left.mean==-0.5625f64 && right.peak==1f64 &&
        a.analyze(s,sub).fold(fn(x)=>x.rms==0f64 && x.value.report.sampleCount==0f64,fn(e)=>false);
}
fn test_pcm_exact_reads_downsampling_and_isolated_region()->Bool {
    let clip=a.Audio{sampleRate:8,channels:1,samples:[1f64,0f64,-0.5f64,1f64]};
    let mono=a.pcmReader(clip,1,3,1f64);
    let down=a.pcmReader(shot(),0,3,2f64);
    let half=a.read(mono,1.5f64);
    let outside=a.read(mono,-1f64);
    let stereo=a.read(down,0.5f64);
    return mono.cost==2f64 && down.cost==72f64 && near(half.left,-0.25f64) && half.left==half.right &&
        a.read(mono,0f64)==a.Stereo{left:1f64,right:1f64} && outside.left==0f64 && outside.right==0f64 &&
        near(stereo.left,-0.6864628090870001f64) && near(stereo.right,0.6864628090870001f64) &&
        near(a.read(down,2.75f64).right,1.0534541767747083f64);
}
