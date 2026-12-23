module StudioWorldInput;
import "portagents_contract.ink" as contract;
import "portagents_midi.ink" as midi;

pub fn id(name:String)->Bool {return contract.identifier(name,false);}
pub fn channelId(name:String)->Bool {return contract.identifier(name,true);}
pub fn integer(n:f64,lo:f64,hi:f64)->Bool {return contract.integer(n,lo,hi);}
pub fn timeValid(seconds:f64,consistent:Bool)->Bool {return seconds>=0f64&&seconds<=1e9f64&&consistent;}
pub fn revision(n:f64)->Bool {return contract.integer(n,1f64,9007199254740991f64);}
pub fn next(n:f64)->f64 {return n+1f64;}
pub fn interpolation(mode:String)->Bool {return mode=="linear"||mode=="step";}
pub fn lane(initial:f64,mode:String)->Lane {return Lane{initial:initial,interpolation:mode};}
record Lane {initial:f64,interpolation:String,}
pub fn order(a:f64,b:f64)->f64 {return a-b;}
pub fn edgeOrder(endA:Bool,endB:Bool,a:f64,b:f64)->f64 {
    if endA!=endB {return if endA {-1f64} else {1f64};}
    return a-b;
}
pub fn step(used:f64,span:Bool)->f64 {return used+(if span {2f64} else {1f64});}
pub fn validHeader(format:String,version:f64,name:String,rev:f64)->Bool {
    return format=="ink-studio/input-score"&&version==1f64&&id(name)&&revision(rev);
}
pub fn prefix(source:String,name:String)->String {return string_concat(string_concat(source,":"),name);}
pub fn axis(channel:String,index:u32)->String {
    let suffix=if index==0 {".x"} else {if index==1 {".y"} else {".z"}};
    return string_concat(channel,suffix);
}
pub fn numeric(value:Bool)->f64 {return if value {1f64} else {0f64};}
pub fn dimensions(n:f64)->Bool {return n==2f64||n==3f64;}
pub fn midiValue(kind:f64,a:f64,b:f64)->f64 {
    if kind==14f64 {return (b*128f64+a-8192f64)/8192f64;}
    return if kind==12f64 {a} else {b/127f64};
}
pub fn midiLabel(kind:f64,code:String)->String {
    if kind==10f64 {return string_concat("pressure",code);}
    if kind==11f64 {return string_concat("cc",code);}
    if kind==12f64 {return "program";}
    return if kind==13f64 {"pressure"} else {"bend"};
}
pub fn mid(low:u32,high:u32)->u32 {return wrapping_shr(low+high,1);}
pub fn advance(compare:f64,aligned:Bool)->Bool {return compare<=0f64||aligned;}
pub fn lerp(a:f64,b:f64,t:f64)->f64 {
    if t==0f64||a==b {return a;}
    if t==1f64 {return b;}
    return a*(1f64-t)+b*t;
}
pub fn endTime(seconds:f64,rate:f64)->f64 {return (1f64-floor(0f64-seconds*rate))/rate;}
pub fn proportion(at:f64,end:f64)->f64 {return at/end;}

// The host orders exact rational timestamps. Each on/off pair uses a compact
// slot, with zero reserved for the list head. Spans can close out of order.
// The newest remaining span masks step values until the final release.
record Edge {slot:u32,kind:u32,last:Bool,}
record Key {first:u32,end:u32,winner:u32,}
record Curve {valid:Bool,keys:List<Key>,}
record Active {prev:Buffer<u32>,links:Buffer<u32>,source:Buffer<u32>,count:u32,held:u32,}
fn applyEdge(a:Active,edge:Edge,cursor:u32)->Active {
    let slot=edge.slot;
    if edge.kind==0 {return Active{prev:a.prev,links:a.links,source:a.source,count:a.count,held:cursor};}
    if edge.kind==1 {
        let tail=a.prev.at_or(0,0);
        return Active{prev:a.prev.set(slot,tail).set(0,slot),links:a.links.set(tail,slot).set(slot,0),
            source:a.source.set(slot,cursor),count:a.count+1,held:a.held};
    }
    let left=a.prev.at_or(slot,0);
    let right=a.links.at_or(slot,0);
    return Active{prev:a.prev.set(right,left),links:a.links.set(left,right),source:a.source,count:a.count-1,held:a.held};
}
pub fn sweep(edges:List<Edge>)->Curve {
    let size=length(edges)+1;
    var active:Active=Active{prev:buffer_fill(size,0),links:buffer_fill(size,0),source:buffer_fill(size,0),count:0,held:0};
    var keys:Buffer<Key>=Buffer.empty();
    var first:u32=0;
    var cursor:u32=0;
    var valid:Bool=true;
    for edge in edges {
        cursor=cursor+1;
        active=applyEdge(active,edge,cursor);
        if edge.last {
            valid=valid&&active.count<=256;
            let winner=if active.count==0 {active.held} else {active.source.at_or(active.prev.at_or(0,0),0)};
            keys=keys.push(Key{first:first,end:cursor,winner:winner});
            first=cursor;
        }
    }
    return Curve{valid:valid,keys:keys.freeze()};
}

pub fn decodeMidi(words:List<u32>,size:u32,performance:Bool)->midi.ResultData {
    return midi.decode(words,size,performance);
}

// Times are interned by exact rational comparison at the takeTime boundary.
// One input event contributes at most one control to a given lane. The
// order field preserves input order for coincident starts and releases.
record Control {start:u32,end:u32,span:Bool,value:f64,}
record LaneKey {time:u32,value:f64,event:u32,causes:List<u32>,}
record Compiled {valid:Bool,keys:List<LaneKey>,}
fn tagged(time:u32,order:u32,off:Bool)->u64 {
    let index=order*2+(if off {1} else {0});
    return wrapping_shl(word_widen_u32_to_u64(time),32)|word_widen_u32_to_u64(index);
}
fn rank(tag:u64)->u32 {return word_narrow_u64_to_u32(wrapping_shr(tag,32));}
fn controlId(tag:u64)->u32 {return wrapping_shr(word_narrow_u64_to_u32(tag),1);}
fn ordered(controls:List<Control>)->List<u64> {
    var tags:Buffer<u64>=Buffer.empty();
    var i:u32=0;
    for item in controls {
        tags=tags.push(tagged(item.start,i,false));
        if item.span {tags=tags.push(tagged(item.end,i,true));}
        i=i+1;
    }
    return tags.freeze().sort();
}
fn emptyControl()->Control {return Control{start:0,end:0,span:false,value:0f64};}
fn eventEdge(tags:List<u64>,controls:List<Control>,i:u32,tag:u64)->Edge {
    let index=controlId(tag);
    let item=controls.at_or(index,emptyControl());
    let last=i+1==length(tags)||rank(tags.at_or(i+1,0))!=rank(tag);
    return Edge{slot:index+1,kind:if !item.span {0} else {if (tag&1)==0 {1} else {2}},last:last};
}
fn renderKey(tags:List<u64>,controls:List<Control>,initial:f64,key:Key)->LaneKey {
    let id=if key.winner==0 {length(controls)} else {controlId(tags.at_or(key.winner-1,0))};
    let value=if id==length(controls) {initial} else {controls.at_or(id,emptyControl()).value};
    let causes=buffer_fill(key.end-key.first,0).freeze().map_indexed(fn(i)=>fn(unused)=>controlId(tags.at_or(key.first+i,0)));
    return LaneKey{time:rank(tags.at_or(key.first,0)),value:value,event:id,causes:causes};
}
pub fn curve(controls:List<Control>,initial:f64)->Compiled {
    let tags=ordered(controls);
    let result=sweep(tags.map_indexed(fn(i)=>fn(tag)=>eventEdge(tags,controls,i,tag)));
    return Compiled{valid:result.valid,keys:result.keys.map(fn(key)=>renderKey(tags,controls,initial,key))};
}
pub fn source(kind:String,authored:Bool,span:Bool,velocity:Bool)->String {
    if authored {return "controls";}
    if kind=="set" {return "numeric";}
    if kind=="note"&&span&&velocity {return "velocity";}
    return "none";
}
