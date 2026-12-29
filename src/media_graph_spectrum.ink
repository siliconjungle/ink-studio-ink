module Studio.MediaGraphSpectrum;
import "media_graph_audio.ink" as audio;
import "media_graph_clock.ink" as clock;
import "portmedia_core.ink" as kernel;
import "media_graph_fft.ink" as axis;
import "js_math.ink" as m;

// A named range is half-open except that a high edge at Nyquist includes
// the last bin. Keep the original name order on both sets of output ports.
record Band {name:String,low:f64,high:f64,}
record Settings {size:Option<f64>,window:String,bands:List<Band>,}
record Range {name:String,lo:u32,hi:u32,}
record Plan {transform:kernel.Plan,window:String,ranges:List<Range>,binHz:f64,}
record Peak {name:String,peak:f64,}
record Channel {channel:audio.Channel,dominantHz:f64,bands:List<Peak>,}
record Features {
    report:clock.Span,fftSize:u32,windowFirstSample:f64,binHz:f64,window:String,channels:List<Channel>,
}
record Raster {width:u32,height:u32,channels:u32,data:List<f64>,}
record Scan {value:Features,spectrum:Raster,bands:List<Peak>,}

pub fn defaults()->Settings {return Settings{size:None,window:"hann",bands:[]};}
fn valid(b:Band,all:List<Band>)->Bool {
    return clock.id(b.name) && b.low>=0f64 && b.low<=384000f64 && b.high>b.low && b.high<=768000f64 &&
        length(all.filter(fn(x)=>x.name==b.name))==1;
}
fn bounds(b:Band,hz:f64,size:f64)->Range {
    let limits=kernel.limits(b.low,b.high,hz,size);
    // A band may start above Nyquist, even past the integer index range.
    let stop=limits.at_or(1,0f64);
    return Range{name:b.name,lo:audio.index(m.min(limits.at_or(0,0f64),stop)),hi:audio.index(stop)};
}
fn setup(hz:f64,s:Settings,count:f64,channels:u32)->Result<Plan,String> {
    let size=s.size.fold(fn(x)=>x,fn(u)=>kernel.fft_size(count));
    let n=audio.index(size);
    let w=s.window;
    if !(size>=16f64 && size<=65536f64 && floor(size)==size) || word_and(n,n-1)!=0 ||
        n*channels>1048576 || length(s.bands)>64 || !(w=="rect" || w=="hann" || w=="hamming" || w=="blackman") {
        return Err("Invalid FFT size, window or band count");
    }
    if !foldl(s.bands,true,fn(b)=>fn(ok)=>ok && valid(b,s.bands)) {
        return Err("FFT bands need increasing frequency ranges");
    }
    return Ok(Plan{transform:kernel.plan(n,w),window:w,ranges:s.bands.map(fn(b)=>bounds(b,hz,size)),binHz:hz/size});
}
pub fn peak(data:List<f64>,range:Range)->Peak {
    return Peak{name:range.name,peak:kernel.band(data.drop(range.lo).take(range.hi-range.lo))};
}
fn combined(channelRows:List<Channel>,index:u32,name:String)->Peak {
    let none=Peak{name:name,peak:0f64};
    return Peak{name:name,peak:kernel.band(channelRows.map(fn(row)=>row.bands.at_or(index,none).peak))};
}
fn measure(s:audio.Audio,info:clock.Span,channels:List<audio.Channel>,p:Plan)->Scan {
    let n=p.transform.n;
    let begin=kernel.center(info.firstSample,info.sampleCount,f64_from_u32(n));
    var data:Buffer<f64>=Buffer.empty();
    var rows:Buffer<Channel>=Buffer.empty();
    for c in channels {
        let bins=axis.spectrum(audio.select(s,begin,n,c),p.transform,false);
        for bin in bins {data=data.push(bin);}
        rows=rows.push(Channel{channel:c,dominantHz:kernel.dominant(bins,p.binHz),bands:p.ranges.map(fn(b)=>peak(bins,b))});
    }
    let results=rows.freeze();
    let features=Features{report:info,fftSize:n,windowFirstSample:begin,binHz:p.binHz,window:p.window,channels:results};
    let raster=Raster{width:wrapping_shr(n,1)+1,height:length(channels),channels:1,data:data.freeze()};
    let peaks=p.ranges.map_indexed(fn(i)=>fn(b)=>combined(results,i,b.name));
    return Scan{value:features,spectrum:raster,bands:peaks};
}
pub fn fft(input:audio.Audio,o:audio.Selection,settings:Settings)->Result<Scan,String> {
    let s=audio.audio(input)?;
    let info=audio.span(s,o)?;
    let channels=audio.layout(s,o.channel)?;
    let plan=setup(f64_from_u32(s.sampleRate),settings,info.sampleCount,length(channels))?;
    return Ok(measure(s,info,channels,plan));
}
pub fn fftFrame(input:audio.Audio,o:audio.Selection,settings:Settings,ctx:clock.Context)->Result<Scan,String> {
    return fft(input,audio.Selection{..o,timing:clock.mediaTime(o.timing,ctx)},settings);
}

record Batch {first:f64,count:Option<f64>,fft:Option<Settings>,}
record Spectral {bands:List<Peak>,channels:List<Channel>,}
record Row {value:audio.Features,rms:f64,peak:f64,spectral:Option<Spectral>,}
record Output {value:List<Row>,}
pub fn batch()->Batch {return Batch{first:0f64,count:None,fft:None};}
fn planFor(hz:f64,settings:Option<Settings>,count:f64,channels:u32)->Result<Option<Plan>,String> {
    if settings==None {return Ok(None);}
    let config=settings.fold(fn(x)=>x,fn(u)=>defaults());
    let p=setup(hz,config,count,channels)?;
    return Ok(Some(p));
}
fn spectral(s:audio.Audio,info:clock.Span,channels:List<audio.Channel>,plan:Plan)->Spectral {
    let scan=measure(s,info,channels,plan);
    return Spectral{channels:scan.value.channels,bands:scan.bands};
}
fn makeRow(s:audio.Audio,settings:audio.Selection,channels:List<audio.Channel>,
          plan:Option<Plan>,frame:f64)->Result<Row,String> {
    let local=clock.Options{..settings.timing,frame:Some(frame),time:Some(0f64)};
    let info=audio.span(s,audio.Selection{..settings,timing:local})?;
    let values=audio.features(s,info,channels);
    let scan:Option<Spectral>=plan.fold(fn(p)=>Some(spectral(s,info,channels,p)),fn(u)=>None);
    return Ok(Row{value:values.value,rms:values.rms,peak:values.peak,spectral:scan});
}
pub fn series(input:audio.Audio,o:audio.Selection,b:Batch)->Result<List<Row>,String> {
    let s=audio.audio(input)?;
    let frame=clock.clock(clock.Options{..o.timing,time:Some(0f64)})?;
    let channels=audio.layout(s,o.channel)?;
    let hz=f64_from_u32(s.sampleRate);
    let duration=f64_from_u32(audio.frames(s))/hz;
    let count=b.count.fold(fn(v)=>v,fn(u)=>kernel.frames(duration+o.offset.seconds,clock.origin(o.timing),frame.fps,b.first));
    if !(b.first>=-1e8f64 && b.first<=1e8f64 && floor(b.first)==b.first &&
        count>=0f64 && count<=14400f64 && floor(count)==count) {
        return Err("Invalid audio analysis range");
    }
    let sampleCount=ceil(hz/frame.fps);
    let plan=planFor(hz,b.fft,sampleCount,length(channels))?;
    let size=plan.fold(fn(p)=>f64_from_u32(p.transform.n),fn(u)=>1f64);
    if count*f64_from_u32(length(channels))*(sampleCount+size*m.log2(size))>120e6f64 {
        return Err("Audio series exceeds the transform budget");
    }
    return collect(s,o,channels,plan,b.first,audio.index(count));
}
fn collect(s:audio.Audio,o:audio.Selection,channels:List<audio.Channel>,plan:Option<Plan>,
           first:f64,count:u32)->Result<List<Row>,String> {
    var rows:Buffer<Row>=Buffer.empty();
    var error:String="";
    for i in kernel.indices(count) {
        if error=="" {
            let row=makeRow(s,o,channels,plan,first+f64_from_u32(i));
            error=row.fold(fn(x)=>"",fn(e)=>e);
            for value in row.fold(fn(x)=>[x],fn(e)=>[]) {rows=rows.push(value);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(rows.freeze());
}
pub fn seriesOutput(s:audio.Audio,o:audio.Selection,b:Batch)->Result<Output,String> {
    let rows=series(s,o,b)?;
    return Ok(Output{value:rows});
}
