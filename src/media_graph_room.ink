module Studio.MediaGraphRoom;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "portmedia_post.ink" as post;
import "media_graph_audio.ink" as audio;
import "media_graph_records.ink" as v;
import "js_math.ink" as m;

record Analysis {rate:u32,channels:u32,frames:u32,bands:List<post.Bands>,power:post.Spectrum,}
record Settings {frames:f64,fade:f64,bandLimit:f64,levelLimit:f64,seed:f64,}
record Output {value:audio.Audio,report:j.Json,}
// DC removal is per channel. The three power totals accumulate across all
// channels in source order and determine one set of gains for the stereo pair.
fn channel(data:List<f64>,c:u32,stride:u32)->List<f64> {
    if stride==1 {return data;}
    var out:Buffer<f64>=Buffer.empty();
    var slot:u32=0;
    for x in data {
        if slot==c {out=out.push(x);}
        slot=word_xor(slot,1);
    }
    return out.freeze();
}
fn analyze(input:audio.Audio,selection:j.Json,keep:Bool)->Result<Analysis,String> {
    let s=audio.audio(input)?;
    let from=v.value(selection,"fromSample");
    let to=v.value(selection,"toSample");
    let frames=f64_from_u32(audio.frames(s));
    let rate=f64_from_u32(s.sampleRate);
    if s.channels>2 || !v.integer(rate,8000f64,96000f64) || !v.only(selection,["fromSample","toSample"]) ||
        !v.integer(from,0f64,frames-1f64) || !v.integer(to,from+128f64,frames) || to-from>rate*20f64 {
        return Err("Choose a 128-sample to 20-second quiet room-tone range");
    }
    let size=v.natural(to-from);
    let data=s.samples.drop(v.natural(from)*s.channels).take(size*s.channels);
    var state:post.State=post.State{low:0f64,wide:0f64,bass:0f64,mid:0f64,high:0f64,total:0f64};
    var bands:Buffer<post.Bands>=Buffer.empty();
    for c in core.indices(s.channels) {
        let samples=channel(data,c,s.channels);
        let mean=post.average(samples,to-from,0f64);
        let row=post.bands(samples,rate,mean,state,true,keep);
        state=row.state;
        if keep {bands=bands.push(row);}
    }
    let power=post.powers(state,f64_from_u32(length(data)));
    return Ok(Analysis{rate:s.sampleRate,channels:s.channels,frames:size,bands:bands.freeze(),power:power});
}
fn settings(options:j.Json,base:Analysis,target:Analysis)->Result<Settings,String> {
    let length=f64_from_u32(base.frames);
    let rate=f64_from_u32(base.rate);
    let frames=v.value(options,"frames");
    let fade=v.read(options,"crossfadeSamples",post.overlap(rate,length));
    let band=v.read(options,"maxBandDb",9f64);
    let level=v.read(options,"maxLevelDb",18f64);
    let seed=v.read(options,"seed",0f64);
    if !v.integer(frames,1f64,m.min(rate*120f64,8e6f64/f64_from_u32(base.channels))) ||
        !v.integer(fade,8f64,floor(length/3f64)) || !v.range(band,0f64,24f64) || !v.range(level,0f64,36f64) ||
        !v.integer(seed,0f64,4294967295f64) || base.power.all<1e-12f64 || target.power.all<1e-12f64 {
        return Err("Invalid room length, match limits, or silent reference");
    }
    return Ok(Settings{frames:frames,fade:fade,bandLimit:band,levelLimit:level,seed:seed});
}
fn interleave(data:Buffer<f64>,samples:List<f64>,first:u32,stride:u32)->Buffer<f64> {
    var out:Buffer<f64>=data;
    var slot:u32=first;
    for x in samples {out=out.set(slot,x);slot=slot+stride;}
    return out;
}
fn template(base:Analysis,gains:List<f64>)->post.Chunk {
    var data:Buffer<f64>=buffer_fill(base.frames*base.channels,0f64);
    var c:u32=0;
    for row in base.bands {
        let chunk=post.template(row.low,row.mid,row.high,gains,0f64);
        data=interleave(data,chunk.samples,c,base.channels);
        c=c+1;
    }
    let samples=data.freeze();
    let energy=foldl(samples,0f64,fn(x)=>fn(sum)=>sum+x*x);
    return post.Chunk{samples:samples,power:energy,peak:0f64};
}
// A rotated loop uses the original tail after each wrap. Pass the current
// energy and peak into every join so the makeup stage sees the entire print.
fn stretch(data:List<f64>,shape:post.Shape,channels:f64,control:Settings)->post.Chunk {
    var samples:Buffer<f64>=Buffer.empty();
    var power:f64=0f64;
    var peak:f64=0f64;
    for piece in post.pieces(0f64,control.frames,shape,channels) {
        let count=v.natural(piece.stop-piece.offset);
        let head=data.drop(v.natural(piece.offset)).take(count);
        let tail=data.drop(v.natural(piece.tail+piece.offset)).take(count);
        let chunk=post.join(head,tail,piece.start,channels,control.fade,power,peak);
        power=chunk.power;
        peak=chunk.peak;
        let values=chunk.samples;
        for x in values {samples=samples.push(x);}
    }
    return post.Chunk{samples:samples.freeze(),power:power,peak:peak};
}
fn render(base:Analysis,target:Analysis,options:j.Json,control:Settings)->Output {
    let shape=post.shape(base.power,target.power,control.bandLimit,f64_from_u32(base.frames),control.fade,control.seed);
    let shaped=template(base,shape.gains);
    let output=stretch(shaped.samples,shape,f64_from_u32(base.channels),control);
    let achieved=output.power/f64_from_u32(length(output.samples));
    let levels=post.levels(base.power.all,target.power.all,achieved,output.peak,control.levelLimit,shaped.power/f64_from_u32(length(shaped.samples)));
    let value=audio.Audio{sampleRate:base.rate,channels:base.channels,samples:post.scale(output.samples,levels.gain)};
    let report=j.object([v.num("frames",control.frames),v.whole("sampleRate",base.rate),v.whole("channels",base.channels),v.num("seed",control.seed),
        v.num("crossfadeSamples",control.fade),d.member("donor",d.get(options,"donor")),d.member("reference",d.get(options,"reference")),
        v.entries("crossoversHz",[j.number("180"),j.number("1800")]),v.entries("bandGainDb",shape.offsets.map(fn(x)=>v.number(x))),
        v.num("makeupDb",levels.makeupDb),v.num("donorDbFS",levels.donorDbFS),v.num("referenceDbFS",levels.referenceDbFS),
        v.num("outputDbFS",levels.outputDbFS),v.num("shapedDbFS",levels.shapedDbFS)]);
    return Output{value:value,report:report};
}
pub fn matchRoom(donor:audio.Audio,reference:audio.Audio,options:j.Json)->Result<Output,String> {
    if !v.only(options,["donor","reference","frames","crossfadeSamples","maxBandDb","maxLevelDb","seed"]) {
        return Err("Room match needs bounded donor and reference ranges");
    }
    let base=analyze(donor,d.get(options,"donor"),true)?;
    let target=analyze(reference,d.get(options,"reference"),false)?;
    let config=settings(options,base,target)?;
    return Ok(render(base,target,options,config));
}
