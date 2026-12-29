module Studio.MediaGraphTakeReader;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "media_graph_records.ink" as v;
import "media_graph_audio.ink" as audio;
import "media_graph_takes.ink" as takes;
import "media_graph_warp.ink" as warp;
import "js_math.ink" as m;

// Delay the decay transform until the requested window actually reads it.
// Keep the original prefix to support the reader's full resampling radius.
record Decoded {key:takes.TailKey,reader:audio.Reader,}
record Ready {take:takes.Take,tail:Option<Decoded>,}
record Playback {ready:Ready,cache:List<Decoded>,}
fn shifted(key:takes.TailKey,pcm:audio.Audio)->Result<audio.Audio,String> {
    let channels=pcm.channels;
    let length=(key.to-key.from)*channels;
    let data=pcm.samples.drop(key.from*channels).take(length);
    let source=audio.Audio{..pcm,samples:data};
    let options=j.object([d.member("mode",key.mode),v.whole("targetFrames",key.rendered)]);
    let transformed=warp.warpAudio(source,options)?;
    let samples=transformed.value.samples;
    let count=key.join*channels;
    let start=pcm.samples.drop(key.first*channels).take((key.from-key.first)*channels);
    let original=data.take(count);
    let mixed=samples.take(count).map_indexed(fn(i)=>fn(x)=>blend(original.at_or(i,0f64),x,quot_or(i,channels,0),key.join));
    return Ok(audio.Audio{..pcm,samples:start.concat(mixed).concat(samples.drop(count))});
}
fn blend(a:f64,b:f64,i:u32,join:u32)->f64 {
    let u=0.5f64-0.5f64*m.cos(3.141592653589793f64*f64_from_u32(i)/f64_from_u32(join));
    return a+(b-a)*u;
}
fn prepareTail(t:takes.Take,key:takes.TailKey,to:f64,cache:List<Decoded>)->Result<Playback,String> {
    if key.rendered==key.to-key.from || t.pin+(to-1f64)*t.step<f64_from_u32(key.from) {
        return Ok(Playback{ready:Ready{take:t,tail:None},cache:cache});
    }
    let cached=cache.filter(fn(x)=>x.key==key);
    if length(cached)>0 {
        let prior=cached.at_or(0,Decoded{key:key,reader:t.original});
        return Ok(Playback{ready:Ready{take:t,tail:Some(prior)},cache:cache});
    }
    let pcm=shifted(key,t.original.source)?;
    let decoded=Decoded{key:key,reader:audio.pcmReader(pcm,0,audio.frames(pcm),t.step)};
    return Ok(Playback{ready:Ready{take:t,tail:Some(decoded)},cache:cache.concat([decoded])});
}
pub fn prepare(t:takes.Take,to:f64,cache:List<Decoded>)->Result<Playback,String> {
    return t.tail.fold(fn(x)=>prepareTail(t,x.key,to,cache),fn(u)=>Ok(Playback{ready:Ready{take:t,tail:None},cache:cache}));
}
fn crossfade(head:takes.Slip,original:audio.Stereo,t:f64,pos:f64)->audio.Stereo {
    if t>=head.end {return original;}
    let a=audio.read(head.reader,pos+head.samples);
    let u=m.max(0f64,(t-head.start)/head.join);
    return audio.Stereo{left:a.left+(original.left-a.left)*u,right:a.right+(original.right-a.right)*u};
}
pub fn read(r:Ready,t:f64)->audio.Stereo {
    let source=r.take;
    let pos=source.pin+t*source.step;
    let base=r.tail.fold(fn(x)=>if pos>=f64_from_u32(x.key.from) {audio.read(x.reader,pos-f64_from_u32(x.key.first))}
        else {audio.read(source.original,pos)},fn(u)=>audio.read(source.original,pos));
    let frame=source.slip.fold(fn(x)=>crossfade(x,base,t,pos),fn(u)=>base);
    return audio.Stereo{left:frame.left*source.gain,right:frame.right*source.gain};
}
