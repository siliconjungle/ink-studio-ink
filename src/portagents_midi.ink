module StudioMidiFile;
import "portmusic_live.ink" as music;

// The ABI passes four big-endian bytes per word. All offsets and range
// checks below use the actual byte length, excluding padding.
record File {words:List<u32>,size:u32,performance:Bool,ppq:u32,}
fn byte(f:File,i:u32)->u32 {
    return wrapping_shr(f.words.at_or(wrapping_shr(i,2),0),8*(3-(i&3)))&255;
}
fn pair(f:File,i:u32)->u32 {return byte(f,i)*256+byte(f,i+1);}
fn word(f:File,i:u32)->u32 {return pair(f,i)*65536+pair(f,i+2);}
record Number {at:u32,value:u32,error:String,}
fn variable(f:File,at:u32,end:u32)->Number {
    var value:u32=0;
    var cursor:u32=at;
    var done:Bool=false;
    var error:String="";
    for i in 0..4 {
        if !done {
            if cursor>=end {error="Truncated MIDI message";done=true;}
            else {
                let next=byte(f,cursor);
                cursor=cursor+1;
                value=value*128+(next&127);
                done=next<128;
            }
        }
    }
    return Number{at:cursor,value:value,error:if done {error} else {"Invalid MIDI variable-length value"}};
}
record Event {track:u32,tick:f64,channel:u32,kind:u32,first:u32,second:u32,order:u32,}
record Note {event:Event,beat:f64,velocity:f64,closed:Bool,endTick:f64,duration:f64,release:f64,}
record Score {notes:Buffer<Note>,controls:Buffer<Event>,tempos:Buffer<Event>,warnings:Buffer<Event>,
    noteCount:u32,controlCount:u32,tempoCount:u32,warnCount:u32,}
record Active {head:Buffer<u32>,tail:Buffer<u32>,links:Buffer<u32>,}
record Track {at:u32,tick:f64,running:u32,order:u32,active:Active,score:Score,error:String,}
fn failed(s:Track,error:String)->Track {
    return Track{at:s.at,tick:s.tick,running:s.running,order:s.order,active:s.active,score:s.score,error:error};
}
fn emptyScore()->Score {
    return Score{notes:Buffer.empty(),controls:Buffer.empty(),tempos:Buffer.empty(),warnings:Buffer.empty(),
        noteCount:0,controlCount:0,tempoCount:0,warnCount:0};
}
fn extra(s:Score,e:Event)->Score {
    let tempo=e.kind==81;
    let warning=e.kind==8||e.kind==9;
    let control=!tempo&&!warning;
    return Score{notes:s.notes,noteCount:s.noteCount,
        controls:if control {s.controls.push(e)} else {s.controls},
        tempos:if tempo {s.tempos.push(e)} else {s.tempos},
        warnings:if warning {s.warnings.push(e)} else {s.warnings},
        controlCount:if control {s.controlCount+1} else {s.controlCount},
        tempoCount:if tempo {s.tempoCount+1} else {s.tempoCount},
        warnCount:if warning {s.warnCount+1} else {s.warnCount}};
}
fn note(s:Score,row:Note,slot:u32)->Score {
    let add=slot==s.noteCount;
    return Score{notes:if add {s.notes.push(row)} else {s.notes.set(slot,row)},noteCount:if add {slot+1} else {s.noteCount},
        controls:s.controls,tempos:s.tempos,warnings:s.warnings,controlCount:s.controlCount,tempoCount:s.tempoCount,warnCount:s.warnCount};
}
// Notes of a given channel and pitch are released in arrival order.
// Link slots are local to the track. Zero denotes an empty queue.
fn enqueue(a:Active,key:u32,slot:u32)->Active {
    let last=a.tail.at_or(key,0);
    let links=if last==0 {a.links} else {a.links.set(last,slot)};
    return Active{head:if last==0 {a.head.set(key,slot)} else {a.head},tail:a.tail.set(key,slot),links:links.push(0)};
}
fn dequeue(a:Active,key:u32,slot:u32)->Active {
    let next=a.links.at_or(slot,0);
    return Active{head:a.head.set(key,next),tail:if next==0 {a.tail.set(key,0)} else {a.tail},links:a.links};
}
fn startNote(e:Event,ppq:u32)->Note {
    return Note{event:e,beat:e.tick/f64_from_u32(ppq),velocity:f64_from_u32(e.second)/127f64,
        closed:false,endTick:0f64,duration:0f64,release:0f64};
}
fn endNote(row:Note,e:Event,ppq:u32)->Note {
    return Note{event:row.event,beat:row.beat,velocity:row.velocity,closed:true,endTick:e.tick,
        duration:(e.tick-row.event.tick)/f64_from_u32(ppq),release:f64_from_u32(e.second)/127f64};
}
fn channel(f:File,s:Track,e:Event,base:u32)->Track {
    if e.kind!=8&&e.kind!=9 {
        if !f.performance {return s;}
        if s.score.controlCount>=32768 {return failed(s,"MIDI file exceeds its channel event budget");}
        return Track{at:s.at,tick:s.tick,running:s.running,order:s.order,active:s.active,score:extra(s.score,e),error:""};
    }
    let key=(e.channel-1)*128+e.first;
    if e.kind==9&&e.second>0 {
        let index=s.score.noteCount;
        if index>=16384 {return failed(s,"MIDI file exceeds its note budget");}
        return Track{at:s.at,tick:s.tick,running:s.running,order:s.order,active:enqueue(s.active,key,index-base+1),
            score:note(s.score,startNote(e,f.ppq),index),error:""};
    }
    let slot=s.active.head.at_or(key,0);
    if slot==0 {
        if !f.performance||s.score.warnCount>=128 {return s;}
        return Track{at:s.at,tick:s.tick,running:s.running,order:s.order,active:s.active,score:extra(s.score,e),error:""};
    }
    let index=base+slot-1;
    let row=s.score.notes.at_or(index,startNote(e,f.ppq));
    return Track{at:s.at,tick:s.tick,running:s.running,order:s.order,active:dequeue(s.active,key,slot),
        score:note(s.score,endNote(row,e,f.ppq),index),error:""};
}
record Chunk {track:u32,end:u32,base:u32,}
fn system(f:File,s:Track,c:Chunk,status:u32,pos:u32,tick:f64)->Track {
    if status!=240&&status!=247&&status!=255 {return failed(s,"Unsupported MIDI system message");}
    if status==255&&pos>=c.end {return failed(s,"Truncated MIDI message");}
    let kind=if status==255 {byte(f,pos)} else {0};
    let size=variable(f,if status==255 {pos+1} else {pos},c.end);
    if size.error!="" {return failed(s,size.error);}
    let stop=size.at+size.value;
    if stop>c.end {return failed(s,"Truncated MIDI system or meta event");}
    if kind==47&&size.value!=0 {return failed(s,"Invalid MIDI end of track");}
    if kind==81&&f.performance {
        if size.value!=3||s.score.tempoCount>=4096 {return failed(s,"Invalid MIDI tempo or tempo budget exceeded");}
        let micros=pair(f,size.at)*256+byte(f,size.at+2);
        if micros==0 {return failed(s,"MIDI tempo must be positive");}
        let event=Event{track:c.track,tick:tick,channel:0,kind:81,first:micros,second:0,order:s.order+1};
        return Track{at:stop,tick:tick,running:0,order:s.order+1,active:s.active,score:extra(s.score,event),error:""};
    }
    return Track{at:if kind==47 {c.end} else {stop},tick:tick,running:0,order:s.order+1,active:s.active,score:s.score,error:""};
}
fn message(f:File,c:Chunk,s:Track)->Track {
    if s.order>=1000000 {return failed(s,"MIDI file exceeds its message budget");}
    let delta=variable(f,s.at,c.end);
    if delta.error!="" {return failed(s,delta.error);}
    if delta.at>=c.end {return failed(s,"Truncated MIDI message");}
    let tick=s.tick+f64_from_u32(delta.value);
    let next=byte(f,delta.at);
    let status=if next>=128 {next} else {s.running};
    if status==0 {return failed(s,"MIDI running status has no channel message");}
    let pos=if next>=128 {delta.at+1} else {delta.at};
    if status>=240 {return system(f,s,c,status,pos,tick);}
    let kind=wrapping_shr(status,4);
    let single=kind==12||kind==13;
    if pos>=c.end {return failed(s,"Truncated MIDI message");}
    let first=byte(f,pos);
    if first>=128 {return failed(s,"MIDI channel parameters need seven-bit data");}
    if !single&&pos+1>=c.end {return failed(s,"Truncated MIDI message");}
    let second=if single {0} else {byte(f,pos+1)};
    if second>=128 {return failed(s,"MIDI channel parameters need seven-bit data");}
    let event=Event{track:c.track,tick:tick,channel:(status&15)+1,kind:kind,first:first,second:second,order:s.order+1};
    let step=Track{at:if single {pos+1} else {pos+2},tick:tick,running:status,order:s.order+1,
        active:s.active,score:s.score,error:""};
    return channel(f,step,event,c.base);
}
record Reader {at:u32,track:u32,order:u32,ends:Buffer<f64>,score:Score,error:String,}
fn error(s:Reader,reason:String)->Reader {
    return Reader{at:s.at,track:s.track,order:s.order,ends:s.ends,score:s.score,error:reason};
}
fn chunk(f:File,s:Reader)->Reader {
    let pos=s.at+8;
    if pos>f.size {return error(s,"Truncated MIDI chunk table");}
    let count=word(f,s.at+4);
    if count>f.size-pos {return error(s,"MIDI track extends past the file");}
    let end=pos+count;
    if word(f,s.at)!=0x4d54726b {
        return Reader{at:end,track:s.track,order:s.order,ends:s.ends,score:s.score,error:""};
    }
    let c=Chunk{track:s.track,end:end,base:s.score.noteCount};
    let active=Active{head:buffer_fill(2048,0),tail:buffer_fill(2048,0),links:buffer_fill(1,0)};
    let start=Track{at:pos,tick:0f64,running:0,order:s.order,active:active,score:s.score,error:""};
    let done=repeat_until(1000001,start,fn(t)=>t.at>=end||t.error!="",fn(i)=>fn(t)=>message(f,c,t));
    return Reader{at:end,track:s.track+1,order:done.order,ends:s.ends.push(done.tick),score:done.score,error:done.error};
}
record ResultData {error:String,ppq:u32,format:u32,tracks:u32,notes:List<Note>,controls:List<Event>,
    tempos:List<Event>,warnings:List<Event>,ends:List<f64>,}
fn invalid(reason:String)->ResultData {
    return ResultData{error:reason,ppq:0,format:0,tracks:0,notes:[],controls:[],tempos:[],warnings:[],ends:[]};
}
pub fn decode(words:List<u32>,size:u32,performance:Bool)->ResultData {
    let raw=File{words:words,size:size,performance:performance,ppq:0};
    if word(raw,0)!=0x4d546864 {return invalid("Expected a Standard MIDI File header");}
    let header=word(raw,4);
    let format=pair(raw,8);
    let tracks=pair(raw,10);
    let ppq=pair(raw,12);
    if header<6||header>size-8||format>1||tracks==0||tracks>256||(format==0&&tracks!=1)||ppq==0||ppq>=32768 {
        return invalid("Use MIDI format 0 or 1 with a PPQ division");
    }
    let f=File{words:words,size:size,performance:performance,ppq:ppq};
    let initial=Reader{at:8+header,track:0,order:0,ends:Buffer.empty(),score:emptyScore(),error:""};
    let result=repeat_until(512,initial,fn(s)=>s.track>=tracks||s.error!="",fn(i)=>fn(s)=>chunk(f,s));
    if result.error!="" {return invalid(result.error);}
    if result.track<tracks {return invalid("Truncated MIDI chunk table");}
    let rows=result.score.notes.freeze();
    let order=music.order(rows.map(fn(row)=>music.Event{time:row.beat,serial:0f64}));
    let notes=order.map(fn(i)=>rows.at_or(i,startNote(Event{track:0,tick:0f64,channel:0,kind:0,first:0,second:0,order:0},ppq)));
    return ResultData{error:"",ppq:ppq,format:format,tracks:tracks,notes:notes,
        controls:result.score.controls.freeze(),tempos:result.score.tempos.freeze(),
        warnings:result.score.warnings.freeze(),ends:result.ends.freeze()};
}
