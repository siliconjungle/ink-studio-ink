module StudioMusicArranging;
import "portmusic_arrangement_math.ink" as r;
import "portmusic_meters.ink" as meters;
import "js_math.ink" as m;
import "js_number.ink" as n;

record Event {time:f64,beat:f64,gate:f64,midi:f64,velocity:f64,}
fn empty()->Event {return Event{time:0f64,beat:0f64,gate:0f64,midi:-1f64,velocity:0f64};}
fn pc(x:f64)->f64 {return x-floor(x/12f64)*12f64;}
fn has(values:List<f64>,x:f64)->Bool {return foldl(values,false,fn(v)=>fn(ok)=>ok || pc(v)==pc(x));}
fn pitch(classes:List<f64>,anchor:f64,low:f64,high:f64,avoid:f64)->f64 {
    var best:f64=anchor;
    var cost:f64=1e6f64;
    for x in buffer_fill(128,0).freeze().map_indexed(fn(i)=>fn(v)=>f64_from_u32(i)) {
        let distance=r.distance(x,anchor,avoid>=0f64 && pc(x)==pc(avoid));
        let pick=x>=low && x<=high && has(classes,x) && distance<cost;
        best=if pick {x} else {best};
        cost=if pick {distance} else {cost};
    }
    return best;
}
record Search {lo:u32,hi:u32,}
fn advance(notes:List<Event>,time:f64,state:Search)->Search {
    let mid=wrapping_shr(state.lo+state.hi,1);
    return if notes.at_or(mid,empty()).time<time {Search{lo:mid+1,hi:state.hi}} else {Search{lo:state.lo,hi:mid}};
}
fn nearest(notes:List<Event>,time:f64)->u32 {
    let initial=Search{lo:0,hi:length(notes)};
    let i=repeat_until(32,initial,fn(s)=>s.lo>=s.hi,fn(k)=>fn(s)=>advance(notes,time,s)).lo;
    let prior=notes.at_or(i-1,empty());
    let next=notes.at_or(i,empty());
    return if i>0 && (i==length(notes) || time-prior.time<next.time-time) {i-1} else {i};
}
pub fn chord(times:List<f64>,at:f64)->u32 {
    let zero:u32=0;
    return foldl(times.map_indexed(fn(i)=>fn(t)=>if t<=at+1e-8f64 {i+1} else {0}),zero,fn(i)=>fn(old)=>if i==0 {old} else {i});
}
pub fn retained(existing:List<String>,replace:List<String>)->List<u32> {
    let ids=existing.map_indexed(fn(i)=>fn(name)=>if foldl(replace,false,fn(key)=>fn(ok)=>ok || key==name) {0} else {i+1});
    return ids.filter(fn(i)=>i>0).map(fn(i)=>i-1);
}
pub fn unchanged(before:List<String>,after:List<String>)->Bool {
    return foldl(before.map_indexed(fn(i)=>fn(s)=>s==after.at_or(i,"")),true,fn(s)=>fn(ok)=>ok && s);
}
record Section {origin:f64,end:f64,meter:f64,turn:f64,}
pub fn section(origin:f64,end:f64,meter:f64)->Section {
    return Section{origin:origin,end:end-origin,meter:meter,turn:r.turn(end-origin,meter)};
}
pub fn absolute(s:Section,beat:f64)->f64 {return s.origin+beat;}
pub fn offset(s:Section,beat:f64)->f64 {return beat-s.origin;}
pub fn duration(end:f64,beat:f64,length:f64)->f64 {return m.min(length,end-beat);}
pub fn active(notes:List<Event>,start:f64,end:f64)->List<Event> {
    return notes.filter(fn(e)=>e.time>=start-0.1f64 && e.time<end);
}
pub fn before(notes:List<Event>,beat:f64,defaultPitch:f64,fallback:Bool)->f64 {
    let first=if fallback && length(notes)>0 {notes.at_or(0,empty()).midi} else {defaultPitch};
    return foldl(notes,first,fn(e)=>fn(v)=>if e.beat<beat {e.midi} else {v});
}
pub fn candidates(s:Section)->List<f64> {
    let count=n.uint32(m.max(0f64,(s.end-s.turn)*4f64-2f64));
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>s.turn+f64_from_u32(i+1)/4f64);
}
record Trial {beat:f64,time:f64,delay:f64,word:u32,}
fn preference(drums:List<Event>,bass:List<Event>,trial:Trial)->f64 {
    let time=trial.time+trial.delay;
    let drum=drums.at_or(nearest(drums,time),empty());
    let low=bass.at_or(nearest(bass,time),empty());
    let margin=if length(drums)==0 {0.25f64} else {m.abs(drum.time-time)};
    let overlap=if m.abs(low.time-time)<0.06f64 {low.velocity} else {0f64};
    return r.preference(margin,drum.velocity,overlap,f64_from_u32(trial.word));
}
record Choice {opening:u32,ending:u32,avoid:f64,}
pub fn rank(s:Section,drums:List<Event>,bass:List<Event>,trials:List<Trial>)->Choice {
    var first:u32=0;
    var last:u32=0;
    var early:f64=-1e9f64;
    var late:f64=-1e9f64;
    var i:u32=0;
    for t in trials {
        let cost=preference(drums,bass,t);
        let start=t.beat<s.turn+(s.end-s.turn)*0.58f64;
        first=if start && cost>early {i+1} else {first};
        last=if !start && cost>late {i+1} else {last};
        early=if start {m.max(early,cost)} else {early};
        late=if start {late} else {m.max(late,cost)};
        i=i+1;
    }
    let time=trials.at_or(first-1,Trial{beat:0f64,time:0f64,delay:0f64,word:0}).time;
    return Choice{opening:first,ending:last,avoid:bass.at_or(nearest(bass,time),empty()).midi};
}
record Answer {takeoff:f64,landing:f64,pulse:f64,hold:f64,}
pub fn lead(s:Section,anchor:f64,avoid:f64,opening:f64,ending:f64,a:List<f64>,b:List<f64>,next:List<f64>)->Answer {
    let top=m.min(127f64,anchor+9f64);
    let start=pitch(a,anchor+3f64,m.max(0f64,anchor-7f64),top,avoid);
    let common=b.filter(fn(x)=>has(next,x));
    let last=pitch(if length(common)>0 {common} else {next},start-2f64,m.max(0f64,anchor-9f64),top,start);
    return Answer{takeoff:start,landing:last,pulse:m.min(0.28f64,ending-opening-0.015f64),
        hold:m.min(s.end-ending,(s.end-s.turn)*0.5f64)};
}
record Pocket {eligible:Bool,landing:f64,hits:List<Event>,}
pub fn pocket(s:Section,kick:List<Event>)->Pocket {
    let anchors=kick.filter(fn(e)=>e.beat>=s.origin+s.turn && e.velocity>0.55f64);
    let landing=r.landing(s.end,s.turn);
    return Pocket{eligible:length(anchors)>0,landing:landing,hits:anchors.filter(fn(e)=>e.beat-s.origin<landing-0.2f64).take(2)};
}
record Bass {beat:f64,midi:f64,velocity:f64,duration:f64,delay:f64,brightness:f64,}
pub fn bass(s:Section,p:Pocket,index:u32,reference:f64,beat:f64,tones:List<f64>,time:f64,delay:f64)->Bass {
    let at=p.hits.at_or(index,empty()).time;
    let next=p.hits.at_or(index+1,empty()).beat-s.origin;
    let stop=if index+1<length(p.hits) && next!=0f64 {next} else {p.landing};
    let note=pitch(tones,reference,reference-8f64,reference+8f64,-1f64);
    return Bass{beat:beat,midi:note,velocity:if index==0 {0.91f64} else {0.72f64},
        duration:m.min(0.56f64,stop-beat-0.015f64),delay:r.bass_delay(at,time,delay),
        brightness:if index==0 {0.66f64} else {0.45f64}};
}
pub fn root(anchor:f64,midi:f64)->f64 {return pitch([midi],anchor,anchor-8f64,anchor+8f64,-1f64);}
pub fn bass_gate(end:f64,landing:f64)->f64 {return m.min(0.31f64,end-landing);}
pub fn pulses(s:Section)->List<f64> {
    return [s.end-0.25f64,s.end-0.5f64,s.end-0.75f64,s.end-1f64].filter(fn(t)=>t>=s.turn);
}
pub fn free(beat:f64,time:f64,delay:f64,melody:List<Event>,anchors:List<f64>)->Bool {
    let at=time+delay;
    let distance=foldl(anchors,1e6f64,fn(t)=>fn(d)=>m.min(d,m.abs(t-beat)));
    return distance>=0.16f64 && (length(melody)==0 || m.abs(melody.at_or(nearest(melody,at),empty()).time-at)>0.07f64);
}
record Pad {anchor:f64,every:f64,length:f64,offset:f64,}
pub fn pad(tones:List<f64>,low:f64,high:f64,top:f64,meter:f64)->Pad {
    let anchor=if length(tones)>0 {pitch(tones,m.min(high,top+4f64),low,high,top)} else {top};
    return Pad{anchor:anchor,every:m.min(2f64,meter),length:m.min(1.7f64,meter),offset:m.min(0.25f64,meter/4f64)};
}

record Coincidence {beat:f64,otherBeat:f64,milliseconds:f64,}
record Pair {count:u32,examples:List<Coincidence>,}
pub fn pairs(a:List<Event>,b:List<Event>,window:f64)->Pair {
    var count:u32=0;
    var examples:Buffer<Coincidence>=Buffer.empty();
    for e in a {
        let hit=b.at_or(nearest(b,e.time),empty());
        let delta=hit.time-e.time;
        let ok=e.velocity>=0.55f64 && hit.velocity>=0.55f64 && m.abs(delta)<=window;
        if ok && count<16 {examples=examples.push(Coincidence{beat:e.beat,otherBeat:hit.beat,milliseconds:delta*1000f64});}
        count=if ok {count+1} else {count};
    }
    return Pair{count:count,examples:examples.freeze()};
}
pub fn slice(notes:List<Event>,first:f64,last:f64)->List<Event> {
    return notes.filter(fn(e)=>e.time>=first && e.time<last);
}
pub fn crossing(notes:List<Event>,at:f64)->List<f64> {
    return notes.filter(fn(e)=>e.time<at && e.time+e.gate>at).map(fn(e)=>e.midi);
}
pub fn levels(samples:List<f64>,prior:meters.Level)->meters.Level {return meters.level(samples,prior);}
pub fn rms(total:f64,count:f64)->f64 {return sqrt(total/count);}
record Band {low:f64,high:f64,energy:f64,}
record Block {state:Band,energy:List<f64>,}
pub fn band(samples:List<f64>,prior:Band,rate:f64)->Block {
    let coeff=r.coefficients(rate);
    var state:Band=prior;
    var sums:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in samples {
        if (i&1)==0 {
            let update=r.filter(x,samples.at_or(i+1,0f64),state.low,state.high,coeff.a,coeff.b);
            let total=state.energy+update.high*update.high;
            state=Band{low:update.low,high:update.high,energy:total};
            sums=sums.push(total);
        }
        i=i+1;
    }
    return Block{state:state,energy:sums.freeze()};
}
pub fn attacks(rows:List<Event>,start:f64,end:f64)->List<Event> {
    return slice(rows,start,end).filter(fn(e)=>e.velocity>0.25f64);
}
pub fn attack(time:f64,rate:f64,first:f64,frames:f64)->r.Shape_attack_0 {return r.attack(time,rate,first,frames);}
record Low {kickRms:f64,bassRms:f64,db:f64,defined:Bool,}
pub fn low(k0:f64,k1:f64,b0:f64,b1:f64,at:f64,to:f64)->Low {
    let k=k1-k0;
    let b=b1-b0;
    let ok=k>1e-15f64 && b>1e-15f64;
    return Low{kickRms:sqrt(k/(to-at)),bassRms:sqrt(b/(to-at)),defined:ok,db:if ok {10f64*m.log10(b/k)} else {0f64}};
}
pub fn preview(start:f64,end:f64)->f64 {return m.min(end,start+20f64);}
pub fn budget(end:f64,start:f64,rate:f64,count:f64,tracks:f64)->Bool {return r.budget(end,start,rate,count,tracks);}
record Take {lufs:f64,peak:f64,active:Bool,}
record Gain {factor:f64,peak:f64,}
record Match {target:f64,gains:List<Gain>,}
fn gain(t:Take,target:f64)->Gain {
    let factor=if t.active {m.pow(10f64,(target-t.lufs)/20f64)} else {1f64};
    return Gain{factor:factor,peak:t.peak*factor};
}
pub fn balance(takes:List<Take>,target:f64,ceiling:f64)->Match {
    let threshold=m.pow(10f64,ceiling/20f64);
    let common=foldl(takes,target,fn(t)=>fn(old)=>if t.active {m.min(old,r.ceiling(t.lufs,threshold,t.peak))} else {old});
    return Match{target:common,gains:takes.map(fn(t)=>gain(t,common))};
}
pub fn scale(samples:List<f64>,gain:f64)->List<f64> {return samples.map(fn(x)=>x*gain);}
