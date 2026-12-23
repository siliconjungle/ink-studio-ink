module StudioMusicPhrasing;
import "js_math.ink" as m;
import "js_number.ink" as n;

fn eps()->f64 {return 1e-7f64;}
record Rule {kind:String,recorded:Bool,span:Bool,low:f64,high:f64,keys:Bool,first:f64,last:f64,
    velocity:Bool,soft:f64,loud:f64,lead:f64,level:f64,}
record Model {gap:f64,interval:f64,fade:f64,repeatGap:f64,rearticulate:Bool,rules:List<Rule>,}
pub fn valid(gap:f64,interval:f64,fade:f64,repeatGap:f64)->Bool {
    return gap>=0f64 && gap<=1f64 && interval>=0f64 && interval<=127f64 && interval==floor(interval) &&
        fade>=0f64 && fade<=0.25f64 && repeatGap>=0f64 && repeatGap<=2f64;
}
pub fn releases(rules:List<Rule>)->u32 {return length(rules.filter(fn(r)=>r.kind=="release"));}
pub fn select(rules:List<Rule>,kind:String,span:f64,midi:f64,velocity:f64,recorded:Bool)->u32 {
    var slot:u32=0;
    var i:u32=0;
    for r in rules {
        i=i+1;
        let matches=r.kind==kind && (!recorded || r.recorded) &&
            (!r.span || (span>=r.low && span<=r.high)) && (!r.keys || (midi>=r.first && midi<=r.last)) &&
            (!r.velocity || (velocity>=r.soft && velocity<=r.loud));
        slot=if slot==0 && matches {i} else {slot};
    }
    return slot;
}
record Note {time:f64,gate:f64,midi:f64,velocity:f64,start:f64,launch:f64,choke:f64,played:Bool,}
record Decision {kind:String,available:Bool,interval:f64,rule:u32,release:u32,skip:Bool,start:f64,velocity:f64,lead:f64,}
pub fn decide(model:Model,prev:Note,exists:Bool,note:Note,silence:List<f64>,percussion:Bool)->Decision {
    let cleared=foldl(silence,0f64,fn(t)=>fn(last)=>if t<=note.time+eps() {t} else {last});
    let boundary=m.max(cleared,note.launch);
    let prior=exists && prev.time>=boundary-eps() && prev.time<note.time-eps() && (!n.truthy(prev.choke) || prev.choke>=note.time-eps());
    let interval=if prior {note.midi-prev.midi} else {0f64};
    let gap=note.time-(prev.time+prev.gate);
    let repeated=prior && interval==0f64 && gap<=model.repeatGap;
    let connect=prior && !percussion && m.abs(interval)<=model.interval && gap<=model.gap;
    let kind=if repeated {"repeat"} else {if connect {"legato"} else {"attack"}};
    let choice=select(model.rules,kind,interval,note.midi,note.velocity,note.played);
    let fallback=kind=="legato" && choice==0 && model.rearticulate;
    let slot=if fallback {select(model.rules,"attack",interval,note.midi,note.velocity,note.played)} else {choice};
    let release=select(model.rules,"release",interval,note.midi,note.velocity,false);
    let rule=model.rules.at_or(slot-1,Rule{kind:"",recorded:false,span:false,low:0f64,high:0f64,keys:false,
        first:0f64,last:0f64,velocity:false,soft:0f64,loud:0f64,lead:0f64,level:1f64});
    let minimum=if exists && !percussion {m.max(boundary,m.min(note.time,prev.start+0.001f64))} else {boundary};
    return Decision{kind:if fallback {"attack"} else {kind},available:prior,interval:interval,rule:slot,release:release,
        skip:note.played && slot==0,start:m.min(note.time,m.max(minimum,note.time-rule.lead)),
        velocity:m.min(1f64,note.velocity*rule.level),lead:rule.lead};
}
record Link {connected:Bool,advance:Bool,actual:f64,gate:f64,cut:f64,remove:Bool,}
pub fn connect(d:Decision,note:Note,prev:Note,start:f64,fade:f64)->Link {
    let legato=d.kind=="legato";
    return Link{connected:legato,advance:start<note.time,actual:note.time-start,
        gate:m.max(0.001f64,start-prev.time)+fade,cut:start+fade,
        remove:d.available && (d.kind!="attack" || note.time<prev.time+prev.gate-eps())};
}
pub fn turn(value:f64)->f64 {return value+1f64;}
pub fn drop(time:f64,gate:f64,choke:f64)->Bool {return choke<=time+gate+eps();}
