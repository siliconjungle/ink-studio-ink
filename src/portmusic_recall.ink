module StudioMusicRecall;
import "js_math.ink" as m;

pub fn valid(kind:String,offset:f64,duration:f64,spacing:f64,count:f64,level:f64)->Bool {
    return (kind=="both" || kind=="rhythm" || kind=="intervals") && offset>=0f64 && offset<=64f64 &&
        duration>=0.125f64 && duration<=16f64 && spacing>=0.125f64 && spacing<=4f64 &&
        count>=2f64 && count<=64f64 && floor(count)==count && level>=0.05f64 && level<=1f64;
}

// Signed binary64 order, stable for simultaneous performances.
fn key(x:f64)->u64 {
    if x<0f64 {return 0xffffffffffffffff ^ f64_bits(x);}
    return if x==0f64 {0x8000000000000000} else {f64_bits(x) | 0x8000000000000000};
}
pub fn order(times:List<f64>)->List<u32> {
    let low=times.map_indexed(fn(i)=>fn(x)=>wrapping_shl(key(x),32) | word_widen_u32_to_u64(i)).sort();
    let high=low.map_indexed(fn(i)=>fn(k)=>(key(times.at_or(word_narrow_u64_to_u32(k),0f64)) & 0xffffffff00000000) |
        word_widen_u32_to_u64(i)).sort();
    return high.map(fn(k)=>word_narrow_u64_to_u32(low.at_or(word_narrow_u64_to_u32(k),0)));
}
record Rank {last:f64,count:u32,ordinal:u32,pitched:Bool,}
pub fn better(a:Rank,b:Rank)->Bool {
    return a.last>b.last || (a.last==b.last && (a.count>b.count || (a.count==b.count && a.ordinal<b.ordinal)));
}
pub fn preferred(rows:List<Rank>,minimum:f64,pitched:Bool)->u32 {
    var best:u32=length(rows);
    var i:u32=0;
    for row in rows {
        if f64_from_u32(row.count)>=minimum && (!pitched || row.pitched) &&
            (best==length(rows) || better(row,rows.at_or(best,row))) {best=i;}
        i=i+1;
    }
    return best;
}
pub fn local_end(local:f64,off:f64)->f64 {return m.max(local,off);}
pub fn gate(end:f64,beat:f64)->f64 {return m.max(0.012f64,end-beat);}
pub fn relative(beats:List<f64>)->List<f64> {
    let first=beats.at_or(0,0f64);
    return beats.map(fn(x)=>m.max(0f64,x-first));
}
record Bounds {lo:u32,hi:u32,}
fn bisect(times:List<f64>,t:f64,b:Bounds)->Bounds {
    let mid=b.lo+wrapping_shr(b.hi-b.lo,1);
    if times.at_or(mid,0f64)<t-0.00000001f64 {return Bounds{lo:mid+1,hi:b.hi};}
    return Bounds{lo:b.lo,hi:mid};
}
pub fn lower(times:List<f64>,t:f64)->u32 {
    let b=repeat_until(33,Bounds{lo:0,hi:length(times)},fn(s)=>s.lo==s.hi,fn(i)=>fn(s)=>bisect(times,t,s));
    return b.lo;
}
record Hit {onset:f64,off:f64,muted:Bool,}
record Slot {on:f64,off:f64,index:u32,}
pub fn slots(hits:List<Hit>,start:f64,stop:f64,at:f64)->List<Slot> {
    var out:Buffer<Slot>=Buffer.empty();
    var i:u32=0;
    for h in hits {
        if !h.muted {out=out.push(Slot{on:at+m.max(0f64,h.onset-start),off:m.min(h.off,stop),index:i});}
        i=i+1;
    }
    return out.freeze();
}
pub fn beginning(entry:f64,offset:f64)->f64 {return entry+offset;}
record Note {beat:f64,gate:f64,midi:f64,velocity:f64,}
record Plan {beat:f64,end:f64,velocity:f64,}
pub fn no_room(start:f64,stop:f64,duration:f64)->Bool {
    return m.min(duration,stop-start)<0.125f64-0.00000001f64;
}
pub fn fit(notes:List<Note>,start:f64,stop:f64,duration:f64,straight:Bool,spacing:f64,level:f64)->List<Plan> {
    let available=m.min(duration,stop-start);
    if no_room(start,stop,duration) {return [];}
    let marks=notes.map_indexed(fn(i)=>fn(n)=>if straight {f64_from_u32(i)*spacing} else {n.beat});
    var total:f64=0f64;
    var shortest:f64=1f64;
    var gates:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for n in notes {
        let mark=marks.at_or(i,0f64);
        let gap=marks.at_or(i+1,mark)-mark;
        let cap=if gap>0.00000001f64 {gap*0.88f64} else {if straight {spacing*0.86f64} else {1f64}};
        let g=m.min(m.min(n.gate,cap),1f64);
        total=m.max(total,mark+g);
        shortest=m.min(shortest,g);
        gates=gates.push(g);
        i=i+1;
    }
    let scale=m.min(1f64,available/total);
    if scale*shortest<0.012f64-0.00000001f64 {return [];}
    let gs=gates.freeze();
    return notes.map_indexed(fn(j)=>fn(n)=>Plan{beat:start+marks.at_or(j,0f64)*scale,
        end:start+(marks.at_or(j,0f64)+gs.at_or(j,0f64))*scale,velocity:m.min(1f64,n.velocity*level)});
}
pub fn chord(time:f64,start:f64)->Bool {return time<=start+0.00000001f64;}
pub fn transpose(notes:List<Note>,root:f64,rhythm:Bool,base:f64)->List<f64> {
    var ok:Bool=true;
    var pitches:Buffer<f64>=Buffer.empty();
    for n in notes {
        let pitch=root+(if rhythm {0f64} else {n.midi-base});
        if !(pitch>=0f64 && pitch<=127f64 && pitch==floor(pitch)) {ok=false;}
        pitches=pitches.push(pitch);
    }
    let result=pitches.freeze();
    return if ok {result} else {[]};
}
pub fn sustain(end:f64,time:f64)->f64 {return m.max(0.001f64,end-time);}
record Played {time:f64,gate:f64,}
record Existing {velocity:f64,start:f64,time:f64,gate:f64,choke:f64,}
record Cut {startTime:f64,endTime:f64,}
pub fn occupied(notes:List<Played>,events:List<Existing>,cuts:List<Cut>)->Bool {
    let first=notes.at_or(0,Played{time:0f64,gate:0f64}).time+0.00000001f64;
    var end:f64=first-0.00000001f64;
    for n in notes {end=m.max(end,n.time+n.gate);}
    var found:Bool=false;
    for e in events {
        if e.velocity>0f64 && e.start<end-0.00000001f64 && m.min(e.time+e.gate,e.choke)>first {found=true;}
    }
    for c in cuts {
        if c.startTime<end-0.00000001f64 && c.endTime>first {found=true;}
    }
    return found;
}
record Source {added:Bool,index:u32,}
pub fn merge(left:List<u32>,right:List<u32>)->List<Source> {
    var out:Buffer<Source>=Buffer.empty();
    for i in left {out=out.push(Source{added:false,index:i});}
    for i in right {out=out.push(Source{added:true,index:i});}
    return out.freeze();
}
