module StudioMusicComposer;
import "portmusic_phrases.ink" as r;
import "js_math.ink" as m;
import "js_number.ink" as n;

pub fn seed(units:List<u32>)->u32 {let start:u32=2166136261;return foldl(units,start,fn(c)=>fn(old)=>(old^c)*16777619);}
record Section {bar:f64,bars:f64,beat:f64,end:f64,}
record Grid {sections:List<Section>,bars:f64,}
pub fn grid(bars:List<f64>,meter:f64)->Grid {
    var out:Buffer<Section>=Buffer.empty();
    var at:f64=0f64;
    for size in bars {
        out=out.push(Section{bar:at,bars:size,beat:at*meter,end:(at+size)*meter});
        at=at+size;
    }
    return Grid{sections:out.freeze(),bars:at};
}
record Slot {replace:Bool,local:Bool,}
record Span {source:u32,start:f64,end:f64,}
record Route {entries:List<u32>,spans:List<Span>,}
pub fn route(slots:List<Slot>,sections:List<Section>)->Route {
    var entries:Buffer<u32>=Buffer.empty();
    var base:u32=0;
    var index:u32=0;
    for slot in slots {
        base=if slot.replace {index} else {base};
        entries=entries.push(if slot.local {index+1} else {base});
        index=index+2;
    }
    let active=entries.freeze();
    var spans:Buffer<Span>=Buffer.empty();
    var i:u32=0;
    var start:f64=0f64;
    for s in sections {
        let source=active.at_or(i,0);
        let split=i+1>=length(active) || active.at_or(i+1,0)!=source;
        if split {spans=spans.push(Span{source:source,start:start,end:s.end});}
        start=if split {s.end} else {start};
        i=i+1;
    }
    return Route{entries:active,spans:spans.freeze()};
}
record Note {beat:f64,duration:f64,degree:f64,midi:f64,}
record Attack {event:u32,at:f64,}
record Pattern {valid:Bool,attacks:List<Attack>,}
fn attack(i:u32,events:List<Note>,bounds:r.Shape_repeats_1,origin:f64,size:f64)->Attack {
    let empty=Note{beat:0f64,duration:0f64,degree:0f64,midi:-1f64};
    let event=rem_or(i,length(events),0);
    let cycle=bounds.first+f64_from_u32(quot_or(i,length(events),0));
    let beat=events.at_or(event,empty).beat;
    return Attack{event:event,at:r.onset(origin,cycle,size,r.Shape_onset_0{beat:beat})};
}
pub fn expand(span:Span,origin:f64,size:f64,events:List<Note>,prior:f64)->Pattern {
    let bounds=r.repeats(origin,size,r.Shape_repeats_0{start:span.start,end:span.end});
    let count=bounds.repeats-bounds.first;
    let width=f64_from_u32(length(events));
    let valid=count*width+prior<=4608f64+(if bounds.first>0f64 {width} else {0f64});
    let limit=if valid {n.uint32(count*width)} else {0};
    let attacks=buffer_fill(limit,0).freeze().map_indexed(fn(i)=>fn(dummy)=>attack(i,events,bounds,origin,size));
    return Pattern{valid:valid,attacks:attacks};
}
record Clipped {event:u32,beat:f64,duration:f64,}
fn clipped(a:Attack,events:List<Note>,span:Span)->Clipped {
    let empty=Note{beat:0f64,duration:0f64,degree:0f64,midi:-1f64};
    let e=events.at_or(a.event,empty);
    let x=r.clip(a.at,r.Shape_clip_0{duration:e.duration},r.Shape_clip_1{start:span.start,end:span.end});
    return Clipped{event:a.event,beat:x.beat,duration:x.duration};
}
pub fn clip(span:Span,attacks:List<Attack>,events:List<Note>)->List<Clipped> {
    return attacks.map(fn(a)=>clipped(a,events,span));
}
record Pitch {event:u32,section:u32,beat:f64,duration:f64,end:f64,fixed:Bool,value:f64,}
pub fn write_notes(clips:List<Clipped>,events:List<Note>,sections:List<Section>,mode:List<f64>,register:f64,
    key:Bool,drums:Bool,root:f64)->List<Pitch> {
    let empty=Note{beat:0f64,duration:0f64,degree:0f64,midi:-1f64};
    var out:Buffer<Pitch>=Buffer.empty();
    var section:u32=0;
    for row in clips {
        if row.duration>=1e-5f64 {
            let e=events.at_or(row.event,empty);
            let index=e.degree-1f64;
            let octave=floor(index/f64_from_u32(length(mode)));
            let slot=n.uint32(index-octave*f64_from_u32(length(mode)));
            let step=mode.at_or(slot,0f64)+12f64*octave+register;
            let pitch=if drums {36f64} else {if e.midi>=0f64 {e.midi} else {if key {root+step} else {step}}};
            section=repeat_until(length(sections),section,fn(i)=>i+1>=length(sections) ||
                sections.at_or(i+1,Section{bar:0f64,bars:0f64,beat:0f64,end:0f64}).beat>row.beat,
                fn(k)=>fn(i)=>i+1);
            out=out.push(Pitch{event:row.event,section:section,beat:row.beat,duration:row.duration,end:row.beat+row.duration,
                fixed:key || drums || e.midi>=0f64,value:pitch});
        }
    }
    return out.freeze();
}
pub fn width(start:f64,end:f64)->f64 {return end-start;}
record Cue {time:f64,serial:f64,}
fn key(e:Cue,pass:u32,i:u32)->u64 {
    let raw=if e.time==0f64 {0} else {f64_bits(e.time)};
    let bits=if e.time<0f64 {raw ^ 18446744073709551615} else {raw ^ 9223372036854775808};
    let part=if pass==0 {word_widen_u32_to_u64(n.uint32(e.serial))} else {if pass==1 {bits & 4294967295} else {wrapping_shr(bits,32)}};
    return wrapping_shl(part,32) | word_widen_u32_to_u64(i);
}
fn radix(cues:List<Cue>,order:List<u32>,pass:u32)->List<u32> {
    let empty=Cue{time:0f64,serial:0f64};
    let keys=order.map_indexed(fn(i)=>fn(j)=>key(cues.at_or(j,empty),pass,i));
    return keys.sort().map(fn(k)=>order.at_or(word_narrow_u64_to_u32(k),0));
}
pub fn order(cues:List<Cue>)->List<u32> {
    let start=cues.map_indexed(fn(i)=>fn(c)=>i);
    return repeat_until(3,start,fn(s)=>false,fn(i)=>fn(s)=>radix(cues,s,i));
}

record Pin {direct:String,voice:String,from:String,pair:List<String>,global:Bool,}
record Lock {part:String,pin:u32,}
pub fn locks(pins:List<Pin>,parts:List<String>)->List<Lock> {
    var out:Buffer<Lock>=Buffer.empty();
    var i:u32=0;
    for p in pins {
        if p.direct!="" {out=out.push(Lock{part:p.direct,pin:i});}
        if p.voice!="" {out=out.push(Lock{part:p.voice,pin:i});}
        if p.from=="roughness" || p.from=="ratioFit" {
            let scope=if p.global {parts} else {p.pair};
            for key in scope {if key!=p.voice {out=out.push(Lock{part:key,pin:i});}}
        }
        i=i+1;
    }
    return out.freeze();
}
record Ref {part:String,section:String,}
pub fn select(cues:List<Ref>,part:String,section:String)->List<u32> {
    return cues.map_indexed(fn(i)=>fn(c)=>if c.part==part && c.section==section {i+1} else {0}).filter(fn(i)=>i!=0);
}
record Revision {target:u32,variation:Bool,update:Bool,}
pub fn revision(section:Bool,scoped:Bool,material:Bool,adopt:Bool,ops:Bool,seeded:Bool)->Revision {
    return Revision{target:if scoped {2} else {if section {1} else {0}},variation:!material && !adopt,update:ops || seeded};
}
pub fn preview(start:f64,total:f64)->f64 {return m.min(total,start+20f64);}
pub fn deltas(before:List<f64>,after:List<f64>)->List<f64> {
    return after.map_indexed(fn(i)=>fn(v)=>v-before.at_or(i,0f64));
}
