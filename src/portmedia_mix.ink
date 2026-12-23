module StudioMediaMix;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as n;
pub fn valid_audio(rate:f64,channels:f64,length:f64)->Bool {return core.valid_audio(rate,channels,length);}
pub fn normalized(samples:List<f64>)->Bool {return core.normalized(samples);}
pub fn valid_ratio(x:f64,y:f64)->Bool {return core.valid_ratio(x,y);}
record Reference {frames:f64,events:u32,map:Bool,}
pub fn reference(size:f64,channels:f64,table:Bool,has_map:Bool)->Reference {
    return Reference{frames:size/channels,events:if table {1} else {0},map:has_map};
}
pub fn valid_dry(size:f64,channels:f64,frames:f64)->Bool {return channels<=2f64 && size/channels==frames;}
pub fn frame_count(seconds:f64,rate:f64)->f64 {return n.round(seconds*rate);}
pub fn range_ok(first:f64,end:f64,frames:f64,rate:f64,count:f64)->Bool {
    let seconds=(end-first)/rate;
    return seconds<=15f64 && seconds*count<=90f64 && frames*count<=16000000f64;
}
record Span {at:f64,end:f64,}
pub fn included(rows:List<Span>,first:f64,end:f64,muted:Bool)->List<u32> {
    var i:u32=0;
    var out:Buffer<u32>=Buffer.empty();
    for row in rows {
        if !muted && row.at<end && row.end>first {out=out.push(i);}
        i=i+1;
    }
    return out.freeze();
}
record Block {offset:f64,stop:f64,source:f64,}
pub fn blocks(first:f64,end:f64,channels:f64)->List<Block> {
    var out:Buffer<Block>=Buffer.empty();
    for i in core.indices(core.idx(ceil((end-first)/16384f64))) {
        let at=first+f64_from_u32(i)*16384f64;
        out=out.push(Block{offset:at*channels,stop:m.min(end,at+16384f64)*channels,source:(at-first)*2f64});
    }
    return out.freeze();
}
record Wet {mix:List<f64>,stem:List<f64>,}
pub fn layer(data:List<f64>,mix:List<f64>,stem:List<f64>,db:f64)->Wet {
    let gain=core.gain(db);
    let scaled=data.map(fn(x)=>x*gain);
    return Wet{mix:mix.map_indexed(fn(i)=>fn(x)=>x+scaled.at_or(i,0f64)),
        stem:stem.map_indexed(fn(i)=>fn(x)=>x+scaled.at_or(i,0f64))};
}
pub fn combine(dry:List<f64>,wet:List<f64>,mono:Bool)->List<f64> {
    return wet.map_indexed(fn(i)=>fn(x)=>dry.at_or(if mono {wrapping_shr(i,1)} else {i},0f64)+x);
}
pub fn peak(samples:List<f64>,previous:f64)->f64 {
    var level:f64=previous;
    for x in samples {level=m.max(level,m.abs(x));}
    return level;
}
pub fn headroom(peak:f64)->f64 {return 1f64/m.max(1f64,peak);}
pub fn scale(samples:List<f64>,gain:f64)->List<f64> {return samples.map(fn(x)=>x*gain);}
record Bake {frames:f64,channels:f64,protected_frames:f64,hz:f64,root:f64,}
record File {key:f64,take:u32,pitch:f64,attack:f64,hz:f64,mode:String,}
record Zone {files:List<File>,size:f64,issue:u32,}
pub fn note(x:f64)->f64 {return n.round(x);}
fn settings(take:Bake,index:u32,key:f64,pitch:f64)->File {
    return File{key:key,take:index,pitch:pitch,attack:m.min(take.protected_frames,take.frames-1f64),
        hz:if take.hz==0f64 {180f64} else {take.hz},mode:if take.hz==0f64 {"speech"} else {"tones"}};
}
fn problem(pitch:f64,total:f64,rows:f64)->u32 {
    if pitch< -2400f64 || pitch>2400f64 {return 1;}
    return if total>8000000f64 || rows>128f64 {2} else {0};
}
pub fn zone(low:f64,high:f64,takes:List<Bake>,duration:f64,cents:f64,size:f64,count:f64)->Zone {
    var files:Buffer<File>=Buffer.empty();
    var total:f64=size;
    var rows:f64=count;
    var issue:u32=0;
    for i in core.indices(core.idx(high-low+1f64)) {
        let key=low+f64_from_u32(i);
        var index:u32=0;
        for take in takes {
            let pitch=cents+(if take.root<0f64 {0f64} else {(key-take.root)*100f64});
            if issue==0 {
                total=total+m.max(1f64,n.round(take.frames*duration))*take.channels;
                rows=rows+1f64;
                issue=problem(pitch,total,rows);
            }
            files=files.push(settings(take,index,key,pitch));
            index=index+1;
        }
    }
    return Zone{files:files.freeze(),size:total,issue:issue};
}
pub fn zone_ok(low:f64,high:f64,used:f64)->Bool {return high>=low && used+high-low+1f64<=96f64;}
// Select question defaults and merge ordered event streams by opaque handle.
pub fn plans(rows:List<u32>,fallback:u32)->List<u32> {return rows.map(fn(x)=>if x==0 {fallback} else {x});}
pub fn events(previous:List<u32>,incoming:List<u32>)->List<u32> {
    var values:Buffer<u32>=Buffer.empty();
    for row in previous {values=values.push(row);}
    for row in incoming {values=values.push(row);}
    return values.freeze();
}

record Grain {end:f64,scan:f64,extend:f64,}
pub fn grain(frames:f64,rate:f64,source_frames:f64,source_rate:f64)->Grain {
    let seconds=frames/rate;
    let source=source_frames/source_rate;
    return Grain{end:m.max(frames,ceil(source*rate)),scan:m.min(4f64,source/seconds),extend:m.max(0f64,seconds-source)};
}
pub fn instrument_input(rate:f64,channels:f64,samples:f64)->Bool {return core.instrument_input(rate,channels,samples);}
record Probe {start:f64,end:f64,beat:f64,duration:f64,release:f64,until:f64,}
record Schedule {bars:f64,frames:f64,probes:List<Probe>,}
pub fn schedule(tails:List<f64>,gates:List<f64>,rate:f64)->Schedule {
    var tail:f64=0.78f64;
    for t in tails {tail=m.max(tail,t);}
    var at:f64=0f64;
    var rows:Buffer<Probe>=Buffer.empty();
    for gate in gates {
        let next=at+ceil((gate+tail+0.12f64)*rate);
        let release=n.round(at+gate*rate);
        rows=rows.push(Probe{start:at,end:next,beat:core.decimal(at/rate*2f64,1e9f64),
            duration:core.decimal(gate*2f64,1e9f64),release:release,until:m.min(next,release+n.round(rate*0.22f64))});
        at=next;
    }
    let bars=if at<=6000000f64 && at/rate<=125f64 {ceil(at/rate/2f64)} else {0f64};
    return Schedule{bars:bars,frames:at,probes:rows.freeze()};
}
record Cell {low:f64,high:f64,from:f64,to:f64,art:u32,}
fn matches(row:Cell,key:f64,v:f64)->Bool {
    return key>=row.low && key<=row.high && v>=row.from && (v<row.to || row.to==1f64);
}
pub fn find_cell(rows:List<Cell>,key:f64,velocity:f64,art:u32,fallback:Bool)->u32 {
    var best:u32=0;
    var other:u32=0;
    var i:u32=1;
    for row in rows {
        if matches(row,key,velocity) {
            if best==0 && row.art==art {best=i;}
            if other==0 && row.art==0 {other=i;}
        }
        i=i+1;
    }
    return if best==0 && fallback {other} else {best};
}
pub fn audition_gain(peak:f64)->f64 {return m.min(1f64,0.91f64/m.max(0.00000001f64,peak));}
record Metrics {peak:f64,rms:f64,silent:Bool,}
pub fn measure(samples:List<f64>)->Metrics {
    var level:f64=0f64;
    var power:f64=0f64;
    for x in samples {
        level=m.max(level,m.abs(x));
        power=power+x*x;
    }
    return Metrics{peak:core.decimal(level,100000f64),rms:core.decimal(sqrt(power/m.max(1f64,f64_from_u32(length(samples)))),100000f64),
        silent:level<0.0003f64};
}
pub fn extent(first:f64,end:f64,channels:f64)->List<f64> {return [first*channels,end*channels];}
pub fn default_cases(size:u32,start:u32,limit:u32)->List<u32> {
    let count=if start+limit>size {size-start} else {limit};
    return core.indices(count).map(fn(i)=>start+i);
}

record Trigger {id:String,midi:f64,velocity:f64,gate:f64,}
pub fn defaults(root:f64,reference:f64)->List<Trigger> {
    let gate=m.min(4f64,reference);
    return [Trigger{id:"match",midi:root,velocity:0.82f64,gate:gate},
        Trigger{id:"low",midi:m.max(0f64,root-7f64),velocity:0.82f64,gate:gate},
        Trigger{id:"high",midi:m.min(127f64,root+7f64),velocity:0.82f64,gate:gate},
        Trigger{id:"soft",midi:root,velocity:0.3f64,gate:gate},
        Trigger{id:"held",midi:root,velocity:0.82f64,gate:m.min(5.25f64,gate*1.65f64)}];
}
record FitPlan {valid:Bool,anchor:u32,}
pub fn fit_plan(tails:List<f64>,cases:List<Trigger>,rate:f64,gap:f64,reference:f64)->FitPlan {
    var total:f64=reference;
    var anchor:u32=0;
    for tail in tails {
        var i:u32=0;
        for row in cases {
            total=total+row.gate+tail;
            if row.id=="match" {anchor=i;}
            i=i+1;
        }
    }
    let space=f64_from_u32(length(cases)*length(tails)+1)*gap;
    return FitPlan{valid:total+space<90f64 && total*rate<=3000000f64,anchor:anchor};
}
pub fn sample_count(seconds:f64,rate:f64,channels:f64)->f64 {
    return m.max(1f64,ceil(seconds*rate))*channels;
}
pub fn frequency(midi:f64)->f64 {return 440f64*m.pow(2f64,(midi-69f64)/12f64);}
pub fn salt(units:List<f64>)->f64 {
    var value:f64=2166136261f64;
    for x in units {value=m.imul(n.bit_xor(value,x),16777619f64);}
    return n.unsigned_right(value,0f64);
}
record MatchWindow {first:f64,end:f64,}
pub fn matching(size:f64,rate:f64,channels:f64,gate:f64)->MatchWindow {
    let first=m.min(size-1f64,n.round(gate*0.03f64*rate)*channels);
    let end=m.min(size,m.max(first+1f64,n.round(gate*rate)*channels));
    return MatchWindow{first:first,end:end};
}
pub fn power(samples:List<f64>,prior:f64)->f64 {
    var sum:f64=prior;
    for x in samples {sum=sum+x*x;}
    return sum;
}
pub fn matching_rms(window:MatchWindow,sum:f64)->f64 {return sqrt(sum/(window.end-window.first));}
pub fn adjust(active:f64,target:f64,candidate:Bool)->f64 {
    let desired=if target<0f64 {core.gain(-22f64)} else {target};
    return if candidate && active!=0f64 {m.max(0.2f64,m.min(6f64,desired/active))} else {1f64};
}
pub fn divide(samples:List<f64>,peak:f64)->List<f64> {return samples.map(fn(x)=>x/peak);}

record Place {transpose:f64,level:f64,roles:List<u32>,}
record Route {role:u32,transpose:f64,level:f64,}
record Appearance {place:u32,route:u32,rhythm:Bool,transpose:f64,level:f64,}
fn includes(values:List<u32>,key:u32)->Bool {
    var ok:Bool=false;
    for x in values {if x==key {ok=true;}}
    return ok;
}
pub fn appearances(places:List<Place>,routes:List<Route>)->List<Appearance> {
    var i:u32=0;
    var out:Buffer<Appearance>=Buffer.empty();
    for p in places {
        var j:u32=0;
        for r in routes {
            if includes(p.roles,r.role) {
                let level=m.max(0.001f64,m.min(2f64,core.decimal(r.level*p.level,100000000f64)));
                out=out.push(Appearance{place:i,route:j,rhythm:r.role==1,transpose:r.transpose+p.transpose,level:level});
            }
            j=j+1;
        }
        i=i+1;
    }
    return out.freeze();
}
record Grains {semitones:f64,root:f64,tune:f64,frames:f64,}
pub fn grains(target:f64,midi:f64,rate:f64,seconds:f64)->Grains {
    let offset=m.max(-36f64,m.min(36f64,target-midi));
    let shifted=midi+offset;
    let root=m.max(0f64,m.min(127f64,n.round(shifted)));
    return Grains{semitones:offset,root:root,tune:100f64*(root-shifted),frames:n.round(rate*seconds)};
}
pub fn texture_gain(samples:List<f64>,level:f64)->List<f64> {
    return samples.map(fn(x)=>0.78f64*x/level);
}
pub fn material_hash(units:List<f64>,seed:f64)->f64 {
    var h:f64=seed;
    for x in units {h=m.imul(n.bit_xor(h,x),16777619f64);}
    return n.unsigned_right(h,0f64);
}
