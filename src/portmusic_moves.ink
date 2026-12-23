module StudioMusicMoves;
import "portmusic_phrases.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn eps()->f64 {return 1e-7f64;}
fn inside(x:f64,a:f64,b:f64)->Bool {return x>=a-eps() && x<b-eps();}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn delta(a:f64,b:f64)->f64 {return a-b;}
pub fn within(beats:List<f64>,a:f64,b:f64)->List<u32> {
    return beats.map_indexed(fn(i)=>fn(t)=>if inside(t,a,b) {i+1} else {0}).filter(fn(j)=>j>0).map(fn(j)=>j-1);
}
record Track {name:String,locked:Bool,}
pub fn support(tracks:List<Track>,lead:String)->List<String> {
    return tracks.filter(fn(t)=>t.name!=lead && !t.locked).map(fn(t)=>t.name);
}
record Window {from:f64,to:f64,}
record Opening {bars:f64,start:f64,end:f64,merit:f64,}
pub fn opening(from:f64,to:f64,meter:f64,exposed:Bool)->List<Opening> {
    let start=if exposed {from} else {m.max(0f64,from-meter)};
    return [0.5f64,1f64,1.5f64].map(fn(b)=>Opening{bars:b,start:start,end:m.min(to,from+meter*b),
        merit:1f64-m.abs(b-1f64)*0.22f64});
}
pub fn silence(rows:List<Window>,from:f64,to:f64)->List<Window> {
    // Grid positions are nonnegative. Sort by start, then scan the union
    // and emit only the uncovered holes.
    let low=rows.map_indexed(fn(i)=>fn(w)=>wrapping_shl(f64_bits(w.from),32) | word_widen_u32_to_u64(i)).sort();
    let empty=Window{from:0f64,to:0f64};
    let keys=low.map_indexed(fn(i)=>fn(k)=>(f64_bits(rows.at_or(word_narrow_u64_to_u32(k),empty).from)&18446744069414584320) |
        word_widen_u32_to_u64(i)).sort();
    var start:f64=from;
    var out:Buffer<Window>=Buffer.empty();
    for key in keys {
        let row=rows.at_or(word_narrow_u64_to_u32(low.at_or(word_narrow_u64_to_u32(key),0)),empty);
        let applies=row.to>start && row.from<to;
        if applies && row.from>start {out=out.push(Window{from:start,to:row.from});}
        start=if applies {m.max(start,row.to)} else {start};
    }
    if start<to {out=out.push(Window{from:start,to:to});}
    return out.freeze();
}
pub fn clip_action(beat:f64,size:f64,a:f64,b:f64)->u32 {
    if m.abs(beat-a)<=eps() && m.abs(beat+size-b)<=eps() {return 0;}
    return if beat+size<=a+eps() || beat>=b-eps() {1} else {2};
}
record Chord {beat:f64,tones:List<f64>,}
fn empty()->Chord {return Chord{beat:0f64,tones:[]};}
fn pc(x:f64)->f64 {return x-12f64*floor(x/12f64);}
fn has(tones:List<f64>,pitch:f64)->Bool {return foldl(tones,false,fn(v)=>fn(found)=>found || v==pc(pitch));}
pub fn current(chords:List<Chord>,at:f64)->u32 {
    return foldl(chords.map_indexed(fn(i)=>fn(c)=>if c.beat<=at+eps() {i+1} else {0}),0,fn(i)=>fn(last)=>if i>0 {i} else {last});
}
pub fn changes(chords:List<Chord>,index:u32,a:f64,b:f64)->List<Chord> {
    return [Chord{beat:a,tones:chords.at_or(index-1,empty()).tones}].concat(chords.filter(fn(c)=>c.beat>a+eps() && c.beat<b-eps()));
}
record Register {anchor:f64,low:f64,high:f64,scale:List<f64>,}
pub fn register(anchor:f64,low:f64,high:f64,width:f64,scale:List<f64>)->Register {
    return Register{anchor:anchor,low:if low<0f64 {m.max(0f64,anchor-width)} else {low},
        high:if high<0f64 {m.min(127f64,anchor+width)} else {high},scale:scale};
}
fn near(reg:Register,pitch:f64,tones:List<f64>)->List<f64> {
    let range=buffer_fill(128,0).freeze().map_indexed(fn(i)=>fn(x)=>f64_from_u32(i));
    let pool=range.filter(fn(v)=>v>=reg.low && v<=reg.high && has(tones,v) && has(reg.scale,v));
    let ranked=pool.map(fn(v)=>n.uint32(m.abs(v-pitch))*128+n.uint32(v)).sort();
    return ranked.map(fn(v)=>f64_from_u32(v&127));
}
record Note {beat:f64,duration:f64,midi:f64,velocity:f64,}
fn blank()->Note {return Note{beat:0f64,duration:0f64,midi:-1f64,velocity:0f64};}
record Path {notes:List<Note>,merit:f64,failure:f64,}
fn bass_path(reg:Register,first:f64,chords:List<Chord>,a:f64,b:f64,pedal:Bool)->Path {
    var prev:f64=first;
    var out:Buffer<Note>=Buffer.empty();
    var movement:f64=0f64;
    var failed:f64=-1f64;
    var i:u32=0;
    for c in chords {
        let pool=if i==0 || pedal {[first]} else {near(reg,prev,c.tones)};
        let previous=prev;
        let pitch=pool.filter(fn(x)=>pc(x)!=pc(previous)).at_or(0,pool.at_or(0,-1f64));
        let end=if pedal {b} else {chords.at_or(i+1,Chord{beat:b,tones:[]}).beat};
        let row=Note{beat:c.beat-a,duration:(end-c.beat)*(if pedal {1f64} else {0.83f64}),
            midi:pitch,velocity:if i==0 {0.76f64} else {0.64f64}};
        if !pedal || i==0 {out=out.push(row);}
        failed=if failed<0f64 && pitch<0f64 {c.beat} else {failed};
        movement=movement+m.abs(prev-pitch);
        prev=pitch;
        i=i+1;
    }
    let over=f64_from_u32(length(chords.filter(fn(c)=>!has(c.tones,first))));
    return Path{notes:out.freeze(),merit:r.bass_merit(pedal,over,first,reg.anchor,movement),failure:failed};
}
record Paths {available:Bool,paths:List<Path>,}
pub fn bass(reg:Register,chords:List<Chord>,a:f64,b:f64,pedal:Bool)->Paths {
    let pitches=near(reg,reg.anchor,chords.at_or(0,empty()).tones);
    let first=pitches.filter(fn(x)=>pedal || x!=reg.anchor);
    let limit=if length(first)>5 {5} else {length(first)};
    return Paths{available:length(pitches)>0,paths:buffer_fill(limit,0).freeze().map_indexed(fn(i)=>fn(dummy)=>
        bass_path(reg,first.at_or(i,0f64),chords,a,b,pedal))};
}
pub fn anchor(midi:f64,lead:f64,inner:Bool)->f64 {
    if midi>=0f64 {return midi;}
    return if inner {m.max(42f64,m.min(76f64,lead-9f64))} else {m.max(0f64,lead-7f64)};
}
pub fn bounded(reg:Register)->f64 {return m.max(reg.low,m.min(reg.high,reg.anchor));}
record Force {at:f64,hold:f64,resolve:f64,delay:f64,merit:f64,}
fn resolutions(reg:Register,c:Chord,prior:Chord,delay:f64)->List<Force> {
    let pool=near(reg,reg.anchor,prior.tones).filter(fn(x)=>!has(c.tones,x));
    var out:Buffer<Force>=Buffer.empty();
    for hold in pool {
        let pitch=[hold-1f64,hold-2f64,hold+1f64,hold+2f64].filter(fn(x)=>x>=reg.low && x<=reg.high &&
            has(c.tones,x) && has(reg.scale,x)).at_or(0,-1f64);
        if pitch>=0f64 {out=out.push(Force{at:c.beat,hold:hold,resolve:pitch,delay:delay,merit:0.94f64-m.abs(hold-reg.anchor)*0.025f64});}
    }
    return out.freeze();
}
pub fn suspension(reg:Register,chords:List<Chord>,a:f64,b:f64,requested:f64)->List<Force> {
    var out:Buffer<Force>=Buffer.empty();
    var i:u32=0;
    var count:u32=0;
    for c in chords {
        let stop=m.min(b,chords.at_or(i+1,Chord{beat:b,tones:[]}).beat);
        let delay=m.min(requested,(stop-c.beat)*0.55f64);
        if count<4 && i!=0 && inside(c.beat,a+eps()*2f64,b) && delay>=0.125f64 {
            for force in resolutions(reg,c,chords.at_or(i-1,empty()),delay) {
                if count<4 {out=out.push(force);}
                count=count+1;
            }
        }
        i=i+1;
    }
    return out.freeze();
}
record Line {notes:List<Note>,opposite:f64,merit:f64,}
pub fn contrary(reg:Register,chords:List<Chord>,lead:List<Note>,a:f64,b:f64,shift:f64)->Line {
    var out:Buffer<Note>=Buffer.empty();
    var pitch:f64=reg.anchor+shift;
    var opposite:f64=0f64;
    var i:u32=0;
    var ok:Bool=true;
    for note in lead {
        let target=chords.at_or(current(chords,note.beat)-1,empty());
        let dir=m.sign(note.midi-lead.at_or(i-1,note).midi);
        let previous=pitch;
        let candidate=near(reg,pitch,target.tones).filter(fn(x)=>x<note.midi-1f64 && (dir==0f64 || dir*(x-previous)<0f64)).at_or(0,-1f64);
        let duration=m.min(0.54f64,m.min(lead.at_or(i+1,Note{beat:b,duration:0f64,midi:0f64,velocity:0f64}).beat-note.beat,b-note.beat));
        ok=ok && candidate>=0f64 && duration>=0.062499995f64;
        if ok {out=out.push(Note{beat:note.beat-a,duration:duration,midi:candidate,velocity:0.51f64});}
        opposite=if ok && dir!=0f64 {opposite+1f64} else {opposite};
        pitch=candidate;
        i=i+1;
    }
    return Line{notes:out.freeze(),opposite:opposite,merit:0.55f64+m.min(0.36f64,opposite*0.08f64)};
}

record Event {beat:f64,time:f64,gate:f64,choke:f64,}
fn stop(e:Event)->f64 {return m.min(e.time+e.gate,e.choke);}
pub fn slots(a:f64,b:f64)->List<Window> {
    let first=n.negate(floor(n.negate(a)));
    let count=n.uint32(m.max(0f64,floor(b+eps()-first)));
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>Window{from:first+f64_from_u32(i),to:first+f64_from_u32(i)+1f64});
}
pub fn gap(fixed:List<Event>,support:List<Event>,a:f64,b:f64)->Bool {
    return length(fixed.filter(fn(e)=>e.time<b-eps() && stop(e)>a+eps()))==0 && length(support.filter(fn(e)=>e.time<b-eps() && stop(e)>a+eps()))>0;
}
pub fn rest_merit(index:f64)->f64 {return 0.94f64-index*0.035f64;}
pub fn hook_end(a:f64,b:f64,meter:f64)->f64 {return m.min(b,a+meter*1.5f64);}
pub fn handoffs(size:u32)->List<u32> {let choices:List<u32>=[2,3,5];return choices.filter(fn(x)=>x<=size);}
pub fn last(lead:List<Note>,count:u32,b:f64)->f64 {
    return if count<length(lead) {lead.at_or(count,blank()).beat} else {m.min(b,lead.at_or(count-1,blank()).beat+0.5f64)};
}
record Hit {beat:f64,duration:f64,velocity:f64,}
fn hit(lead:List<Note>,count:u32,i:u32,end:f64)->Hit {
    let e=lead.at_or(i,blank());
    let next=if i+1==count {end} else {lead.at_or(i+1,blank()).beat};
    return Hit{beat:e.beat,duration:m.min(0.125f64,next-e.beat),velocity:clamp(0.93f64*e.velocity+0.08f64)};
}
pub fn handoff(lead:List<Note>,count:u32,end:f64)->List<Hit> {
    return buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>hit(lead,count,i,end));
}
pub fn hook_merit(count:f64)->f64 {return 0.92f64-m.abs(count-3f64)*0.075f64;}
pub fn prior(events:List<Event>,a:f64)->f64 {
    return foldl(events.filter(fn(e)=>e.beat<a),0f64,fn(e)=>fn(last)=>m.max(last,e.time+e.gate));
}
pub fn release(e:Event)->f64 {return stop(e);}
pub fn gaps(rows:List<Window>,a:f64,b:f64,carry:f64)->List<Window> {
    var prior:f64=m.max(a,carry);
    var out:Buffer<Window>=Buffer.empty();
    for row in rows {
        if row.from-prior>0.34f64 {out=out.push(Window{from:prior,to:row.from});}
        prior=m.max(prior,row.to);
    }
    if b-prior>0.34f64 {out=out.push(Window{from:prior,to:b});}
    return out.freeze();
}
pub fn answers(gaps:List<Window>,fraction:f64)->List<Hit> {
    let count=if length(gaps)>6 {6} else {length(gaps)};
    var out:Buffer<Hit>=Buffer.empty();
    for i in buffer_fill(count,0).freeze().map_indexed(fn(i)=>fn(x)=>i) {
        let w=gaps.at_or(i,Window{from:0f64,to:0f64});
        let v=if i==0 {0.74f64} else {if (i&1)==1 {0.52f64} else {0.63f64}};
        out=out.push(Hit{beat:w.from+(w.to-w.from)*fraction,duration:0.085f64,velocity:v});
    }
    return out.freeze();
}
pub fn fits(hits:List<Hit>,b:f64)->List<Hit> {return hits.filter(fn(h)=>h.beat+h.duration<b-eps());}
pub fn windows(hits:List<Hit>)->List<Window> {return hits.map(fn(h)=>Window{from:h.beat-0.085f64,to:h.beat+h.duration});}
pub fn answer_merit(count:f64,fraction:f64)->f64 {return 0.87f64+m.min(0.08f64,count*0.026f64)-m.abs(fraction-0.57f64)*0.29f64;}
pub fn retained(beat:f64,duration:f64,start:f64,windows:List<Window>,drops:List<f64>)->f64 {
    let at=start+beat;
    let skip=foldl(drops,false,fn(x)=>fn(found)=>found || m.abs(x-at)<0.105f64);
    if skip || length(windows.filter(fn(w)=>inside(at,w.from,w.to)))>0 {return 0f64;}
    let next=windows.filter(fn(w)=>w.from>at+eps()).at_or(0,Window{from:f64_from_bits(9218868437227405312),to:0f64});
    return m.min(duration,next.from-at);
}

record Gesture {beat:f64,velocity:f64,delay:f64,gate:f64,tie:Bool,}
record Touch {index:u32,delay:f64,gate:f64,velocity:f64,art:Bool,}
pub fn native(clips:List<Window>,a:f64,b:f64)->Bool {
    return length(clips.filter(fn(w)=>w.from<b && w.from+w.to>a))>0;
}
pub fn touches(notes:List<Gesture>,origin:f64,a:f64,b:f64,prior:u32,profile:r.Shape_gesture_0,accents:List<f64>)->List<Touch> {
    var changed:u32=prior;
    var i:u32=0;
    var out:Buffer<Touch>=Buffer.empty();
    for note in notes {
        let next=notes.at_or(i+1,Gesture{beat:0f64,velocity:0f64,delay:0f64,gate:0f64,tie:false});
        let apply=inside(origin+note.beat,a,b) && !note.tie && !next.tie && changed<6;
        let k=rem_or(changed,3,0);
        let play=r.gesture(note.delay,note.gate,f64_from_u32(changed),profile);
        if apply {out=out.push(Touch{index:i,delay:play.delay,gate:play.gate,
            velocity:clamp(note.velocity*accents.at_or(k,1f64)),art:k==1 && !profile.play});}
        changed=if apply {changed+1} else {changed};
        i=i+1;
    }
    return out.freeze();
}
pub fn gesture_merit(changed:f64,preferred:Bool)->f64 {
    return if preferred {0.99f64} else {0.78f64+m.min(0.08f64,changed*0.02f64)};
}

record Silence {from:f64,to:f64,all:Bool,parts:List<String>,}
record Cut {from:f64,to:f64,part:String,}
record MapEdit {cuts:List<Cut>,members:List<String>,kept:List<u32>,}
fn includes(names:List<String>,key:String)->Bool {
    return foldl(names,false,fn(name)=>fn(ok)=>ok || name==key);
}
pub fn map_edit(parts:List<String>,tracks:List<String>,rows:List<Silence>,landmarks:List<String>,id:String,a:f64,b:f64)->MapEdit {
    var out:Buffer<Cut>=Buffer.empty();
    for part in parts {
        let selected=rows.filter(fn(w)=>w.all || includes(w.parts,part)).map(fn(w)=>Window{from:w.from,to:w.to});
        for w in silence(selected,a,b) {out=out.push(Cut{from:w.from,to:w.to,part:part});}
    }
    let keys=landmarks.map_indexed(fn(i)=>fn(k)=>if k!=id {i+1} else {0}).filter(fn(i)=>i>0).map(fn(i)=>i-1);
    return MapEdit{cuts:out.freeze(),members:parts.filter(fn(p)=>includes(tracks,p)),kept:keys};
}
record Entry {parts:List<String>,marker:String,choices:List<Opening>,}
pub fn entrances(tracks:List<Track>,lead:String,pulse:String,free:Bool,a:f64,b:f64,meter:f64,exposing:Bool)->Entry {
    let parts=if exposing {support(tracks,lead)} else {if pulse!="" && free {[pulse]} else {[]}};
    let marker=if exposing {"ensemble-entry"} else {"pulse-entry"};
    return Entry{parts:parts,marker:marker,choices:opening(a,b,meter,exposing)};
}
pub fn hash(units:List<u32>)->u32 {
    let start:u32=2166136261;
    return foldl(units,start,fn(c)=>fn(h)=>(h^c)*16777619);
}
