module StudioStream;
import "portagents_contract.ink" as c;

fn id(value:String)->Bool {return c.identifier(value,false);}
fn validCount(value:f64)->Bool {return c.integer(value,0f64,9007199254740991f64);}
fn segment(s:String,a:u32,b:u32)->String {return string_slice(s,a,b).fold(fn(v)=>v,fn(u)=>"");}
fn slash(s:String,i:u32)->u32 {return string_find(s,"/",i).fold(fn(v)=>v,fn(u)=>string_byte_len(s));}
fn prefix(projected:Bool)->String {return if projected {"ink:public-beat:"} else {"ink:beat:"};}
pub fn isPublic(kind:String)->Bool {return kind=="spectator"||kind=="faction";}
pub fn identity(world:String,branch:String,event:String)->Bool {return id(world)&&id(branch)&&id(event);}
pub fn make(world:String,branch:String,event:String,projected:Bool)->String {
    if !identity(world,branch,event) {return "";}
    let path=string_concat(world,string_concat("/",string_concat(branch,string_concat("/",event))));
    return string_concat(prefix(projected),path);
}
record Ref {world:String,branch:String,id:String,projected:Bool,}
fn invalid()->Ref {return Ref{world:"",branch:"",id:"",projected:false};}
pub fn parse(s:String)->Ref {
    let size=string_byte_len(s);
    if size>306||size<14 {return invalid();}
    let projected=segment(s,0,9)!=prefix(false);
    let start=string_byte_len(prefix(projected));
    if segment(s,0,start)!=prefix(projected) {return invalid();}
    let first=slash(s,start);
    if first==size {return invalid();}
    let second=slash(s,first+1);
    if second==size {return invalid();}
    let world=segment(s,start,first);
    let branch=segment(s,first+1,second);
    let event=segment(s,second+1,size);
    if !identity(world,branch,event) {return invalid();}
    return Ref{world:world,branch:branch,id:event,projected:projected};
}
record Event {world:String,branch:String,id:String,supplied:Bool,beat:String,kind:String,tick:f64,version:Bool,}
pub fn identify(row:Event,projected:Bool)->String {
    let expected=make(row.world,row.branch,row.id,projected);
    if expected==""||!row.supplied||row.beat==expected {return expected;}
    if !projected&&row.beat==make(row.world,row.branch,row.id,true) {return row.beat;}
    return "!";
}
fn idHash(s:String)->u64 {
    return repeat_until(string_byte_len(s),14695981039346656037,fn(h)=>false,fn(i)=>fn(h)=>
        (h^word_widen_u32_to_u64(string_byte_at(s,i).fold(fn(v)=>v,fn(u)=>0)))*1099511628211);
}
fn included(bucket:List<String>,name:String)->Bool {
    var found:Bool=false;
    for key in bucket {if key==name {found=true;}}
    return found;
}
record Link {index:u32,beatId:String,tick:Bool,kind:Bool,}
record Links {valid:Bool,rows:List<Link>,}
pub fn references(events:List<Event>,projected:Bool)->Links {
    var seen:Map<u64,List<String>>=Map.empty();
    var rows:Buffer<Link>=Buffer.empty();
    var valid:Bool=true;
    var i:u32=0;
    for row in events {
        if valid&&row.version {
            let beat=identify(row,projected);
            if beat=="!" {valid=false;} else {
                if beat!="" {
                    let key=idHash(beat);
                    let bucket=seen.get_or(key,[]);
                    if !included(bucket,beat) {
                        seen=seen.set(key,bucket.concat([beat]));
                        rows=rows.push(Link{index:i,beatId:beat,kind:id(row.kind),
                            tick:c.integer(row.tick,-9007199254740991f64,9007199254740991f64)});
                    }
                }
            }
        }
        i=i+1;
    }
    return Links{valid:valid,rows:rows.freeze()};
}

record Cursor {stream:String,revision:f64,tick:f64,}
pub fn validCursor(a:Cursor)->Bool {return id(a.stream)&&validCount(a.revision)&&validCount(a.tick);}
pub fn equal(a:Cursor,b:Cursor)->Bool {return a.stream==b.stream&&a.revision==b.revision&&a.tick==b.tick;}
pub fn equivalent(same:Bool,both:Bool,stream:Bool,revision:Bool,tick:Bool)->Bool {
    return same||(both&&stream&&revision&&tick);
}
fn next(a:Cursor,b:Cursor)->Bool {
    return a.stream==b.stream&&b.revision==a.revision+1f64&&b.tick==a.tick+1f64;
}
record Frame {world:String,branch:String,seed:f64,tick:f64,dt:f64,eventFrom:f64,events:u32,}
pub fn validFrame(a:Frame)->Bool {
    return id(a.world)&&id(a.branch)&&c.integer(a.seed,-9007199254740991f64,9007199254740991f64)&&validCount(a.tick)&&
        a.dt>0f64&&a.dt<=1f64&&validCount(a.eventFrom)&&a.eventFrom<=a.tick+1f64&&a.events<=100000;
}
record Effect {id:String,kind:String,system:String,tick:f64,world:String,branch:String,}
fn eventId(name:String,tick:f64)->Bool {
    let size=string_byte_len(name);
    if size<3||size>13 {return false;}
    let dot=string_find(name,".",0).fold(fn(v)=>v,fn(u)=>size);
    if dot<1||dot>8||size<dot+2||size>dot+5 {return false;}
    var value:f64=0f64;
    var valid:Bool=true;
    var index:u32=0;
    for unused in buffer_fill(size,0).freeze() {
        if index!=dot {
            let digit=string_byte_at(name,index).fold(fn(v)=>v,fn(u)=>0);
            if digit<48||digit>57 {valid=false;} else {
                if index<dot {value=value*10f64+f64_from_u32(digit-48);}
            }
        }
        index=index+1;
    }
    return valid&&value==tick;
}
pub fn effects(rows:List<Effect>,frame:Frame)->Bool {
    var seen:Map<u64,List<String>>=Map.empty();
    var valid:Bool=length(rows)<=10000;
    for row in rows {
        if valid {
            let key=idHash(row.id);
            let bucket=seen.get_or(key,[]);
            valid=!included(bucket,row.id)&&eventId(row.id,frame.tick)&&id(row.kind)&&id(row.system)&&
                row.tick==frame.tick&&row.world==frame.world&&row.branch==frame.branch;
            seen=seen.set(key,bucket.concat([row.id]));
        }
    }
    return valid;
}
fn reason(base:Cursor,target:Cursor)->String {
    return if base.stream=="" {"join"} else {if base.stream==target.stream {"gap"} else {"stream-changed"}};
}
pub fn packet(kind:String,base:Cursor,target:Cursor,state:Frame,size:u32,why:String)->String {
    if !validFrame(state)||state.tick!=target.tick||state.events!=0||state.eventFrom!=state.tick+1f64||size>10000 {return "invalid";}
    if kind=="snapshot"&&size==0&&(why==""||why==reason(base,target)) {return "snapshot";}
    if kind!="live"||why!="" {return "invalid";}
    if base.stream=="" {return "no-base";}
    return if next(base,target) {"live"} else {"invalid"};
}
record Publication {valid:Bool,cursor:Cursor,eventFrom:f64,}
pub fn publish(stream:String,head:Cursor,frame:Frame)->Publication {
    let first=head.stream=="";
    let cursor=Cursor{stream:stream,revision:if first {0f64} else {head.revision+1f64},tick:frame.tick};
    return Publication{valid:validFrame(frame)&&(first||frame.tick>head.tick),cursor:cursor,eventFrom:frame.tick+1f64};
}
pub fn pull(previous:Cursor,head:Cursor,after:Cursor)->String {
    if equal(head,after) {return "idle";}
    if equal(previous,after)&&next(after,head) {return "live";}
    return reason(after,head);
}
record Action {status:String,reason:String,apply:Bool,reset:Bool,}
fn skip(status:String,why:String)->Action {return Action{status:status,reason:why,apply:false,reset:false};}
pub fn receive(current:Cursor,base:Cursor,target:Cursor,kind:String,branch:String,prior:String,why:String)->Action {
    if kind=="" {return skip(if current.stream=="" {"missing"} else {"waiting"},"");}
    if equal(current,target) {return skip(if kind=="idle" {"idle"} else {"duplicate"},"");}
    let same=current.stream==target.stream;
    if same&&target.revision<=current.revision {return skip("stale","");}
    if kind=="idle"||!equal(current,base) {return skip("resync","baseline differs from applied cursor");}
    if same&&target.tick<=current.tick {return skip("stale","tick did not advance");}
    return Action{status:kind,reason:why,apply:true,reset:!same||branch!=prior};
}
