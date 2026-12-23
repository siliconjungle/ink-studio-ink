module StudioMusicHarmony;
import "js_math.ink" as math;
import "js_number.ink" as number;

fn index(x:f64)->u32 {return u32_from_f64(x).fold(fn(i)=>i,fn(unit)=>0);}
pub fn midi(octave:f64,natural:f64,alter:f64)->f64 {return (octave+1f64)*12f64+natural+alter;}
pub fn valid(x:f64)->Bool {return x>=0f64 && x<=127f64 && floor(x)==x;}
pub fn pc(x:f64)->f64 {return number.remainder(number.remainder(x,12f64)+12f64,12f64);}
pub fn octave(x:f64)->f64 {return floor(x/12f64)-1f64;}
record Route {distance:f64,steps:f64,path:List<f64>,}
pub fn fifths(a:f64,b:f64)->Route {
    let start=pc(a*7f64);
    let turn=pc(pc(b*7f64)-start);
    let steps=if turn>6f64 {turn-12f64} else {turn};
    let distance=math.abs(steps);
    var path:Buffer<f64>=Buffer.empty();
    for i in 0..7 {
        let offset=f64_from_u32(i);
        if offset<=distance {
            let pos=if steps<0f64 {start-offset} else {start+offset};
            path=path.push(pc(pos*7f64));
        }
    }
    return Route{distance:distance,steps:steps,path:path.freeze()};
}
pub fn increasing(steps:List<f64>)->Bool {
    var last:f64=-1f64;
    var ok:Bool=length(steps)>0 && length(steps)<=12 && steps.at_or(0,1f64)==0f64;
    for x in steps {ok=ok && x>last && x<12f64 && x==floor(x); last=x;}
    return ok;
}
fn note(base:f64,steps:List<f64>,i:u32)->f64 {
    let n=length(steps);
    return base+steps.at_or(rem_or(i,n,0),0f64)+12f64*floor(f64_from_u32(i)/f64_from_u32(n));
}
pub fn chord(base:f64,steps:List<f64>,inv:u32)->List<f64> {
    return steps.map_indexed(fn(i)=>fn(step)=>note(base,steps,i+inv));
}
record Voicing {root:f64,notes:List<f64>,shape:List<f64>,}
pub fn voicing(base:f64,steps:List<f64>,degree:u32,size:u32,inv:u32)->Voicing {
    let root=note(base,steps,degree-1);
    var notes:Buffer<f64>=Buffer.empty();
    var shape:Buffer<f64>=Buffer.empty();
    var prev:f64=root;
    for i in 0..8 {
        if i<size {
            shape=shape.push(note(base,steps,degree-1+i*2)-root);
            let slot=i+inv;
            let pitch=note(base,steps,degree-1+rem_or(slot,size,0)*2);
            let up=math.max(1f64,floor((prev-pitch)/12f64)+1f64)*12f64;
            prev=if slot<size {pitch} else {pitch+up};
            notes=notes.push(prev);
        }
    }
    return Voicing{root:root,notes:notes.freeze(),shape:shape.freeze()};
}
// Nearest ties resolve down. At the MIDI boundaries either neighbour may be absent.
fn nearest(x:f64,lo:f64,hi:f64,mode:u32)->f64 {
    if lo<0f64 {return hi;}
    if hi>127f64 {return lo;}
    if mode==2 {return hi;}
    return if mode==1 || x-lo<=hi-x {lo} else {hi};
}
pub fn map_scale(steps:List<f64>,value:f64,mode:u32)->f64 {
    let x=math.min(12f64,math.max(0f64,value*12f64));
    var lo:f64=0f64;
    var hi:f64=12f64;
    for s in steps {
        if s<=x {lo=s;}
        if s>=x && s<hi {hi=s;}
    }
    return if x==12f64 {1f64} else {nearest(x,lo,hi,mode)/12f64};
}
pub fn quantize(x:f64,base:f64,steps:List<f64>,mode:u32)->f64 {
    let oct=floor((x-base)/12f64);
    var lo:f64=-1f64;
    var hi:f64=128f64;
    for s in steps {
        for j in 0..3 {
            let p=base+s+12f64*(oct+(f64_from_u32(j)-1f64));
            if p>=0f64 && p<=x && p>lo {lo=p;}
            if p<=127f64 && p>=x && p<hi {hi=p;}
        }
    }
    return nearest(x,lo,hi,mode);
}
pub fn ratio(x:f64,equal:Bool,quality:u32)->f64 {
    if equal {return math.pow(2f64,x/12f64);}
    let p=pc(x);
    let just:List<f64>=[1f64,16f64/15f64,9f64/8f64,6f64/5f64,5f64/4f64,4f64/3f64,45f64/32f64,3f64/2f64,8f64/5f64,5f64/3f64,9f64/5f64,15f64/8f64];
    var rel:f64=just.at_or(index(p),1f64);
    if p!=floor(p) || p!=p {rel=f64_from_bits(9221120237041090560);}
    if p==6f64 && (quality==1 || quality==2) {rel=64f64/45f64;}
    if p==8f64 && quality==3 {rel=25f64/16f64;}
    if p==10f64 && quality==4 {rel=7f64/4f64;}
    if p==9f64 && quality==2 {rel=128f64/75f64;}
    return rel*math.pow(2f64,floor(x/12f64));
}

record Interval {ratio:f64,numerator:f64,denominator:f64,cents:f64,aligned:Bool,period:f64,partialBeat:f64,}
record Fit {error:f64,num:f64,den:f64,cents:f64,}
fn candidate(q:f64,limit:f64,i:u32,best:Fit)->Fit {
    let d=f64_from_u32(i+1);
    let n=math.max(d,math.min(limit,number.round(q*d)));
    let diff=1200f64*math.log2(q/(n/d));
    if math.abs(diff)<best.error-1e-10f64 {
        return Fit{error:math.abs(diff),num:n,den:d,cents:diff};
    }
    return best;
}
pub fn interval(a:f64,b:f64,limit:f64)->Interval {
    let low=math.min(a,b);
    let high=math.max(a,b);
    let q=high/low;
    let start=Fit{error:1e12f64,num:1f64,den:1f64,cents:0f64};
    let fit=repeat_until(index(limit),start,fn(old)=>false,fn(i)=>fn(old)=>candidate(q,limit,i,old));
    return Interval{ratio:q,numerator:fit.num,denominator:fit.den,cents:fit.cents,aligned:fit.error<1e-7f64,
        period:fit.den/low,partialBeat:math.abs(high*fit.den-low*fit.num)};
}
record Partial {hz:f64,amp:f64,}
record Energy {weighted:f64,total:f64,}
fn accumulate(left:List<Partial>,right:List<Partial>,peak:f64,prior:Energy)->Energy {
    var weighted:f64=prior.weighted;
    var energy:f64=prior.total;
    for a in left {
        for b in right {
            let d=0.24f64*math.abs(a.hz-b.hz)/(0.0207f64*math.min(a.hz,b.hz)+18.96f64);
            let w=a.amp*b.amp;
            energy=energy+w;
            weighted=weighted+w*(math.exp(-3.5f64*d)-math.exp(-5.75f64*d))/peak;
        }
    }
    return Energy{weighted:weighted,total:energy};
}
pub fn roughness(rows:List<List<Partial>>)->f64 {
    let peak_at=math.log(5.75f64/3.5f64)/(5.75f64-3.5f64);
    let peak=math.exp(-3.5f64*peak_at)-math.exp(-5.75f64*peak_at);
    var sum:Energy=Energy{weighted:0f64,total:0f64};
    var i:u32=0;
    for left in rows {
        var j:u32=0;
        for right in rows {
            if i<j {sum=accumulate(left,right,peak,sum);}
            j=j+1;
        }
        i=i+1;
    }
    return if sum.total>0f64 {math.min(1f64,sum.weighted/sum.total)} else {0f64};
}

// Decreasing masks visit every successor before its predecessors. Retain the
// first minimum to preserve stable ordering for repeated notes and rests.
record Pair {equal:Bool,rest:Bool,a:f64,b:f64,}
record Choice {cost:f64,slot:u32,}
fn empty()->Choice {return Choice{cost:f64_from_bits(9218868437227405312),slot:0};}
fn extend(table:Buffer<Choice>,mask:u32,pairs:List<List<Pair>>)->Buffer<Choice> {
    var row:u32=0;
    for k in 0..31 {row=row+word_and(wrapping_shr(mask,k),1);}
    var best:Choice=empty();
    var j:u32=0;
    for p in pairs.at_or(row,[]) {
        let bit:u32=wrapping_shl(1,j);
        if word_and(mask,bit)==0 {
            let motion=if p.equal {0f64} else {if p.rest {128f64} else {math.abs(p.a-p.b)}};
            let exact=if p.equal && !p.rest {-2048f64} else {0f64};
            let cost=table.at_or(mask+bit,empty()).cost+exact+motion+math.abs(f64_from_u32(row)-f64_from_u32(j))*0.001f64;
            if cost<best.cost {best=Choice{cost:cost,slot:j};}
        }
        j=j+1;
    }
    return table.set(mask,best);
}
pub fn lead(pairs:List<List<Pair>>,present:List<Bool>)->List<u32> {
    let full:u32=wrapping_shl(1,length(pairs))-1;
    let initial=buffer_fill(full+1,empty()).set(full,Choice{cost:0f64,slot:0});
    let choices=repeat_until(full,initial,fn(old)=>false,fn(i)=>fn(old)=>extend(old,full-1-i,pairs)).freeze();
    var out:Buffer<u32>=Buffer.empty();
    var mask:u32=0;
    for used in present {
        let slot=choices.at_or(mask,empty()).slot;
        out=out.push(slot);
        if used {mask=word_or(mask,wrapping_shl(1,slot));}
    }
    return out.freeze();
}

pub fn playable(lead_time:f64,steps:f64,velocity:f64,low:f64,high:f64)->Bool {
    return lead_time>=0.08f64 && lead_time<=0.8f64 && steps>=1f64 && steps<=3f64 && steps==floor(steps) &&
        velocity>=0.05f64 && velocity<=1f64 && low>=12f64 && low<=108f64 && floor(low)==low &&
        high>=low+5f64 && high<=115f64 && floor(high)==high;
}
pub fn reached(time:f64,entry:f64)->Bool {return time<=entry+1e-8f64;}
pub fn tone(midi_note:f64)->f64 {return number.remainder(midi_note,12f64);}
record Voice {pitch:f64,local:Bool,}
fn includes(values:List<f64>,value:f64)->Bool {
    var found:Bool=false;
    for v in values {found=found || v==value;}
    return found;
}
fn anchor(voices:List<Voice>,target:List<f64>)->f64 {
    let moving=voices.filter(fn(v)=>!includes(target,tone(v.pitch)));
    let active=if length(moving)>0 {moving} else {voices};
    let local=active.filter(fn(v)=>v.local);
    let pool=if length(local)>0 {local} else {active};
    var highest:f64=f64_from_bits(18442240474082181120);
    for v in pool {highest=math.max(highest,v.pitch);}
    return highest;
}
record Line {prev:f64,notes:List<f64>,available:List<f64>,done:Bool,}
fn advance_line(line:Line)->Line {
    var distance:f64=f64_from_bits(9218868437227405312);
    var pitch:f64=0f64;
    for p in line.available {
        let d=math.abs(p-line.prev);
        if d<distance {distance=d;pitch=p;}
    }
    let limit=if length(line.notes)==0 {12f64} else {7f64};
    if distance>limit {return Line{prev:line.prev,notes:line.notes,available:[],done:true};}
    let used=tone(pitch);
    return Line{prev:pitch,notes:line.notes.concat([pitch]),available:line.available.filter(fn(p)=>tone(p)!=used),done:false};
}
pub fn bridge(voices:List<Voice>,target:List<f64>,low:f64,high:f64,steps:f64)->List<f64> {
    if length(voices)==0 {return [];}
    let source=voices.map(fn(v)=>tone(v.pitch));
    let fresh=target.filter(fn(p)=>!includes(source,p));
    let count=index(math.max(0f64,floor(high-low)+1f64));
    let empty_notes:Buffer<f64>=Buffer.empty();
    let pitches=repeat_until(count,empty_notes,fn(old)=>false,fn(i)=>fn(old)=>old.push(low+f64_from_u32(i))).freeze();
    let candidates=pitches.filter(fn(p)=>includes(fresh,tone(p)));
    let start=Line{prev:anchor(voices,target),notes:[],available:candidates,done:false};
    return repeat_until(length(fresh),start,fn(s)=>s.done || !(f64_from_u32(length(s.notes))<steps),
        fn(i)=>fn(s)=>advance_line(s)).notes;
}

pub fn quality(shape:List<f64>,options:List<List<f64>>)->u32 {
    var index:u32=0;
    var answer:u32=length(options);
    for option in options {
        var same:Bool=length(shape)==length(option);
        var i:u32=0;
        for offset in option {
            same=same && offset==shape.at_or(i,0f64);
            i=i+1;
        }
        if same && answer==length(options) {answer=index;}
        index=index+1;
    }
    return answer;
}
pub fn last_change(times:List<f64>,entry:f64)->u32 {
    var slot:u32=0;
    var i:u32=0;
    for time in times {
        i=i+1;
        if reached(time,entry) {slot=i;}
    }
    return slot;
}
