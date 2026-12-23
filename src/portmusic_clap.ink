module StudioMusicClap;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "portmusic_clock.ink" as clock;
pub fn valid_ratio(a:f64,b:f64)->Bool {return clock.valid_ratio(a,b);}

fn frame(time:f64,rate:f64)->f64 {return m.max(0f64,n.negate(floor(n.negate(time*rate-1e-7f64))));}
fn clamp(v:f64)->f64 {return m.max(0f64,m.min(1f64,v));}
pub fn patch(identity:f64,state:f64,parameters:f64)->Bool {
    return identity<=256f64 && state<=6000000f64 && parameters<=64f64;
}
record Note {onset:f64,time:f64,gate:f64,hz:f64,midi:f64,bend:f64,glide:f64,fromHz:f64,
    placement:f64,fade:Bool,at:f64,duration:f64,}
record Lane {kind:u32,base:f64,a:List<Point>,b:List<Point>,}
record Point {at:f64,value:f64,}
record Shape {gate:f64,tuning:f64,glide:f64,}
fn shape(note:Note)->Shape {
    let tuning=12f64*m.log2(note.hz/(440f64*m.pow(2f64,(note.midi-69f64)/12f64)))+note.bend/100f64;
    let glide=if note.glide>0f64 && note.fromHz>0f64 {12f64*m.log2(note.fromHz/note.hz)} else {0f64};
    return Shape{gate:note.time+note.gate-note.onset,tuning:tuning,glide:glide};
}
fn value(points:List<Point>,phase:f64,fallback:f64)->f64 {
    let first=points.at_or(0,Point{at:0f64,value:fallback});
    var prior:Point=first;
    var found:Bool=false;
    var result:f64=first.value;
    for p in points {
        if !found {
            if p.at>phase {
                if prior.at<=phase {result=prior.value+(p.value-prior.value)*(phase-prior.at)/(p.at-prior.at);}
                found=true;
            } else {result=p.value;}
        }
        prior=p;
    }
    return result;
}
fn read(l:Lane,note:Note,s:Shape,p:f64)->f64 {
    if l.kind==2 {
        let slide=if n.truthy(s.glide) {s.glide*(1f64-clamp(p*s.gate/note.glide))} else {0f64};
        return m.max(-120f64,m.min(120f64,s.tuning+value(l.a,p,0f64)/100f64+slide));
    }
    if l.kind==0 {
        let attack=if note.fade {m.sin(1.5707963267948966f64*clamp((note.onset+p*s.gate-note.at)/note.duration))} else {1f64};
        let gain=m.pow(10f64,value(l.a,p,0f64)/20f64);
        return m.max(0.000001f64,m.min(4f64,note.placement*attack*gain*value(l.b,p,1f64)));
    }
    if l.kind==3 {return l.base/100f64;}
    return value(l.a,p,l.base);
}
record Event {sample:f64,kind:u32,value:f64,}
fn schedule(l:Lane,note:Note,s:Shape,first:f64,stop:f64,rate:f64,stride:f64)->List<Event> {
    let extra=if l.kind==2 && n.truthy(s.glide) {note.glide/s.gate} else {
        if l.kind==0 && note.fade {clamp((note.at+note.duration-note.onset)/s.gate)} else {0f64}
    };
    let knotsOnly=l.a.map(fn(p)=>p.at).concat(l.b.map(fn(p)=>p.at));
    let phases=if (l.kind==2 && n.truthy(s.glide)) || (l.kind==0 && note.fade) {knotsOnly.concat([extra])} else {knotsOnly};
    let lastPhase=foldl(phases,0f64,fn(p)=>fn(a)=>m.max(a,p));
    let last=if lastPhase>0f64 {m.min(stop,frame(note.onset+lastPhase*s.gate,rate)+1f64)} else {first};
    let count=n.uint32(m.max(0f64,n.negate(floor(n.negate((last-first)/stride)))));
    let ticks=buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>first+f64_from_u32(i)*stride);
    let knots=phases.map(fn(p)=>frame(note.onset+p*s.gate,rate)).filter(fn(t)=>t>=first && t<stop);
    let times=ticks.concat(knots).concat([first,m.max(first,last-1f64)]).map(fn(t)=>f64_bits(t)).sort();
    var out:Buffer<Event>=Buffer.empty();
    var prior:f64=-1f64;
    var prev:f64=0f64;
    for bits in times {
        let t=f64_from_bits(bits);
        if prior!=t {
            let x=read(l,note,s,clamp((t/rate-note.onset)/s.gate));
            if prior<0f64 || prev!=x {out=out.push(Event{sample:t,kind:l.kind,value:x});}
            prev=x;
            prior=t;
        }
    }
    return out.freeze();
}
pub fn controls(note:Note,lanes:List<Lane>,first:f64,stop:f64,rate:f64,step:f64,checkOnly:Bool)->List<Event> {
    let s=shape(note);
    let stride=m.max(1f64,n.round(rate*step));
    var out:Buffer<Event>=Buffer.empty();
    for l in lanes {
        let pitch=l.kind==2 && (m.abs(s.tuning)>1e-7f64 || s.glide!=0f64);
        let volume=l.kind==0 && (note.placement!=1f64 || note.fade);
        if l.kind>=3 || pitch || volume || length(l.a)>0 || length(l.b)>0 {
            if checkOnly {out=out.push(Event{sample:first,kind:l.kind,value:0f64});}
            else {for e in schedule(l,note,s,first,stop,rate,stride) {out=out.push(e);}}
        }
    }
    return out.freeze();
}
record Timing {active:Bool,first:f64,off:f64,release:f64,natural:f64,}
pub fn timing(onset:f64,time:f64,gate:f64,velocity:f64,rate:f64,end:f64,gateEnd:f64,stop:f64,tail:f64,choke:f64)->Timing {
    let first=frame(onset,rate);
    let release=m.min(gateEnd,time+gate);
    let active=!(onset>=end || !n.truthy(velocity) || first>=stop || release<=onset);
    return Timing{active:active,first:first,off:m.max(first+1f64,frame(release,rate)),release:time+gate,
        natural:m.min(release+tail/rate,choke)};
}
record Stop {offAt:f64,stop:f64,choke:f64,release:Bool,cut:Bool,}
pub fn limit(t:Timing,choke:f64,shortened:f64,rate:f64,stop:f64)->Stop {
    let cut=m.max(t.first+1f64,frame(m.min(choke,shortened),rate));
    let off=m.min(t.off,cut);
    return Stop{offAt:off,stop:m.min(off,stop),choke:cut,release:t.off<cut && t.off<stop,cut:cut<stop};
}
// Stable passes sort by event type, ID, note-off/note-on/expression priority,
// then both halves of the nonnegative binary64 sample address.
record Key {sample:f64,id:u32,kind:f64,}
fn part(k:Key,pass:u32)->u32 {
    if pass==0 {return n.uint32(k.kind+3f64);}
    if pass==1 {return k.id;}
    if pass==2 {return if k.kind== -3f64 {1} else {if k.kind<0f64 {0} else {2}};}
    return word_narrow_u64_to_u32(wrapping_shr(f64_bits(k.sample),(pass-3)*32));
}
fn radix(rows:List<Key>,order:List<u32>,pass:u32)->List<u32> {
    let empty=Key{sample:0f64,id:0,kind:0f64};
    let keys=order.map_indexed(fn(i)=>fn(j)=>wrapping_shl(word_widen_u32_to_u64(part(rows.at_or(j,empty),pass)),32) | word_widen_u32_to_u64(i));
    return keys.sort().map(fn(k)=>order.at_or(word_narrow_u64_to_u32(k),0));
}
pub fn order(rows:List<Key>)->List<u32> {
    let start=rows.map_indexed(fn(i)=>fn(e)=>i);
    return repeat_until(5,start,fn(s)=>false,fn(i)=>fn(s)=>radix(rows,s,i));
}
pub fn performed(beat:f64,swing:f64)->f64 {
    let whole=floor(beat);
    let f=beat-whole;
    return whole+(if f<0.5f64 {2f64*f*swing} else {swing+2f64*(f-0.5f64)*(1f64-swing)});
}
record Tempo {sample:f64,beat:f64,tempo:f64,}
pub fn changes(initial:f64,tempo:f64,rows:List<Tempo>,rate:f64,stop:f64)->List<Tempo> {
    var out:Buffer<Tempo>=Buffer.empty();
    out=out.push(Tempo{sample:0f64,beat:initial,tempo:tempo});
    var prior:f64=tempo;
    for row in rows {
        let at=frame(row.sample,rate);
        if at>0f64 && at<stop && row.tempo!=prior {
            out=out.push(Tempo{sample:at,beat:row.beat+(at/rate-row.sample)*row.tempo/60f64,tempo:row.tempo});
            prior=row.tempo;
        }
    }
    return out.freeze();
}

record Knot {sample:f64,value:f64,}
record LaneData {min:f64,max:f64,points:List<Knot>,initial:f64,}
pub fn lane(rows:List<Knot>,hold:Bool)->LaneData {
    let first=rows.at_or(0,Knot{sample:0f64,value:0f64});
    var lo:f64=first.value;
    var hi:f64=first.value;
    var prev:Knot=first;
    var out:Buffer<Knot>=Buffer.empty();
    for p in rows {
        if p.sample!=prev.sample {out=out.push(prev);}
        prev=p;
        lo=m.min(lo,p.value);
        hi=m.max(hi,p.value);
    }
    let points=out.push(prev).freeze();
    var left:Knot=points.at_or(0,first);
    var right:Knot=left;
    for p in points {
        if p.sample<=0f64 {left=p;}
        if right.sample<=0f64 {right=p;}
    }
    let initial=if hold || left.sample>=0f64 || right.sample<=0f64 {left.value}
        else {left.value+(right.value-left.value)*(0f64-left.sample)/(right.sample-left.sample)};
    return LaneData{min:lo,max:hi,points:points,initial:initial};
}
