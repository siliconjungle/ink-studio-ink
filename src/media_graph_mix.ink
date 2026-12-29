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
fn segment(out:Buffer<f64>,lane:Lane,from:f64,to:f64,selection:Option<Selection>)->Buffer<f64> {
    if to<=from {return out;}
    var data:Buffer<f64>=out;
    for i in core.indices(v.natural(to-from)) {
        let t=from+f64_from_u32(i);
        let frame=sample(lane,selection,t);
        let dest=v.natural((t+lane.origin)*2f64);
        if dest+1<lane.width {
            data=add(data,dest,frame);
            if lane.dest>0 {data=add(data,dest+lane.dest,frame);}
        } else {
            if dest<lane.width {let x=data.at_or(dest,0f64);data=data.set(dest,x+frame.left);}
        }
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
