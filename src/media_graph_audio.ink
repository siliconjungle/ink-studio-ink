module Studio.MediaGraphAudio;
import "media_graph_clock.ink" as clock;
import "portmedia_core.ink" as kernel;
import "js_math.ink" as m;

// The rate is in sample frames per second. Every selection and crop uses
// frames until the actual read from the interleaved port.
record Audio {sampleRate:u32,channels:u32,samples:List<f64>,}
record Channel {mode:String,index:u32,}
record Selection {timing:clock.Options,offset:clock.Position,channel:Channel,}
record Window {value:Audio,report:clock.Span,}
record Stats {channel:Channel,rms:f64,peak:f64,mean:f64,}
record Features {report:clock.Span,channels:List<Stats>,}
record Analysis {value:Features,rms:f64,peak:f64,}
record Output {value:Audio,}

pub fn defaults()->Selection {
    return Selection{timing:clock.defaults(),offset:clock.seconds(0f64),channel:Channel{mode:"all",index:0}};
}
pub fn mix()->Channel {return Channel{mode:"mix",index:0};}
pub fn channel(index:u32)->Channel {return Channel{mode:"index",index:index};}
pub fn audio(input:Audio)->Result<Audio,String> {
    if !kernel.valid_audio(f64_from_u32(input.sampleRate),f64_from_u32(input.channels),f64_from_u32(length(input.samples))) ||
        rem_or(length(input.samples),input.channels,1)!=0 || !kernel.normalized(input.samples) {
        return Err("Expected bounded interleaved normalized audio");
    }
    return Ok(input);
}
pub fn audioBuffer(rate:f64,channels:f64,samples:List<f64>)->Result<Output,String> {
    if !kernel.valid_audio(rate,channels,f64_from_u32(length(samples))) {return Err("Expected bounded interleaved normalized audio");}
    let value=audio(Audio{sampleRate:index(rate),channels:index(channels),samples:samples})?;
    return Ok(Output{value:value});
}
fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(v)=>v,fn(e)=>0);}
pub fn frames(s:Audio)->u32 {return quot_or(length(s.samples),s.channels,0);}
pub fn layout(s:Audio,c:Channel)->Result<List<Channel>,String> {
    if c.mode=="all" {return Ok(kernel.indices(s.channels).map(fn(i)=>channel(i)));}
    if c.mode=="mix" || (c.mode=="index" && c.index<s.channels) {return Ok([c]);}
    return Err("Choose all channels, a mix, or a zero-based channel index");
}
fn slot(s:Audio,c:Channel)->u32 {return choose(c.mode=="mix",s.channels,c.index);}
pub fn sample(s:Audio,frame:f64,c:Channel)->f64 {
    if frame<0f64 || frame>=f64_from_u32(frames(s)) {return 0f64;}
    return kernel.read(s.samples,s.channels,index(frame),slot(s,c));
}
// Restrict the source once per window. In particular the per-bin loop
// must not index an entire long recording for each FFT input sample.
fn crop(s:Audio,first:f64,count:u32,all:Bool,c:Channel)->List<f64> {
    let width=choose(all,s.channels,1);
    let before=index(m.min(f64_from_u32(count),m.max(0f64,-first)));
    let start=index(m.min(f64_from_u32(frames(s)),m.max(0f64,first)));
    let available=index(m.min(f64_from_u32(count-before),f64_from_u32(frames(s)-start)));
    let source=s.samples.drop(start*s.channels).take(available*s.channels);
    let data=if all || s.channels==1 {source} else {kernel.extract(source,s.channels,available,slot(s,c))};
    let after=count-before-available;
    if before==0 && after==0 {return data;}
    return buffer_fill(before*width,0f64).freeze().concat(data).concat(buffer_fill(after*width,0f64).freeze());
}
pub fn select(s:Audio,first:f64,count:u32,c:Channel)->List<f64> {
    return crop(s,first,count,false,c);
}
pub fn span(s:Audio,o:Selection)->Result<clock.Span,String> {
    return clock.span(o.timing,o.offset,s.sampleRate,frames(s));
}
pub fn audioWindow(input:Audio,o:Selection,padding:String)->Result<Window,String> {
    let s=audio(input)?;
    let channels=layout(s,o.channel)?;
    let info=span(s,o)?;
    if padding!="zero" && padding!="trim" {return Err("Audio padding needs zero or trim");}
    let trim=padding=="trim";
    let first=if trim {m.max(0f64,info.firstSample)} else {info.firstSample};
    let count=choose(trim,info.available,info.sampleCount);
    let width=length(channels);
    if count*f64_from_u32(width)>2400000f64 {return Err("Audio window exceeds the sample budget");}
    let data=crop(s,first,index(count),o.channel.mode=="all",o.channel);
    return Ok(Window{value:Audio{sampleRate:s.sampleRate,channels:width,samples:data},report:info});
}
pub fn window(input:Audio,o:Selection,padding:String,context:clock.Context)->Result<Window,String> {
    return audioWindow(input,Selection{..o,timing:clock.mediaTime(o.timing,context)},padding);
}
fn features(s:Audio,info:clock.Span,channels:List<Channel>)->Analysis {
    // Unavailable samples contribute silence even for trim requests.
    let first=if info.available>0f64 {index(m.max(0f64,info.firstSample))} else {0};
    let count=index(info.available);
    let cropped=s.samples.drop(first*s.channels).take(count*s.channels);
    let zero=kernel.Energy{sum:0f64,power:0f64,peak:0f64};
    let levels=channels.map(fn(c)=>kernel.stats(kernel.accumulate(cropped,s.channels,count,slot(s,c),zero),info.sampleCount));
    let total=kernel.level(levels,info.sampleCount*f64_from_u32(length(channels)));
    let stats=levels.map_indexed(fn(i)=>fn(x)=>Stats{channel:channels.at_or(i,mix()),rms:x.rms,peak:x.peak,mean:x.mean});
    return Analysis{value:Features{report:info,channels:stats},rms:total.rms,peak:total.peak};
}
pub fn analyze(input:Audio,o:Selection)->Result<Analysis,String> {
    let s=audio(input)?;
    let info=span(s,o)?;
    let channels=layout(s,o.channel)?;
    return Ok(features(s,info,channels));
}
pub fn analyzeFrame(input:Audio,o:Selection,context:clock.Context)->Result<Analysis,String> {
    return analyze(input,Selection{..o,timing:clock.mediaTime(o.timing,context)});
}

// par-audio-pcm-reader supplies a costed mono/stereo reader. Only sinc
// taps are clipped to the source region. The exact integer fast path
// addresses the original sample array and zero-fills beyond its ends.
record Reader {source:Audio,first:u32,end:u32,filter:kernel.Filter,cost:f64,}
record Stereo {left:f64,right:f64,}
pub fn pcmReader(source:Audio,first:u32,end:u32,step:f64)->Reader {
    let filter=kernel.filter(step);
    return Reader{source:source,first:first,end:end,filter:filter,cost:filter.cost};
}
pub fn read(reader:Reader,pos:f64)->Stereo {
    let s=reader.source;
    let f=reader.filter;
    let base=floor(pos);
    if f.cutoff==1f64 && base==pos {
        let l=sample(s,pos,channel(0));
        return Stereo{left:l,right:if s.channels==1 {l} else {sample(s,pos,channel(1))}};
    }
    let first=m.max(f64_from_u32(reader.first),base-f.radius+1f64);
    let end=m.min(f64_from_u32(reader.end),base+f.radius+1f64);
    if end<=first || end>f64_from_u32(frames(s)) {return Stereo{left:m.nan(),right:m.nan()};}
    let count=index(end-first);
    let left=select(s,first,count,channel(0));
    let right=if s.channels==1 {left} else {select(s,first,count,channel(1))};
    let pair=kernel.resample(left,right,first,pos,f);
    return Stereo{left:pair.at_or(0,0f64),right:pair.at_or(1,0f64)};
}
