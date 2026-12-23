module StudioMusicStreams;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Stereo {left:f64,right:f64,}
pub fn pan(db:f64,position:f64)->Stereo {
    let gain=m.pow(10f64,db/20f64);
    return Stereo{left:gain*sqrt((1f64-position)/2f64),right:gain*sqrt((1f64+position)/2f64)};
}
pub fn ramp(rate:f64)->f64 {return m.max(1f64,n.round(rate*0.004f64));}
pub fn end(start:f64,frames:f64)->f64 {return start+frames;}
pub fn position(frame:f64,phase:f64,size:f64)->f64 {return n.remainder(frame+phase,size);}
record Request {first:f64,stop:f64,}
pub fn requests(first:f64,frames:f64,stop:f64,start:f64,looped:Bool,page:f64)->List<Request> {
    let row=Request{first:floor(first/page),stop:m.min(stop,first+frames)};
    if looped && first+frames>stop {
        return [row,Request{first:floor(start/page),stop:m.min(stop,start+first+frames-stop)}];
    }
    return [row];
}
pub fn active(first:f64,frames:f64,page:f64)->f64 {return if first<frames {floor(first/page)} else {-1f64};}
pub fn indices(first:f64,stop:f64,page:f64,limit:u32)->List<f64> {
    let ids=buffer_fill(limit,0f64).freeze().map_indexed(fn(i)=>fn(x)=>first+f64_from_u32(i));
    return ids.filter(fn(i)=>i*page<stop);
}
record Page {used:f64,selected:Bool,pending:Bool,}
pub fn discard(pages:List<Page>)->u32 {
    var i:u32=0;
    var victim:u32=length(pages);
    var age:f64=0f64;
    for p in pages {
        if !p.selected && !p.pending && (victim==length(pages) || p.used<age) {
            victim=i;
            age=p.used;
        }
        i=i+1;
    }
    return victim;
}
record Read {first:f64,size:f64,}
pub fn read(index:f64,page:f64,frames:f64)->Read {
    let first=index*page;
    return Read{first:first,size:m.min(page,frames-first)};
}
record Cursor {frame:f64,index:f64,left:f64,right:f64,remaining:f64,next:f64,more:Bool,}
pub fn cursor(at:f64,origin:f64,start:f64,frames:f64,looped:Bool,page:f64,channels:f64)->Cursor {
    let local=at-origin;
    let frame=start+local;
    let index=floor(frame/page);
    let offset=frame-trunc(frame/page)*page;
    let remaining=m.min(frames-local,page-offset);
    let more=local+remaining<frames;
    let next=if more {frame+remaining} else {start};
    return Cursor{frame:frame,index:index,left:offset*channels,right:offset*channels+channels-1f64,
        remaining:remaining,next:floor(next/page),more:more || looped};
}
record State {gain:f64,gap:Bool,}
record Output {state:State,left:f64,right:f64,event:u32,}
pub fn step(state:State,c:Cursor,limit:f64,present:Bool,next:Bool,source:Stereo,left:f64,right:f64)->Output {
    if !present {
        return Output{state:State{gain:0f64,gap:true},left:0f64,right:0f64,event:if state.gap {0} else {1}};
    }
    let gain=m.min(limit,state.gain+1f64);
    let connected=c.more && (c.remaining>limit || next);
    let fade=m.min(gain,if connected {limit} else {c.remaining})/limit;
    return Output{state:State{gain:gain,gap:false},left:left*source.left*fade,right:right*source.right*fade,
        event:if state.gap {2} else {0}};
}
pub fn skip(first:f64)->f64 {return if first<0f64 {-first} else {0f64};}
pub fn available(frames:f64,first:f64,size:f64)->f64 {return m.min(frames-first,size);}
record Source {channels:u32,left:f64,right:f64,send:f64,frames:f64,}
record Bus {samples:List<f64>,send:List<f64>,}
pub fn mix(bus:Bus,source:Source,input:List<f64>,gains:List<f64>,start:f64,limit:f64,cue:Bool)->Bus {
    var samples:Buffer<f64>=Buffer.empty();
    var send:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for level in gains {
        let index=i*2;
        let local=i*source.channels;
        let t=start+f64_from_u32(i);
        let fade=if cue {m.min(1f64,m.min((t+1f64)/limit,(source.frames-t)/limit))} else {1f64};
        let gain=level*fade;
        let left=input.at_or(local,0f64)*source.left*gain;
        let right=input.at_or(local+source.channels-1,0f64)*source.right*gain;
        samples=samples.push(bus.samples.at_or(index,0f64)+left).push(bus.samples.at_or(index+1,0f64)+right);
        send=send.push(bus.send.at_or(index,0f64)+left*source.send).push(bus.send.at_or(index+1,0f64)+right*source.send);
        i=i+1;
    }
    return Bus{samples:samples.freeze(),send:send.freeze()};
}
pub fn room(dry:List<f64>,wet:List<f64>)->List<f64> {
    return dry.map_indexed(fn(i)=>fn(x)=>x+wet.at_or(i,0f64));
}
