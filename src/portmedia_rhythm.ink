module StudioMediaRhythm;
import "portmedia_core.ink" as a;
import "portmedia_music.ink" as h;
import "portmedia_gesture.ink" as gestures;
import "portmedia_rhythmmath.ink" as f;
import "js_number.ink" as n;
import "js_math.ink" as m;
fn u(x:f64)->u32 {return a.idx(x);}
fn real(i:u32)->f64 {return f64_from_u32(i);}
fn get(xs:List<f64>,i:u32)->f64 {return xs.at_or(i,0f64);}
fn rounded(x:f64)->f64 {return a.decimal(x,1e9f64);}
fn clamp(x:f64)->f64 {return m.max(0f64,m.min(1f64,x));}
pub fn within(count:f64,added:f64,channels:f64,extra:f64)->Bool {return a.within(count,added,channels,extra);}
pub fn valid_event(seconds:f64,exact:Bool,same:Bool,agrees:Bool,kind:String)->Bool {return a.valid_event(seconds,exact,same,agrees,kind);}
pub fn valid_ratio(x:f64,y:f64)->Bool {return a.valid_ratio(x,y);}
pub fn midi(semitone:f64,octave:f64)->f64 {return h.midi(semitone,octave);}
pub fn valid_mode(steps:List<f64>)->Bool {return h.valid_mode(steps);}
pub fn valid_audio(rate:f64,channels:f64,size:f64)->Bool {return a.valid_audio(rate,channels,size);}
pub fn normalized(data:List<f64>)->Bool {return a.normalized(data);}
pub fn transient_size(rate:f64)->f64 {return a.transient_size(rate);}
pub fn synthesize(model:String,units:List<f64>,key:f64,p:gestures.Settings,room:f64)->gestures.Sound {
    return a.synthesize(model,units,key,p,room);
}
pub fn frames_for(rate:f64,duration:f64)->f64 {return a.frames_for(rate,duration);}
fn hash(units:List<f64>,seed:f64)->f64 {
    var state:f64=seed;
    for v in units {state=m.imul(n.bit_xor(state,v),16777619f64);}
    return n.unsigned_right(state,0f64);
}
pub fn hashes(text:List<List<f64>>,seed:f64)->List<f64> {return text.map(fn(row)=>hash(row,seed));}
// The host interns opaque score and request objects. The evaluator commits
// the next identity pair only after compilation succeeds.
record Cache {source:u32,requests:u32,}
record Dispatch {cache:Cache,compile:Bool,frame:Bool,fields:List<String>,}
pub fn dispatch(old:Cache,next:Cache,take:Bool,implicit:Bool,score:Bool)->Dispatch {
    let outputs=if score {["bindings","voices","events","analysis","beat"]} else {["beat","bar","phrase"]};
    return Dispatch{cache:next,compile:old.source!=next.source || (score && old.requests!=next.requests),
        frame:take && implicit,fields:outputs};
}

// Stable binary64 ordering by time and original ordinal.
fn order(values:List<f64>)->List<u32> {
    let entries=values.map_indexed(fn(i)=>fn(x)=>a.Entry{id:[i],fields:[],values:[]});
    let rows=values.map_indexed(fn(i)=>fn(x)=>a.Score{index:i,distance:x,distances:[]});
    let one:u32=1;
    let sorted=repeat_until(15,rows,fn(v)=>false,fn(k)=>fn(v)=>if wrapping_shl(one,k)<length(rows) {
        a.merge_scores(v,entries,wrapping_shl(one,k))} else {v});
    return sorted.map(fn(x)=>x.index);
}
record Played {time:f64,gate:f64,midi:f64,velocity:f64,art:u32,}
record Track {pad:u32,art:u32,rows:List<Played>,}
record Routed {time:f64,note:f64,duration:f64,velocity:f64,pad:u32,art:u32,}
pub fn route(tracks:List<Track>)->List<Routed> {
    var rows:Buffer<Routed>=Buffer.empty();
    for t in tracks {
        for x in t.rows {
            rows=rows.push(Routed{time:x.time,note:x.midi,duration:x.gate,velocity:x.velocity,pad:t.pad,art:if t.art==0 {x.art} else {t.art}});
        }
    }
    let list=rows.freeze();
    let empty=Routed{time:0f64,note:0f64,duration:0f64,velocity:0f64,pad:0,art:0};
    return order(list.map(fn(x)=>x.time)).map(fn(i)=>list.at_or(i,empty));
}
record Step {index:u32,suffix:List<f64>,every:u32,phase:u32,chance:f64,fill:u32,ranks:List<u32>,velocity:f64,tune:f64,
    v0:f64,v1:f64,t0:f64,t1:f64,}
record Fill {replace:Bool,first:u32,last:u32,steps:List<Step>,}
record Cycle {index:u32,fill:u32,prefix:List<f64>,}
record Hit {cycle:u32,step:u32,sub:u32,fill:u32,velocity:f64,tune:f64,}
record Decision {work:u32,issue:u32,hits:Buffer<Hit>,count:u32,}
fn trigger(s:Step,c:Cycle,seed:f64)->Bool {
    let cycle=real(c.index);
    let period=real(s.every);
    return cycle-floor(cycle/period)*period==real(s.phase) && hash(s.suffix,seed)/4294967296f64<s.chance &&
        (s.fill==0 || ((s.fill==2)==(c.fill>0)));
}
fn roll(s:Step,c:Cycle,sub:u32,fill:u32)->Hit {
    let count=length(s.ranks);
    let tune=f.ramp(real(sub),real(count),s.t0,s.t1);
    let velocity=f.ramp(real(sub),real(count),s.v0,s.v1);
    return Hit{cycle:c.index,step:s.index,sub:sub,fill:fill,velocity:if count>1 {clamp(s.velocity*velocity)} else {-1f64},
        tune:if tune==0f64 {100000f64} else {s.tune+tune}};
}
fn emit_steps(old:Decision,steps:List<Step>,c:Cycle,range:Fill,fill:u32,seed:f64)->Decision {
    var work:u32=old.work;
    var count:u32=old.count;
    var issue:u32=old.issue;
    var out:Buffer<Hit>=old.hits;
    for s in steps {
        if issue==0 {
            work=work+1;
            if work>262144 {issue=1;} else {
                if trigger(s,c,seed) {
                    var sub:u32=0;
                    for rank in s.ranks {
                        if fill!=0 || !range.replace || rank<range.first || rank>=range.last {
                            count=count+1;
                            if count>24576 {issue=2;} else {out=out.push(roll(s,c,sub,fill));}
                        }
                        sub=sub+1;
                    }
                }
            }
        }
    }
    return Decision{work:work,issue:issue,hits:out,count:count};
}
record Program {hits:List<Hit>,issue:u32,}
pub fn program(main:List<Step>,fills:List<Fill>,cycles:List<Cycle>)->Program {
    let empty=Fill{replace:false,first:0,last:0,steps:[]};
    var d:Decision=Decision{work:0,issue:0,hits:Buffer.empty(),count:0};
    for c in cycles {
        if d.issue==0 {
            let fill=fills.at_or(c.fill,empty);
            let seed=hash(c.prefix,2166136261f64);
            d=emit_steps(d,main,c,fill,0,seed);
            d=emit_steps(d,fill.steps,c,fill,c.fill,seed);
        }
    }
    return Program{hits:d.hits.freeze(),issue:d.issue};
}
record Pulse {pulse:Bool,route:u32,enabled:Bool,}
pub fn capture(rows:List<Pulse>)->List<u32> {
    var selected:Buffer<u32>=Buffer.empty();
    var i:u32=0;
    for p in rows {
        if p.pulse && p.route>0 && p.enabled {selected=selected.push(i);}
        i=i+1;
    }
    return selected.freeze();
}
record Edit {id:u32,action:u32,valid:Bool,}
record Write {key:u32,op:u32,replace:Bool,}
record Edited {issue:u32,rows:List<u32>,writes:List<Write>,}
pub fn edit(initial:List<u32>,ops:List<Edit>,size:u32)->Edited {
    var live:Buffer<u32>=buffer_fill(size,0);
    var rows:Buffer<u32>=Buffer.empty();
    var count:u32=0;
    for key in initial {count=count+1;live=live.set(key,count);rows=rows.push(key);}
    var issue:u32=0;
    for op in ops {
        if issue==0 {
            let position=live.at_or(op.id,0);
            if op.action==1 {
                if !op.valid || position!=0 {issue=1;} else {
                    count=count+1;
                    rows=rows.push(op.id);
                    live=live.set(op.id,count);
                }
            } else {
                if position==0 {issue=2;} else {
                    if !op.valid {issue=3;} else {
                        if op.action==2 {
                            rows=rows.set(position-1,0);
                            live=live.set(op.id,0);
                        }
                        if op.action==4 {issue=4;}
                    }
                }
            }
        }
    }
    var out:Buffer<u32>=Buffer.empty();
    for key in rows.freeze() {if key!=0 {out=out.push(key);}}
    return Edited{issue:issue,rows:out.freeze(),writes:edit_writes(ops)};
}

// RMS gates use the same onset detector as the instrument bank.
record Gate {relative:f64,floor:f64,hold:f64,max:f64,}
record Observation {start:f64,velocity:f64,duration:f64,}
fn rms(r:a.Recording,first:f64,end:f64)->f64 {
    var power:f64=0f64;
    let start=u(first)*r.channels;
    let count=u(end-first)*r.channels;
    for i in a.indices(count) {let x=get(r.samples,start+i);power=power+x*x;}
    return sqrt(power/m.max(1f64,real(count)));
}
fn observe_note(r:a.Recording,g:Gate,block:f64,start:f64,next:f64)->Observation {
    let end=m.min(next,start+ceil(g.max*r.rate));
    let envelope=a.indices(u(ceil((end-start)/block))).map(fn(i)=>rms(r,start+real(i)*block,m.min(end,start+real(i+1)*block)));
    var peak:f64=0f64;
    var i:f64=0f64;
    for x in envelope {if i*block<0.035f64*r.rate {peak=m.max(peak,x);}i=i+1f64;}
    let threshold=m.max(g.floor,peak*g.relative);
    let hold=ceil(g.hold*r.rate/block);
    var quiet:f64=0f64;
    var last:f64=end;
    i=0f64;
    for x in envelope {
        if quiet<hold {
            quiet=if x>=threshold {0f64} else {quiet+1f64};
            if quiet>=hold {last=start+(i+1f64-quiet)*block;}
        }
        i=i+1f64;
    }
    return Observation{start:start,velocity:m.max(1e-7f64,peak),duration:if peak>g.floor && last>start {last-start} else {0f64}};
}
record Observations {count:u32,notes:List<Observation>,}
pub fn observe(r:a.Recording,d:a.Detection,g:Gate)->Observations {
    let hits=a.transient_track(r,d);
    let block=f.block(r.rate);
    var starts:Buffer<f64>=Buffer.empty();
    for hit in hits {
        let before=rms(r,m.max(0f64,hit.sample-3f64*block),hit.sample);
        let after=rms(r,hit.sample,m.min(r.frames,hit.sample+3f64*block));
        if after>0f64 && (before<=g.floor || after>=0.65f64*before) {starts=starts.push(hit.sample);}
    }
    let points=starts.freeze();
    return Observations{count:length(hits),notes:points.map_indexed(fn(i)=>fn(x)=>observe_note(r,g,block,x,points.at_or(i+1,r.frames)))};
}
record Grid {step:f64,length:f64,cycles:f64,startBeat:f64,tolerance:f64,slots:f64,}
record Point {lane:u32,beat:f64,velocity:f64,gate:f64,until:Bool,}
record Measured {index:u32,lane:u32,beat:f64,slot:f64,cycle:f64,offset:f64,velocity:f64,gate:f64,stamp:f64,ordinal:u32,}
record Cell {slot:f64,offset:f64,accent:f64,gate:f64,}
record Lane {lane:u32,cells:List<Cell>,events:List<Measured>,}
record Groove {measured:List<Measured>,lanes:List<Lane>,outside:u32,unmatched:u32,issue:u32,duration:f64,}
pub fn slots(step:f64,size:f64)->f64 {
    let count=size/step;
    return if m.abs(count-n.round(count))<1e-8f64 && count<=512f64 {n.round(count)} else {0f64};
}
fn median(values:List<f64>,fallback:f64)->f64 {
    if length(values)==0 {return fallback;}
    let sorted=order(values);
    let mid=wrapping_shr(length(values),1);
    let x=get(values,sorted.at_or(mid,0));
    return if mid*2==length(values) {(get(values,sorted.at_or(mid-1,0))+x)/2f64} else {x};
}
fn empty_hit()->Measured {
    return Measured{index:0,lane:0,beat:0f64,slot:0f64,cycle:0f64,offset:0f64,velocity:0f64,gate:0f64,stamp:0f64,ordinal:0};
}
fn summarize(rows:List<Measured>,center:f64)->Cell {
    var gates:Buffer<f64>=Buffer.empty();
    var levels:Buffer<f64>=Buffer.empty();
    for x in rows {
        if x.velocity>0f64 {levels=levels.push(x.velocity);}
        if x.gate>0f64 {gates=gates.push(x.gate);}
    }
    let relative=median(levels.freeze(),center)/center;
    // Map keys canonicalize negative zero while measured events preserve it.
    return Cell{slot:0f64+rows.at_or(0,empty_hit()).slot,offset:rounded(median(rows.map(fn(x)=>x.offset),0f64)),
        accent:rounded(m.max(0.125f64,m.min(2f64,relative))),gate:rounded(median(gates.freeze(),-1f64))};
}
fn cells(rows:List<Measured>,center:f64)->List<Cell> {
    let indices=order(rows.map(fn(x)=>x.slot));
    var out:Buffer<Cell>=Buffer.empty();
    var group:Buffer<Measured>=Buffer.empty();
    var prior:f64= -1f64;
    for i in indices {
        let x=rows.at_or(i,empty_hit());
        if x.slot!=prior && prior>=0f64 {
            out=out.push(summarize(group.freeze(),center));
            group=Buffer.empty();
        }
        group=group.push(x);
        prior=x.slot;
    }
    out=out.push(summarize(group.freeze(),center));
    return out.freeze();
}
fn packed(x:Measured,index:u32)->Measured {
    return Measured{index:x.index,lane:x.lane,beat:rounded(x.beat),slot:x.slot,cycle:x.cycle,offset:rounded(x.offset),
        velocity:x.velocity,gate:rounded(x.gate),stamp:x.stamp,ordinal:index};
}
fn lane(rows:List<Measured>,id:u32)->Lane {
    var selected:Buffer<Measured>=Buffer.empty();
    var velocities:Buffer<f64>=Buffer.empty();
    for x in rows {
        if x.lane==id {
            selected=selected.push(x);
            if x.velocity>0f64 {velocities=velocities.push(x.velocity);}
        }
    }
    let raw=selected.freeze();
    let summary=cells(raw,median(velocities.freeze(),1f64));
    let list=raw.map_indexed(fn(i)=>fn(x)=>packed(x,i+1));
    let byOffset=order(list.map(fn(x)=>x.offset)).map(fn(i)=>list.at_or(i,empty_hit()));
    let sorted=order(byOffset.map(fn(x)=>x.stamp)).map(fn(i)=>byOffset.at_or(i,empty_hit()));
    return Lane{lane:id,cells:summary,events:sorted};
}
fn measure(p:Point,i:u32,g:Grid)->Measured {
    let x=f.placement(p.beat,g.startBeat,g.step,g.slots);
    let gate=if p.until {p.gate-p.beat} else {p.gate};
    return Measured{index:i,lane:p.lane,beat:p.beat,slot:x.slot,cycle:x.cycle,offset:x.offset,velocity:p.velocity,
        gate:gate,stamp:rounded(x.cycle*g.length+x.slot*g.step),ordinal:0};
}
record Scan {outside:u32,unmatched:u32,issue:u32,used:u32,ids:Buffer<u32>,seen:Buffer<Bool>,rows:Buffer<Measured>,}
fn feed(s:Scan,x:Measured,code:u32)->Scan {
    let fresh=code==0 && !s.seen.at_or(x.lane,false);
    let count=if fresh {s.used+1} else {s.used};
    let issue:u32=if code==1 {1} else {if count>32 {2} else {0}};
    return Scan{outside:if code==2 {s.outside+1} else {s.outside},unmatched:if code==3 {s.unmatched+1} else {s.unmatched},
        issue:issue,used:count,ids:if fresh {s.ids.push(x.lane)} else {s.ids},seen:if fresh {s.seen.set(x.lane,true)} else {s.seen},
        rows:if code==0 {s.rows.push(x)} else {s.rows}};
}
pub fn fit(points:List<Point>,g:Grid)->Groove {
    var s:Scan=Scan{outside:0,unmatched:0,issue:0,used:0,ids:Buffer.empty(),seen:buffer_fill(length(points),false),rows:Buffer.empty()};
    var i:u32=0;
    for p in points {
        if s.issue==0 {
            let x=measure(p,i,g);
            s=feed(s,x,point_status(x,g,p.until));
        }
        i=i+1;
    }
    let issue:u32=if s.used==0 && s.issue==0 {3} else {s.issue};
    let raw=s.rows.freeze();
    let lanes=s.ids.freeze().map(fn(id)=>lane(raw,id));
    return Groove{outside:s.outside,unmatched:s.unmatched,issue:issue,measured:raw.map(fn(x)=>packed(x,0)),lanes:lanes,duration:g.length*g.cycles};
}
fn point_status(x:Measured,g:Grid,until:Bool)->u32 {
    if !(x.beat>=-128f64 && x.beat<=1e6f64 && ((!until && x.gate== -1f64) || (x.gate>=1e-5f64 && x.gate<=64f64))) {return 1;}
    if x.cycle<0f64 || x.cycle>=g.cycles {return 2;}
    return if m.abs(x.offset)>g.tolerance+1e-8f64 {3} else {0};
}

record Attack {index:u32,beat:f64,sample:f64,until:f64,gate:f64,velocity:f64,cycle:u32,step:u32,sub:u32,}
record Raw {beat:f64,time:f64,gate:f64,until:f64,velocity:f64,cycle:u32,step:u32,sub:u32,}
pub fn scale_offsets(values:List<f64>,amount:f64)->List<f64> {return values.map(fn(x)=>rounded(x*amount));}
pub fn attacks(rows:List<Raw>,rate:f64)->List<Attack> {
    return rows.map_indexed(fn(i)=>fn(x)=>Attack{index:i,beat:rounded(x.beat),sample:f.frame(x.time,rate),
        until:if x.gate<0f64 {-1f64} else {m.max(f.frame(x.time,rate)+1f64,f.frame(x.until,rate))},
        gate:if x.gate<0f64 {-1f64} else {rounded(x.gate-rounded(x.beat))},velocity:x.velocity,cycle:x.cycle,step:x.step,sub:x.sub});
}
record Pitch {degree:Bool,value:f64,}
fn pitch(x:Pitch,root:f64,steps:List<f64>)->f64 {
    if !x.degree {return x.value;}
    let count=real(length(steps));
    let octave=floor((x.value-1f64)/count);
    return root+get(steps,u(x.value-1f64-octave*count))+12f64*octave;
}
pub fn pitches(rows:List<Pitch>,root:f64,steps:List<f64>,transpose:f64)->List<f64> {
    return rows.map(fn(x)=>pitch(x,root,steps)+transpose);
}
record Written {index:u32,beat:f64,duration:f64,midi:f64,velocity:f64,delay:f64,}
fn assigned(rows:List<Attack>,notes:List<f64>)->List<f64> {
    let sequence=order(rows.map(fn(x)=>(real(x.cycle)*66560f64+real(x.step))*32f64+real(x.sub)));
    var out:Buffer<f64>=buffer_fill(length(rows),0f64);
    var i:u32=0;
    for index in sequence {
        out=out.set(index,get(notes,i));
        i=if i+1==length(notes) {0} else {i+1};
    }
    return out.freeze();
}
pub fn span(length:f64,cycles:f64)->f64 {return rounded(length*cycles);}
pub fn voice(rows:List<Attack>,notes:List<f64>,times:List<f64>,origin:f64,size:f64,rate:f64)->List<Written> {
    let mapped=assigned(rows,notes);
    var out:Buffer<Written>=Buffer.empty();
    var i:u32=0;
    for row in rows {
        let next=if i+1<length(rows) {rows.at_or(i+1,row).beat} else {origin+size};
        let gate=if row.gate<0f64 {0.2f64} else {row.gate};
        let duration=rounded(m.min(gate,m.min(next-row.beat,origin+size-row.beat)));
        let delay=rounded((row.sample-0.125f64)/rate-get(times,i));
        out=out.push(Written{index:row.index,beat:rounded(row.beat-origin),duration:duration,midi:get(mapped,i),velocity:row.velocity,delay:delay});
        i=i+1;
    }
    return out.freeze();
}
record Trigger {index:u32,at:f64,end:f64,}
record Kit {start:f64,events:List<Trigger>,}
fn relative(rows:List<Attack>,start:f64)->List<Trigger> {
    return rows.map(fn(x)=>Trigger{index:x.index,at:x.sample-start,end:if x.until<=0f64 {-1f64} else {x.until-start}});
}
pub fn kit(rows:List<Attack>,start:f64,rate:f64)->Kit {
    var first:f64=f.frame(start,rate);
    for x in rows {first=m.min(first,x.sample);}
    return Kit{start:first,events:relative(rows,first)};
}
record Spot {index:u32,sample:f64,gain:f64,}
pub fn foley(rows:List<Attack>,gain:f64)->List<Spot> {
    var out:Buffer<Spot>=Buffer.empty();
    for x in rows {if x.velocity!=0f64 {out=out.push(Spot{index:x.index,sample:x.sample,gain:gain*x.velocity});}}
    return out.freeze();
}
record Voice {slice:u32,note:u32,velocity:f64,}
pub fn revoice(rows:List<Voice>,swaps:List<u32>,count:u32,gain:f64)->List<Voice> {
    var i:u32=0;
    var out:Buffer<Voice>=Buffer.empty();
    for x in rows {
        out=out.push(Voice{slice:swaps.at_or(x.slice,x.slice),note:if count==0 {x.note} else {i},velocity:clamp(x.velocity*gain)});
        i=if i+1==count {0} else {i+1};
    }
    return out.freeze();
}
record Placement {cycle:u32,index:u32,}
record Repeated {rows:List<Placement>,work:u32,}
pub fn repeat_plan(counts:List<u32>,work:u32)->Repeated {
    var total:u32=work;
    var index:u32=0;
    var out:Buffer<Placement>=Buffer.empty();
    for count in counts {
        total=total+count;
        if total<=200000 {
            for i in a.indices(count) {out=out.push(Placement{cycle:index,index:i});}
        }
        index=index+1;
    }
    return Repeated{rows:out.freeze(),work:total};
}

fn edit_writes(ops:List<Edit>)->List<Write> {
    var writes:Buffer<Write>=Buffer.empty();
    var index:u32=0;
    for op in ops {
        if op.action==1 || op.action==3 {writes=writes.push(Write{key:op.id,op:index,replace:op.action==1});}
        index=index+1;
    }
    return writes.freeze();
}

// Resolve slice references once. Duplicate authored names are ambiguous,
// while numeric references always address the sorted hit list.
pub fn cut_indices(ids:List<u32>,requests:List<u32>,keys:u32)->List<u32> {
    var slots:Buffer<u32>=buffer_fill(keys,0);
    var pos:u32=1;
    let invalid=length(ids)+1;
    for id in ids {
        let next=if slots.at_or(id,0)==0 {pos} else {invalid};
        slots=slots.set(id,next);
        pos=pos+1;
    }
    let table=slots.freeze();
    return requests.map(fn(key)=>if key<keys {table.at_or(key,0)} else {key-keys+1});
}
record Fragment {part:u32,index:u32,}
record Assembly {rows:List<Fragment>,work:u32,issue:u32,}
pub fn assemble(counts:List<u32>,prior:u32)->Assembly {
    var work:u32=prior;
    var total:u32=0;
    var issue:u32=0;
    var out:Buffer<Fragment>=Buffer.empty();
    var part:u32=0;
    for size in counts {
        if issue==0 {
            total=total+size;
            work=work+size;
            if work>200000 {issue=1;} else {
                if total>24576 {issue=2;} else {
                    for i in a.indices(size) {out=out.push(Fragment{part:part,index:i});}
                }
            }
        }
        part=part+1;
    }
    return Assembly{rows:out.freeze(),work:work,issue:issue};
}
record Window {first:u32,last:u32,}
pub fn visible(rows:List<Placement>,windows:List<Window>)->List<Placement> {
    var out:Buffer<Placement>=Buffer.empty();
    for row in rows {
        let range=windows.at_or(row.cycle,Window{first:0,last:0});
        if row.index>=range.first && row.index<range.last {out=out.push(row);}
    }
    return out.freeze();
}
pub fn slice_ids(paths:List<List<f64>>,reversed:List<List<f64>>)->List<List<f64>> {
    return paths.map_indexed(fn(i)=>fn(path)=>[hash(path,2166136261f64),hash(reversed.at_or(i,[]),2166136261f64)]);
}
