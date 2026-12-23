module StudioMediaPost;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
pub fn valid_audio(rate:f64,channels:f64,length:f64)->Bool {return core.valid_audio(rate,channels,length);}
pub fn normalized(samples:List<f64>)->Bool {return core.normalized(samples);}
pub fn valid_ratio(x:f64,y:f64)->Bool {return core.valid_ratio(x,y);}
record Verification {maxError:f64,power:f64,worstSample:f64,}
pub fn verify(source:List<f64>,lanes:List<List<f64>>,at:f64,channels:f64,state:Verification)->Verification {
    var peak:f64=state.maxError;
    var power:f64=state.power;
    var worst:f64=state.worstSample;
    var i:u32=0;
    for x in source {
        var sum:f64=0f64;
        for lane in lanes {sum=sum+lane.at_or(i,0f64);}
        let error=m.abs(sum-x);
        if error>peak {peak=error;worst=floor((at+f64_from_u32(i))/channels);}
        power=power+error*error;
        i=i+1;
    }
    return Verification{maxError:peak,power:power,worstSample:worst};
}
pub fn rms(power:f64,size:f64)->f64 {return sqrt(power/size);}
pub fn average(data:List<f64>,size:f64,prev:f64)->f64 {
    var sum:f64=prev;
    for x in data {sum=sum+x/size;}
    return sum;
}
record State {low:f64,wide:f64,bass:f64,mid:f64,high:f64,total:f64,}
record Bands {state:State,low:List<f64>,mid:List<f64>,high:List<f64>,}
fn weight(rate:f64,hz:f64)->f64 {return 1f64-m.exp(-2f64*3.141592653589793f64*hz/rate);}
fn split(s:State,x:f64,a:f64,b:f64)->State {
    let low=s.low+a*(x-s.low);
    let wide=s.wide+b*(x-s.wide);
    let mid=wide-low;
    let high=x-wide;
    return State{low:low,wide:wide,bass:s.bass+low*low,mid:s.mid+mid*mid,high:s.high+high*high,total:s.total+x*x};
}
pub fn bands(data:List<f64>,rate:f64,mean:f64,prev:State,first:Bool,keep:Bool)->Bands {
    let a=weight(rate,180f64);
    let b=weight(rate,1800f64);
    let init=data.at_or(0,0f64)-mean;
    var state:State=if first {State{low:init,wide:init,bass:prev.bass,mid:prev.mid,high:prev.high,total:prev.total}} else {prev};
    var low:Buffer<f64>=Buffer.empty();
    var mid:Buffer<f64>=Buffer.empty();
    var high:Buffer<f64>=Buffer.empty();
    for sample in data {
        let x=sample-mean;
        state=split(state,x,a,b);
        if keep {
            low=low.push(state.low);
            mid=mid.push(state.wide-state.low);
            high=high.push(x-state.wide);
        }
    }
    return Bands{state:state,low:low.freeze(),mid:mid.freeze(),high:high.freeze()};
}
record Spectrum {bands:List<f64>,all:f64,}
pub fn powers(s:State,size:f64)->Spectrum {
    return Spectrum{bands:[s.bass/size,s.mid/size,s.high/size],all:s.total/size};
}
fn nonzero(x:f64)->f64 {return m.max(0.000000000001f64,x);}
fn db(a:f64,b:f64,limit:f64)->f64 {return m.max(-limit,m.min(limit,10f64*m.log10(a/b)));}
pub fn overlap(rate:f64,size:f64)->f64 {return m.min(n.round(rate*0.05f64),floor((size-1f64)/4f64));}
record Shape {offsets:List<f64>,gains:List<f64>,period:f64,rotate:f64,}
pub fn shape(a:Spectrum,b:Spectrum,limit:f64,frames:f64,join:f64,seed:f64)->Shape {
    let offsets=b.bands.map_indexed(fn(i)=>fn(x)=>db(nonzero(x)/b.all,nonzero(a.bands.at_or(i,0f64))/a.all,limit));
    let period=frames-join;
    let hash=n.unsigned_right(m.imul(seed,2654435761f64),0f64);
    return Shape{offsets:offsets,gains:offsets.map(fn(x)=>core.gain(x)),period:period,rotate:hash-floor(hash/period)*period};
}
record Chunk {samples:List<f64>,power:f64,peak:f64,}
pub fn template(low:List<f64>,mid:List<f64>,high:List<f64>,g:List<f64>,previous:f64)->Chunk {
    let samples=low.map_indexed(fn(i)=>fn(x)=>x*g.at_or(0,0f64)+mid.at_or(i,0f64)*g.at_or(1,0f64)+high.at_or(i,0f64)*g.at_or(2,0f64));
    var power:f64=previous;
    for x in samples {power=power+x*x;}
    return Chunk{samples:samples,power:power,peak:0f64};
}
record Piece {offset:f64,stop:f64,tail:f64,start:f64,}
pub fn pieces(first:f64,count:f64,s:Shape,channels:f64)->List<Piece> {
    var rows:Buffer<Piece>=Buffer.empty();
    var used:f64=0f64;
    for i in core.indices(core.idx(ceil(count/s.period)+1f64)) {
        if used<count {
            let pos=first+used+s.rotate;
            let at=pos-floor(pos/s.period)*s.period;
            let span=m.min(count-used,s.period-at);
            rows=rows.push(Piece{offset:at*channels,stop:(at+span)*channels,tail:s.period*channels,start:at});
            used=used+span;
        }
    }
    return rows.freeze();
}
pub fn join(head:List<f64>,tail:List<f64>,start:f64,channels:f64,fade:f64,prev:f64,level:f64)->Chunk {
    var power:f64=prev;
    var peak:f64=level;
    var samples:Buffer<f64>=Buffer.empty();
    var index:f64=0f64;
    for x in head {
        let at=start+floor(index/channels);
        let u=if at<fade {0.5f64-0.5f64*m.cos(3.141592653589793f64*at/fade)} else {1f64};
        let y=if at<fade {x*u+tail.at_or(core.idx(index),0f64)*(1f64-u)} else {x};
        samples=samples.push(y);
        power=power+y*y;
        peak=m.max(peak,m.abs(y));
        index=index+1f64;
    }
    return Chunk{samples:samples.freeze(),power:power,peak:peak};
}
record Levels {gain:f64,makeupDb:f64,donorDbFS:f64,referenceDbFS:f64,outputDbFS:f64,shapedDbFS:f64,}
pub fn levels(a:f64,b:f64,achieved:f64,peak:f64,limit:f64,shaped:f64)->Levels {
    let makeup=m.min(core.gain(db(b,nonzero(achieved),limit)),1f64/nonzero(peak));
    return Levels{gain:makeup,makeupDb:20f64*m.log10(makeup),donorDbFS:10f64*m.log10(a),referenceDbFS:10f64*m.log10(b),
        outputDbFS:10f64*m.log10(nonzero(achieved*makeup*makeup)),shapedDbFS:10f64*m.log10(shaped)};
}
pub fn scale(xs:List<f64>,gain:f64)->List<f64> {return xs.map(fn(x)=>x*gain);}
pub fn pick(data:List<f64>,count:u32,stride:u32,channels:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in core.indices(count) {
        for c in channels {out=out.push(data.at_or(i*stride+c,0f64));}
    }
    return out.freeze();
}

record Span {first:f64,last:f64,head:f64,tail:f64,valid:Bool,}
pub fn trim(pin:f64,frames:f64,rate:f64,target:f64,left:f64,right:f64,handles:f64)->Span {
    let scale=rate/target;
    let first=pin-floor((0f64-left)*scale);
    let last=pin+floor(right*scale);
    let extra=floor(handles*scale);
    return Span{first:first,last:last,head:m.max(0f64,first-extra),tail:m.min(frames,last+extra),
        valid:first>=0f64 && last<=frames && last>pin};
}
record Shot {start:f64,frames:f64,in_frame:f64,from:f64,to:f64,}
pub fn starts(lengths:List<f64>,origin:f64)->List<f64> {
    var start:f64=origin;
    var offsets:Buffer<f64>=Buffer.empty();
    offsets=offsets.push(start);
    for frames in lengths {start=start+frames;offsets=offsets.push(start);}
    return offsets.freeze();
}
pub fn shot(start:f64,frames:f64,in_frame:f64,origin:f64,first:f64,last:f64,base:f64)->Shot {
    return Shot{start:start-origin,frames:frames,in_frame:in_frame,from:first-base,to:last-base};
}
pub fn change(a:Shot,b:Shot)->String {
    if a.frames==0f64 {return "added";}
    if b.frames==0f64 {return "removed";}
    if a.in_frame!=b.in_frame || a.frames!=b.frames {return "trimmed";}
    return if a.from!=b.from {"moved"} else {"unchanged"};
}
pub fn attention(issue:Bool,trimmed:Bool,start:f64,end:f64)->u32 {
    if issue {return 1;}
    return if trimmed || end<=start {2} else {0};
}
fn hash(units:List<f64>,seed:f64)->f64 {
    var h:f64=seed;
    for x in units {h=m.imul(n.bit_xor(h,x),16777619f64);}
    return n.unsigned_right(h,0f64);
}
record Contact {a:f64,b:f64,index:u32,gain:f64,}
pub fn contact(units:List<f64>,seed:f64,count:f64,strength:f64,gain:f64)->Contact {
    let x=hash(units,seed);
    return Contact{a:hash(units,2166136261f64),b:hash(units,2463534242f64),
        index:core.idx(x-floor(x/count)*count),gain:strength*gain};
}
pub fn outside(frame:f64,sample:f64,frames:f64,end:f64)->Bool {
    return frame<0f64 || frame>=frames || sample<0f64 || sample>=end;
}
pub fn mean(sum:f64,size:f64)->f64 {return sum/size;}
