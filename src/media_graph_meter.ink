module Studio.MediaGraphMeter;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "portmedia_raised.ink" as raised;
import "media_graph_records.ink" as v;
import "media_graph_fft.ink" as fft;
import "media_graph_audio.ink" as audio;
import "js_math.ink" as m;

record Tap {p1:f64,p2:f64,p3:f64,p4:f64,p5:f64,p6:f64,p7:f64,}
record Meter {value:j.Json,}
fn weight(w:List<List<f64>>,phase:u32,tap:u32)->f64 {return w.at_or(phase,[]).at_or(tap,0f64);}
fn coefficients()->List<Tap> {
    let w=core.phases();
    return core.indices(32).map(fn(i)=>Tap{p1:weight(w,0,i),p2:weight(w,1,i),p3:weight(w,2,i),
        p4:weight(w,3,i),p5:weight(w,4,i),p6:weight(w,5,i),p7:weight(w,6,i)});
}
fn accumulate(s:Tap,t:Tap,x:f64)->Tap {
    return Tap{p1:s.p1+t.p1*x,p2:s.p2+t.p2*x,p3:s.p3+t.p3*x,p4:s.p4+t.p4*x,
        p5:s.p5+t.p5*x,p6:s.p6+t.p6*x,p7:s.p7+t.p7*x};
}
// A separate zero extension belongs to each metered segment. Slide the same
// 32-tap window over each channel, accumulating all seven fractional phases in
// the original tap order. The exact sample locations are covered by 'maximum'.
fn truePeak(samples:List<f64>,channels:u32,maximum:f64)->f64 {
    if maximum==0f64 {return 0f64;}
    let taps=coefficients();
    let zeros=buffer_fill(31*channels,0f64).freeze();
    let data=fft.scratch(zeros.concat(samples).concat(zeros));
    var best:f64=maximum;
    for start in core.indices(length(samples)+31*channels) {
        var pos:u32=start;
        var sums:Tap=Tap{p1:0f64,p2:0f64,p3:0f64,p4:0f64,p5:0f64,p6:0f64,p7:0f64};
        for tap in taps {
            sums=accumulate(sums,tap,data.at_or(pos,0f64));
            pos=pos+channels;
        }
        for value in [sums.p1,sums.p2,sums.p3,sums.p4,sums.p5,sums.p6,sums.p7] {
            if value>best {best=value;}
            if -value>best {best= -value;}
        }
    }
    return best;
}
fn raw(value:f64)->j.Json {
    return if value==0f64 {j.null()} else {v.number(core.decibels(value))};
}
pub fn peaks(input:audio.Audio)->Result<j.Json,String> {
    let n=length(input.samples);
    if n==0 || n>32000000 || input.channels<1 || input.channels>64 ||
        input.sampleRate<1 || input.sampleRate>768000 || rem_or(n,input.channels,1)!=0 {
        return Err("Peak measurement needs bounded interleaved PCM");
    }
    let stats=core.sample_peak(input.samples,core.SamplePeak{maximum:0f64,overs:0,valid:true});
    if !stats.valid {return Err("Peak measurement needs finite float-range samples");}
    let peak=truePeak(input.samples,input.channels,stats.maximum);
    return Ok(j.object([v.whole("oversample",8),d.member("samplePeakDbFS",raw(stats.maximum)),
        d.member("truePeakDbTP",raw(peak)),v.whole("sampleOvers",stats.overs)]));
}
fn pcm(input:audio.Audio)->Result<audio.Audio,String> {
    let source=audio.audio(input)?;
    if source.channels>2 || source.sampleRate<8000 || source.sampleRate>96000 {
        return Err("Monitoring needs mono or stereo PCM at 8000 to 96000 Hz");
    }
    return Ok(source);
}
fn levels(samples:List<f64>,channels:u32)->core.StereoLevels {
    var sum:core.Powers=core.Powers{left:0f64,right:0f64,product:0f64,mono:0f64,peak:0f64};
    var left:f64=0f64;
    var first:Bool=true;
    for x in samples {
        if first {left=x;}
        if !first || channels==1 {sum=core.balance(sum,left,x);}
        first=channels==1 || !first;
    }
    return core.stereo(sum,f64_from_u32(quot_or(length(samples),channels,0)));
}
// K-weighting runs continuously. The final incomplete hop contributes to a
// short recording, but is excluded once a full 400 ms block is available.
fn integrated(samples:List<f64>,channels:u32,rate:u32)->f64 {
    let hop=quot_or(rate+5,10,1);
    let step=hop*channels;
    let filters=raised.kfilters(f64_from_u32(rate));
    let start=core.start_hop();
    var left:core.Cascade=start.left;
    var right:core.Cascade=start.right;
    var energy:f64=0f64;
    var count:u32=0;
    var hops:Buffer<f64>=Buffer.empty();
    for x in samples {
        let second=channels==2 && word_and(count,1)==1;
        let out=core.weighted(x,filters,if second {right} else {left});
        if second {right=out.state;} else {left=out.state;}
        energy=energy+out.value*out.value;
        count=count+1;
        if count==step {
            hops=hops.push(energy);
            count=0;
            energy=0f64;
        }
    }
    let frames=f64_from_u32(quot_or(length(samples),channels,0));
    return core.loudness(hops.freeze(),energy,frames,f64_from_u32(hop));
}
fn round(x:f64)->f64 {return core.decimal(x,100000f64);}
fn rounded(x:f64)->j.Json {return if is_nan(x) {j.null()} else {v.number(round(x))};}
fn level(value:f64)->j.Json {return if value==0f64 {j.null()} else {rounded(core.decibels(value))};}
fn relative(x:f64,y:f64)->j.Json {return if y>0f64 {level(x/y)} else {j.null()};}
fn measure(s:audio.Audio,first:u32,end:u32)->j.Json {
    let n=end-first;
    let samples=if first==0 && end==audio.frames(s) {s.samples} else {s.samples.drop(first*s.channels).take(n*s.channels)};
    let stats=levels(samples,s.channels);
    let peak=truePeak(samples,s.channels,stats.peak);
    let lufs=integrated(samples,s.channels,s.sampleRate);
    return j.object([v.whole("sampleRate",s.sampleRate),v.whole("channels",s.channels),v.whole("firstSample",first),
        v.whole("endSample",end),v.whole("frames",n),d.member("samplePeakDbFS",level(stats.peak)),
        d.member("truePeakDbTP",level(peak)),d.member("rmsDbFS",level(stats.rms)),
        d.member("crestDb",relative(stats.peak,stats.rms)),d.member("integratedLufs",rounded(lufs)),
        d.member("correlation",rounded(stats.correlation)),d.member("monoLossDb",relative(stats.folded,stats.rms)),
        v.flag("monoSilent",stats.folded==0f64),v.whole("oversample",8)]);
}
pub fn meter(input:audio.Audio,settings:j.Json)->Result<j.Json,String> {
    let source=pcm(input)?;
    if !v.only(settings,["firstSample","endSample"]) {return Err("Invalid mixer meter window");}
    let frames=f64_from_u32(audio.frames(source));
    let first=v.read(settings,"firstSample",0f64);
    let end=v.read(settings,"endSample",frames);
    if !v.integer(first,0f64,frames) || !v.integer(end,first,frames) {return Err("Mixer meter window is outside the source");}
    return Ok(measure(source,v.natural(first),v.natural(end)));
}
pub fn meterMix(source:audio.Audio,options:j.Json)->Result<Meter,String> {
    let value=meter(source,options)?;
    return Ok(Meter{value:value});
}
