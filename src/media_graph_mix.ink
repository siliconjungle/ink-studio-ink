module Studio.MediaGraphMix;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "portmedia_editorial.ink" as kernel;
import "media_graph_records.ink" as v;
import "media_graph_editorial.ink" as edit;
import "media_graph_take_reader.ink" as reader;
import "media_graph_audio.ink" as audio;
import "media_graph_assets.ink" as bank;
import "js_math.ink" as m;

// The interleaved main mix and stems share one allocation. Clip order is
// significant for floating point sums, so write both destinations together.
record Window {from:f64,to:f64,tracks:List<String>,width:u32,}
record Lane {choice:reader.Ready,fades:edit.Fades,gain:f64,origin:f64,dest:u32,width:u32,}
record Selection {source:reader.Ready,from:f64,to:f64,fade:f64,equal:Bool,}
record Raw {samples:List<f64>,width:u32,tracks:List<String>,}
record Meter {peak:f64,headroom:f64,}
record Output {value:audio.Audio,stems:List<bank.Asset>,report:j.Json,}

fn ramp(t:f64,left:f64,right:f64,attack:f64,release:f64)->f64 {
    let a=if attack>0f64 {(t-left)/attack} else {1f64};
    let b=if release>0f64 {(right-1f64-t)/release} else {1f64};
    return m.min(1f64,m.min(a,b));
}
fn comp(base:audio.Stereo,pick:Selection,t:f64)->audio.Stereo {
    let alt=reader.read(pick.source,t);
    let u=ramp(t,pick.from,pick.to,pick.fade,pick.fade);
    let a=if pick.equal {m.cos(u*3.141592653589793f64/2f64)} else {1f64-u};
    let b=if pick.equal {m.sin(u*3.141592653589793f64/2f64)} else {u};
    return audio.Stereo{left:base.left*a+alt.left*b,right:base.right*a+alt.right*b};
}
fn sample(lane:Lane,selection:Option<Selection>,t:f64)->audio.Stereo {
    let source=reader.read(lane.choice,t);
    let mixed=selection.fold(fn(pick)=>comp(source,pick,t),fn(u)=>source);
    let fades=lane.fades;
    let take=lane.choice.take;
    let u=ramp(t,take.first,take.last,fades.attack,fades.release);
    let level=lane.gain*(if fades.curve=="equal-power" {m.sin(3.141592653589793f64*0.5f64*u)} else {u});
    return audio.Stereo{left:mixed.left*level,right:mixed.right*level};
}
fn add(out:Buffer<f64>,i:u32,value:audio.Stereo)->Buffer<f64> {
    let left=out.at_or(i,0f64)+value.left;
    let right=out.at_or(i+1,0f64)+value.right;
    return out.set(i,left).set(i+1,right);
}
fn accumulate(data:Buffer<f64>,width:u32,stem:u32,dest:u32,frame:audio.Stereo)->Buffer<f64> {
    if dest+1<width {
        let output=add(data,dest,frame);
        return if stem>0 {add(output,dest+stem,frame)} else {output};
    }
    if dest<width {
        let x=data.at_or(dest,0f64);
        return data.set(dest,x+frame.left);
    }
    return data;
}
fn slice(s:audio.Audio,from:u32,to:u32)->List<f64> {
    return s.samples.drop(from*s.channels).take((to-from)*s.channels);
}
fn nativeSamples(r:reader.Ready,from:f64,to:f64)->List<f64> {
    let source=r.take.original.source;
    let a=v.natural(r.take.pin+from);
    let b=v.natural(r.take.pin+to);
    if r.tail==None {return slice(source,a,b);}
    let decoded=r.tail.fold(fn(x)=>x.reader.source,fn(u)=>source);
    let first=r.tail.fold(fn(x)=>x.key.first,fn(u)=>0);
    let join=r.tail.fold(fn(x)=>x.key.from,fn(u)=>b);
    if b<=join {return slice(source,a,b);}
    if a>=join {return slice(decoded,a-first,b-first);}
    return slice(source,a,join).concat(slice(decoded,join-first,b-first));
}
// At native rate the reader selects exact interleaved samples. Traverse
// that span once, including the already joined attack and decay, instead
// of looking up a complete source and reader for every sample pair.
fn native(out:Buffer<f64>,lane:Lane,from:f64,to:f64)->Buffer<f64> {
    let samples=nativeSamples(lane.choice,from,to);
    let channels=lane.choice.take.original.source.channels;
    let pitch=lane.choice.take.gain;
    let edge=lane.fades;
    let first=lane.choice.take.first;
    let last=lane.choice.take.last;
    var data:Buffer<f64>=out;
    var left:f64=0f64;
    var index:u32=0;
    var t:f64=from;
    var dest:u32=v.natural((from+lane.origin)*2f64);
    for sample in samples {
        if index==0 {left=sample;}
        index=index+1;
        if index==channels {
            let u=ramp(t,first,last,edge.attack,edge.release);
            let level=lane.gain*(if edge.curve=="equal-power" {m.sin(3.141592653589793f64*0.5f64*u)} else {u});
            let frame=audio.Stereo{left:left*pitch*level,right:sample*pitch*level};
            data=accumulate(data,lane.width,lane.dest,dest,frame);
            dest=dest+2;
            index=0;
            t=t+1f64;
        }
    }
    return data;
}
fn segment(out:Buffer<f64>,lane:Lane,from:f64,to:f64,selection:Option<Selection>)->Buffer<f64> {
    if to<=from {return out;}
    if selection==None && lane.choice.take.step==1f64 && lane.choice.take.slip==None {
        return native(out,lane,from,to);
    }
    var data:Buffer<f64>=out;
    for i in core.indices(v.natural(to-from)) {
        let t=from+f64_from_u32(i);
        let frame=sample(lane,selection,t);
        let dest=v.natural((t+lane.origin)*2f64);
        data=accumulate(data,lane.width,lane.dest,dest,frame);
    }
    return data;
}
record Loaded {lane:Lane,from:f64,to:f64,picks:List<Selection>,cache:List<reader.Decoded>,}
fn prepareRanges(lane:Lane,prior:List<reader.Decoded>,ranges:List<edit.Range>,from:f64,to:f64)->Result<Loaded,String> {
    var picks:Buffer<Selection>=Buffer.empty();
    var cache:List<reader.Decoded>=prior;
    var error:String="";
    for r in ranges {
        if error=="" && r.to>from && r.from<to {
            let result=reader.prepare(r.alt,m.min(to,r.to),cache);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            for p in result.fold(fn(x)=>[x],fn(e)=>[]) {
                picks=picks.push(Selection{source:p.ready,from:r.from,to:r.to,fade:r.fade,equal:r.curve=="equal-power"});
                cache=p.cache;
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Loaded{lane:lane,from:from,to:to,picks:picks.freeze(),cache:cache});
}
fn writeRanges(out:Buffer<f64>,loaded:Loaded)->Buffer<f64> {
    var left:f64=loaded.from;
    var data:Buffer<f64>=out;
    for pick in loaded.picks {
        let start=m.max(left,pick.from);
        let end=m.min(loaded.to,pick.to);
        data=segment(data,loaded.lane,left,start,None);
        data=segment(data,loaded.lane,start,end,Some(pick));
        left=end;
    }
    return segment(data,loaded.lane,left,loaded.to,None);
}
fn trackOffset(window:Window,track:String)->u32 {
    var next:u32=window.width;
    var dest:u32=0;
    for name in window.tracks {
        if name==track {dest=next;}
        next=next+window.width;
    }
    return dest;
}
fn clip(cache:List<reader.Decoded>,window:Window,row:edit.Clip)->Result<Loaded,String> {
    let from=m.max(window.from,row.from)-row.pin;
    let to=m.min(window.to,row.to)-row.pin;
    let p=reader.prepare(row.choice,to,cache)?;
    let lane=Lane{choice:p.ready,fades:row.fades,gain:row.gain,origin:row.pin-window.from,
        dest:trackOffset(window,row.track),width:window.width};
    return prepareRanges(lane,p.cache,row.ranges,from,to);
}
pub fn overlaps(row:edit.Clip,from:f64,to:f64)->Bool {return row.placed && row.from<to && row.to>from;}
pub fn write(clips:List<edit.Clip>,window:Window,initial:Buffer<f64>)->Result<List<f64>,String> {
    var data:Buffer<f64>=initial;
    var cache:List<reader.Decoded>=[];
    var error:String="";
    for row in clips {
        if error=="" && window.from<window.to && overlaps(row,window.from,window.to) {
            let result=clip(cache,window,row);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            for value in result.fold(fn(x)=>[x],fn(e)=>[]) {
                cache=value.cache;
                data=writeRanges(data,value);
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(data.freeze());
}
pub fn raw(plan:edit.Plan,frames:f64,stems:Bool,allow:Bool)->Result<Raw,String> {
    if !allow && !foldl(plan.clips,true,fn(row)=>fn(ok)=>ok && row.placed) {
        return Err("Resolve the missing editorial spots or preview with allowUnresolved");
    }
    let tracks=if stems {plan.tracks} else {[]};
    let size=kernel.pcm(frames,f64_from_u32(length(tracks)));
    if size==0f64 {return Err("Editorial render exceeds its PCM budget");}
    if foldl(plan.clips,0f64,fn(row)=>fn(cost)=>cost+row.cost)>240e6f64 {return Err("Editorial render exceeds its resampling budget");}
    let window=Window{from:0f64,to:frames,tracks:tracks,width:v.natural(size)};
    let samples=write(plan.clips,window,buffer_fill(window.width*(1+length(tracks)),0f64))?;
    return Ok(Raw{samples:samples,width:window.width,tracks:tracks});
}
pub fn meter(a:List<f64>,b:List<f64>)->Result<Meter,String> {
    let peak=kernel.peak(b,kernel.peak(a,0f64));
    if !is_finite(peak) {return Err("Editorial resampling produced invalid PCM");}
    return Ok(Meter{peak:peak,headroom:kernel.headroom(peak)});
}
pub fn normalize(samples:List<f64>,factor:f64)->List<f64> {
    return if factor<1f64 {kernel.normalize(samples,factor)} else {samples};
}
pub fn levels(meter:Meter)->List<j.Member> {
    return [v.num("peak",meter.peak),v.num("headroom",meter.headroom)];
}
pub fn stereo(rate:u32,samples:List<f64>)->audio.Audio {
    return audio.Audio{sampleRate:rate,channels:2,samples:samples};
}
fn output(plan:edit.Plan,mix:Raw)->Result<Output,String> {
    let scale=meter(mix.samples,[])?;
    let data=normalize(mix.samples,scale.headroom);
    let stems=mix.tracks.map_indexed(fn(i)=>fn(name)=>bank.Asset{name:name,
        source:stereo(plan.sampleRate,data.drop((i+1)*mix.width).take(mix.width))});
    let value=stereo(plan.sampleRate,data.take(mix.width));
    return Ok(Output{value:value,stems:stems,report:d.overlay(edit.describe(plan),levels(scale))});
}
pub fn render(session:j.Json,assets:List<bank.Asset>,options:j.Json)->Result<Output,String> {
    if !v.only(options,["stems","allowUnresolved"]) || !foldl(d.fields(options),true,fn(x)=>fn(ok)=>ok && v.boolean(x.value)) {
        return Err("Invalid editorial render options");
    }
    let plan=edit.compile(session,assets)?;
    let mix=raw(plan,plan.clock.cut.end,d.get(options,"stems")==j.boolean(true),d.get(options,"allowUnresolved")==j.boolean(true))?;
    return output(plan,mix);
}
pub fn renderEditorial(source:j.Json,assets:List<bank.Asset>,options:j.Json)->Result<Output,String> {
    return render(source,assets,options);
}
