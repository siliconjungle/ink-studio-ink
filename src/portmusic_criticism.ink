module StudioMusicCriticism;
import "js_math.ink" as m;
import "js_number.ink" as n;
import "noise.ink" as noise;
import "portmusic_meters.ink" as meters;
import "portmusic_phrases.ink" as r;
import "portmusic_clock.ink" as clock;

record Note {beat:f64,duration:f64,velocity:f64,degree:f64,midi:f64,}
fn empty()->Note {return Note{beat:0f64,duration:0f64,velocity:0f64,degree:1f64,midi:-1f64};}
record Stats {occupied:f64,longestRest:f64,low:f64,high:f64,short:f64,long:f64,carry:f64,}
pub fn measure(rows:List<Note>,start:f64,end:f64,prior:f64)->Stats {
    var cursor:f64=m.min(end,m.max(start,prior));
    var used:f64=cursor-start;
    var rest:f64=0f64;
    var low:f64=1f64;
    var high:f64=0f64;
    var short:f64=f64_from_bits(9218868437227405312);
    var long:f64=0f64;
    var carry:f64=prior;
    for note in rows {
        rest=m.max(rest,note.beat-cursor);
        carry=note.beat+note.duration;
        cursor=m.min(end,carry);
        used=used+(cursor-note.beat);
        low=m.min(low,note.velocity);
        high=m.max(high,note.velocity);
        short=m.min(short,note.duration);
        long=m.max(long,note.duration);
    }
    return Stats{occupied:used/(end-start),longestRest:m.max(rest,end-cursor),low:low,high:high,short:short,long:long,carry:carry};
}
pub fn uniform(count:u32,velocity:List<f64>,duration:List<f64>)->Bool {
    return count>=6 && velocity.at_or(1,0f64)-velocity.at_or(0,0f64)<=0.16f64 &&
        duration.at_or(1,0f64)-duration.at_or(0,0f64)<=0.035f64;
}
fn difference(note:Note,first:Note)->f64 {
    return if note.midi>=0f64 && first.midi>=0f64 {note.midi-first.midi} else {note.degree-first.degree};
}
record Signature {bar:u32,at:f64,pitch:f64,}
pub fn signatures(notes:List<Note>,meter:f64,drum:Bool)->List<Signature> {
    var first:Note=empty();
    var prior:f64=-1f64;
    var out:Buffer<Signature>=Buffer.empty();
    for e in notes {
        let bar=floor(e.beat/meter);
        first=if bar!=prior {e} else {first};
        out=out.push(Signature{bar:n.uint32(bar),at:e.beat-bar*meter,pitch:if drum {0f64} else {difference(e,first)}});
        prior=bar;
    }
    return out.freeze();
}
record Run {first:u32,last:u32,count:u32,}
pub fn repeats(ids:List<String>)->List<Run> {
    var prev:String="";
    var start:u32=0;
    var i:u32=0;
    var out:Buffer<Run>=Buffer.empty();
    for id in ids.concat([""]) {
        let next=id!=prev || id=="";
        if next && i-start>=2 {out=out.push(Run{first:start+1,last:i,count:i-start});}
        start=if next {i} else {start};
        prev=id;
        i=i+1;
    }
    return out.freeze();
}
pub fn section(notes:List<Note>,a:f64,b:f64)->List<Note> {return notes.filter(fn(e)=>e.beat>=a && e.beat<b);}
pub fn bars(bar:f64,count:f64)->List<f64> {return [bar+1f64,bar+count];}
pub fn valid_ratio(a:f64,b:f64)->Bool {return clock.valid_ratio(a,b);}
pub fn level(values:List<f64>,prior:meters.Level)->meters.Level {return meters.level(values,prior);}
pub fn rms(power:f64,size:f64)->f64 {return meters.rms(power,size);}
pub fn preview(start:f64,total:f64)->f64 {return m.min(total,start+20f64);}
pub fn sample(at:f64,first:f64,end:f64)->f64 {return m.min(end,m.max(first,at));}
pub fn seconds(at:f64,rate:f64)->f64 {return at/rate;}
record Finding {first:f64,last:f64,uniform:Bool,local:String,}
record Span {first:f64,last:f64,id:String,beats:f64,onsets:u32,}
record Target {kind:String,rank:f64,first:f64,last:f64,finding:u32,}
fn target(i:u32,kind:String,lead:Bool,count:f64,first:f64,last:f64,order:f64)->Target {
    let dynamic=kind=="shape-dynamics";
    let rank=(if lead {6f64} else {0f64})+m.min(count,8f64)*2f64-order-(if dynamic {5f64} else {0f64});
    let a=if dynamic {first} else {if kind=="call-and-answer" && count>=4f64 {last-1f64} else {last}};
    return Target{kind:kind,rank:rank,first:a,last:last,finding:i};
}
pub fn targets(role:String,gain:f64,s:Span,findings:List<Finding>)->List<Target> {
    if role=="visual" || gain==0f64 || s.beats>256f64 || s.onsets>512 {return [];}
    var out:Buffer<Target>=Buffer.empty();
    var i:u32=0;
    for f in findings {
        let last=m.min(f.last,s.last);
        let count=last-m.max(f.first,s.first)+1f64;
        let eligible=(f.local=="" || f.local==s.id) && count>=1f64 && (f.uniform || last!=f.first);
        let kind=if f.uniform {"shape-dynamics"} else {if role=="percussion" {"break-and-fill"} else {
            if role=="bass" {"bass-anticipation"} else {"call-and-answer"}
        }};
        if eligible {out=out.push(target(i,kind,role=="lead",count,s.first,last,0f64));}
        if eligible && kind=="call-and-answer" {out=out.push(target(i,"held-response",role=="lead",count,s.first,last,1f64));}
        i=i+1;
    }
    return out.freeze();
}
record Rank {rank:f64,bar:u32,}
pub fn order(rows:List<Rank>)->List<u32> {
    let keys=rows.map_indexed(fn(i)=>fn(row)=>wrapping_shl(word_widen_u32_to_u64(n.uint32(24f64-row.rank)*8192+row.bar),32) |
        word_widen_u32_to_u64(i));
    return keys.sort().map(fn(k)=>word_narrow_u64_to_u32(k));
}
record Edit {index:u32,beat:f64,duration:f64,}
pub fn editable(rows:List<Note>,start:f64,end:f64)->List<Edit> {
    return rows.map_indexed(fn(i)=>fn(e)=>Edit{index:i,beat:e.beat-start,duration:m.min(e.duration,end-e.beat)});
}
record Window {start:f64,end:f64,answer:f64,size:f64,}
pub fn window(first:f64,last:f64,bar:f64,meter:f64,kind:String,a:f64,b:f64)->Window {
    let start=(first-bar-1f64)*meter;
    let end=(last-bar)*meter;
    return Window{start:start,end:end,answer:if kind=="call-and-answer" {end-meter} else {start},size:b-a};
}
pub fn indices(beats:List<f64>,a:f64,b:f64)->List<u32> {
    return beats.map_indexed(fn(i)=>fn(t)=>if t>=a && t<b {i+1} else {0}).filter(fn(i)=>i>0).map(fn(i)=>i-1);
}
record Change {index:u32,keep:Bool,beat:f64,duration:f64,velocity:f64,}
fn dynamics(notes:List<Note>,end:f64,i:u32,e:Note)->Change {
    let x=r.dynamics(f64_from_u32(length(notes)),f64_from_u32(i),
        r.Shape_dynamics_0{beat:e.beat,duration:e.duration,velocity:e.velocity},
        if i+1<length(notes) {notes.at_or(i+1,empty()).beat} else {end});
    return Change{index:i,keep:true,beat:e.beat,duration:x.duration,velocity:x.velocity};
}
fn response(i:u32,beat:f64,duration:f64,velocity:f64)->Change {
    return Change{index:i,keep:false,beat:beat,duration:duration,velocity:velocity};
}
pub fn shape(notes:List<Note>,start:f64,end:f64,kind:String,seed:u32)->List<Change> {
    if kind=="shape-dynamics" {return notes.map_indexed(fn(i)=>fn(e)=>dynamics(notes,end,i,e));}
    let width=end-start;
    let first=notes.at_or(0,empty());
    let last=notes.at_or(length(notes)-1,empty());
    let drum=kind=="break-and-fill";
    let opening=Change{index:0,keep:true,beat:m.min(first.beat,start+width*0.5f64),
        duration:m.min(first.duration,width*(if drum {0.12f64} else {0.25f64})),velocity:first.velocity};
    if drum {return [opening,response(length(notes),start+width*0.6875f64,width*0.035f64,0.36f64),
        response(length(notes),start+width*0.875f64,width*0.048f64,0.79f64)];}
    if kind=="bass-anticipation" {return [opening,response(0,start+width*0.875f64,width*0.09f64,0.63f64)];}
    let contrast=notes.map(fn(e)=>m.abs(difference(e,last)));
    let zero:u32=0;
    let high=foldl(contrast.map_indexed(fn(i)=>fn(x)=>i),zero,fn(i)=>fn(best)=>
        if contrast.at_or(i,0f64)>contrast.at_or(best,0f64) {i} else {best});
    let held=kind=="held-response";
    let draw=noise.fraction(noise.random_word(if seed==0 {1} else {seed},0));
    let pickup=start+width*(if draw>=0.5f64 {0.5625f64} else {if held {0.5f64} else {0.4375f64}});
    let finish=start+width*0.75f64;
    if held {return [response(high,pickup,finish-pickup,0.87f64),response(length(notes)-1,finish,width*0.21f64,0.69f64)];}
    return [response(high,pickup,width*0.055f64,0.88f64),response(1,start+width*0.625f64,width*0.08f64,0.67f64),
        response(length(notes)-1,finish,width*0.21f64,0.78f64)];
}
pub fn trim(duration:f64,first:f64,prior:f64)->f64 {return m.min(duration,first-prior);}
pub fn fits(events:f64,motifs:f64,notes:f64,within:f64,changed:f64)->Bool {
    return events<=512f64 && motifs<128f64 && notes-within+changed<=4096f64;
}
