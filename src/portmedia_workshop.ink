module StudioMediaWorkshop;
import "portmedia_core.ink" as core;
import "js_math.ink" as m;
import "js_number.ink" as num;
fn rounded(x:f64)->f64 {return core.decimal(x,1e8f64);}
record Note {beat:f64,duration:f64,transpose:f64,velocity:f64,}
record Cell {key:f64,velocity:f64,ordinal:u32,}
record Layout {ok:Bool,cells:List<Cell>,anchor:u32,frames:f64,budget:Bool,}
pub fn defaults(notes:List<Note>,root:f64)->List<f64> {
    var low:f64=0f64;
    var high:f64=127f64;
    for note in notes {low=m.max(low,-note.transpose);high=m.min(high,127f64-note.transpose);}
    let middle=m.min(high,m.max(low,root));
    var keys:Buffer<f64>=Buffer.empty();
    var previous:f64=-1f64;
    for x in [-5f64,0f64,5f64] {
        let key=m.min(high,m.max(low,middle+x));
        if key!=previous {keys=keys.push(key);}
        previous=key;
    }
    return keys.freeze();
}
pub fn fits(notes:List<Note>,key:f64)->Bool {
    var ok:Bool=true;
    for note in notes {if key+note.transpose<0f64 || key+note.transpose>127f64 {ok=false;}}
    return ok;
}
record Config {beats:f64,tempo:f64,rate:f64,root:f64,selected:f64,velocity:f64,gap:f64,source:f64,discovery:Bool,}
pub fn layout(notes:List<Note>,keys:List<f64>,velocities:List<f64>,tails:List<f64>,config:Config)->Layout {
    var key:f64=keys.at_or(0,0f64);
    var loud:f64=0f64;
    var ok:Bool=true;
    for k in keys {
        if !fits(notes,k) {ok=false;}
        if m.abs(k-config.root)<m.abs(key-config.root) {key=k;}
    }
    for v in velocities {loud=m.max(v,loud);}
    if config.selected>=0f64 {key=config.selected;}
    if config.velocity>=0f64 {loud=config.velocity;}
    let cells=matrix(keys,velocities);
    var chosen:u32=0;
    var i:u32=0;
    for row in cells {
        i=i+1;
        if row.key==key && row.velocity==loud {chosen=i;}
    }
    return complete(notes,tails,config,cells,chosen,ok);
}
fn matrix(keys:List<f64>,velocities:List<f64>)->List<Cell> {
    var cells:Buffer<Cell>=Buffer.empty();
    for k in keys {
        for index in core.indices(length(velocities)) {
            cells=cells.push(Cell{key:k,velocity:velocities.at_or(index,0f64),ordinal:index+1});
        }
    }
    return cells.freeze();
}
fn complete(notes:List<Note>,tails:List<f64>,config:Config,cells:List<Cell>,chosen:u32,ok:Bool)->Layout {
    var last:f64=0f64;
    for note in notes {last=m.max(last,note.beat+note.duration);}
    var release:f64=0f64;
    for tail in tails {release=m.max(release,tail);}
    let candidates=f64_from_u32(length(tails));
    let duration=m.max(config.beats*60f64/config.tempo,last*60f64/config.tempo+release+(if config.discovery {0.12f64} else {0.025f64}));
    let frames=ceil(duration*config.rate);
    let size=candidates*f64_from_u32(length(cells));
    let budget=if config.discovery {release<=6f64 && size<=112f64 && frames*size*2f64<=22e6f64 && (frames/config.rate+config.gap)*candidates<=90f64}
        else {size<=72f64 && frames*size*2f64<=14e6f64 && duration*candidates+config.source+(candidates+1f64)*config.gap<=90f64};
    return Layout{ok:ok,cells:cells,anchor:chosen,frames:frames,budget:budget};
}
record Scale {peak:f64,power:f64,}
pub fn measure(data:List<f64>,previous:Scale)->Scale {
    var peak:f64=previous.peak;
    var power:f64=previous.power;
    for x in data {peak=m.max(peak,m.abs(x));power=power+x*x;}
    return Scale{peak:peak,power:power};
}
record Level {peak:f64,rms:f64,gain:f64,audible:Bool,normal:f64,}
pub fn level(state:Scale,size:f64,matched:Bool,target:f64)->Level {
    let rms=sqrt(state.power/m.max(1f64,size));
    let gain=if matched && rms>1e-9f64 {m.max(0.25f64,m.min(5f64,core.gain(target)/rms))} else {1f64};
    return Level{peak:state.peak,rms:rms,gain:gain,audible:rms>1e-5f64 && state.peak>2e-5f64,normal:1f64/m.max(1f64,state.peak)};
}
pub fn scale(data:List<f64>,gain:f64)->List<f64> {return data.map(fn(x)=>x*gain);}
pub fn headroom(peaks:List<f64>)->f64 {
    var peak:f64=1e-9f64;
    for x in peaks {peak=m.max(peak,x);}
    return m.min(1f64,core.gain(-2f64)/peak);
}
record Print {bars:f64,length:f64,midi:List<f64>,velocity:List<f64>,}
pub fn probe(notes:List<Note>,key:f64,velocity:f64,tempo:f64,frames:f64,rate:f64)->Print {
    let bars=ceil((frames+1f64)/rate*tempo/240f64);
    return Print{bars:bars,length:4f64*bars,midi:notes.map(fn(x)=>x.transpose+key),velocity:notes.map(fn(x)=>rounded(x.velocity*velocity))};
}
record Gate {start:f64,duration:f64,}
record Event {startSample:f64,gateSamples:f64,}
pub fn times(events:List<Gate>,rate:f64)->List<Event> {
    return events.map(fn(x)=>Event{startSample:ceil(x.start*rate-1e-7f64),gateSamples:num.round(x.duration*rate)});
}
pub fn frames(duration:f64,rate:f64)->f64 {return m.max(1f64,ceil(duration*rate));}

pub fn release_time(tail:f64,env:f64,requested:f64)->f64 {return m.max(m.max(0.5f64,requested),m.max(tail,env));}
record Held {beats:f64,frames:f64,}
pub fn held(gate:f64,release:f64,rate:f64)->Held {
    return Held{beats:m.max(1f64,gate),frames:ceil((gate+release+0.1f64)*rate)};
}
pub fn trim(samples:List<f64>,gate:f64,rate:f64,peak:f64)->f64 {
    let total=wrapping_shr(length(samples),1);
    var end:f64=ceil(gate*rate);
    var i:u32=0;
    for x in samples {
        if m.abs(x)>=peak*0.001f64 {end=m.max(end,f64_from_u32(wrapping_shr(i,1)+1));}
        i=i+1;
    }
    return m.min(end+ceil(rate*0.015f64),f64_from_u32(total));
}
pub fn tail_start(events:List<Event>,frames:f64)->f64 {
    var last:f64=0f64;
    for event in events {last=m.max(last,event.startSample+event.gateSamples);}
    return m.min(last,frames);
}
pub fn ceiling_db(peaks:List<f64>,ceiling:f64)->f64 {
    var peak:f64=1e-9f64;
    for value in peaks {peak=m.max(peak,value);}
    return m.min(18f64,20f64*m.log10(core.gain(ceiling)/peak));
}
record Anchor {silent:Bool,lufs:f64,headroom:f64,}
record Volume {db:f64,gain:f64,reported:f64,}
record Playback {audible:Bool,common:f64,levels:List<Volume>,}
fn volume(row:Anchor,common:f64)->Volume {
    let db=if row.silent {m.min(0f64,row.headroom)} else {common-row.lufs};
    return Volume{db:db,gain:core.gain(db),reported:rounded(db)};
}
pub fn playback(rows:List<Anchor>,target:f64)->Playback {
    var common:f64=target;
    var audible:Bool=false;
    for row in rows {
        if !row.silent {common=m.min(common,row.lufs+row.headroom); audible=true;}
    }
    let value=common;
    return Playback{audible:audible,common:rounded(common),levels:rows.map(fn(row)=>volume(row,value))};
}
pub fn lufs(level:f64,db:f64)->f64 {return rounded(level+db);}
pub fn cut(first:f64,last:f64,rate:f64,frames:f64)->Bool {
    return first>=0f64 && first<frames && last>=first+ceil(rate*0.02f64) && last<=m.min(frames,first+6f64*rate);
}
pub fn gain(db:f64)->f64 {return core.gain(db);}
