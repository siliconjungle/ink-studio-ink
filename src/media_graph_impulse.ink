module Studio.MediaGraphImpulse;
import "std:json" as j;
import "portmedia_core.ink" as core;
import "portmedia_session.ink" as session;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "js_math.ink" as m;

// A prepared response is reusable. Input and destination are interleaved
// stereo, regardless of whether the response is mono or stereo.
record Prepared {impulse:String,source:audio.Audio,plan:session.Impulse,tail:u32,cost:f64,}
record Render {samples:List<f64>,report:j.Json,}
pub fn prepareImpulseResponse(impulse:String,pcm:audio.Audio,rate:f64)->Result<Prepared,String> {
    if (pcm.channels!=1 && pcm.channels!=2) || length(pcm.samples)==0 {
        return Err(string_concat("Room response needs a nonempty mono or stereo impulse: ",impulse));
    }
    let sampleRate=f64_from_u32(pcm.sampleRate);
    if rem_or(length(pcm.samples),pcm.channels,1)!=0 || !v.range(sampleRate/rate,1f64/128f64,16f64) {
        return Err("Invalid impulse slice, predelay or resampling ratio");
    }
    let p=session.prepare(f64_from_u32(audio.frames(pcm)),sampleRate,rate);
    if !p.valid {return Err("Convolution impulse exceeds eight seconds or its PCM budget");}
    return Ok(Prepared{impulse:impulse,source:pcm,plan:p,tail:p.tail,cost:p.cost});
}
pub fn block(response:Prepared,input:List<f64>,initial:List<f64>,single:Bool)->Render {
    let p=response.plan;
    let source=response.source;
    let recording=core.Recording{samples:source.samples,channels:source.channels,
        frames:f64_from_u32(audio.frames(source)),rate:f64_from_u32(source.sampleRate)};
    let output=if single {initial.map(fn(x)=>m.fround(x))} else {initial};
    let result=session.convolve(p,recording,input,output,single);
    let report=j.object([v.str("impulse",response.impulse),v.whole("impulseFrames",p.frames),v.whole("predelayFrames",0),
        v.whole("fftSize",p.size),v.whole("partitions",p.partitions)]);
    return Render{samples:result,report:report};
}
