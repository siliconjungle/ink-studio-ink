module Studio.MediaGraphEditorialFixture;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;

fn ratio(n:u32,q:u32)->j.Json {return j.object([v.whole("numerator",n),v.whole("denominator",q)]);}
fn frame(n:u32)->j.Json {return j.object([v.whole("frame",n)]);}
fn shot(name:String,n:u32)->j.Json {return j.object([v.str("id",name),v.whole("frames",n)]);}
fn sourceFrame(name:String,n:u32)->j.Json {return j.object([v.str("shot",name),v.whole("sourceFrame",n)]);}
fn event(name:String)->j.Json {return j.object([v.str("event",name)]);}
fn entry(key:String,tick:u32)->j.Json {return j.object([v.str("id",key),v.whole("tick",tick)]);}
fn world(rows:List<j.Json>,aliases:List<j.Member>)->j.Json {
    return j.object([v.whole("simulationRate",100),v.entries("events",rows),d.member("aliases",j.object(aliases))]);
}
fn picture(rows:List<j.Json>)->j.Json {return j.object([v.whole("fps",25),v.entries("shots",rows)]);}
fn session(clips:List<j.Json>)->j.Json {
    return j.object([v.str("format","ink-studio/audio-editorial"),v.whole("version",1),v.str("id","spotting"),
        v.whole("sampleRate",8000),d.member("picture",picture([shot("door",50)])),v.entries("clips",clips)]);
}
fn canonical(clips:List<j.Json>)->j.Json {
    let rows=[shot("walk",10),d.overlay(shot("door",50),[v.whole("inFrame",12)])];
    let cut=j.object([d.member("fps",ratio(24000,1001)),v.entries("shots",rows)]);
    let ledger=world([entry("33.0",33)],[v.str("lock","33.0")]);
    let music=j.object([v.whole("tempo",120),v.entries("changes",[j.object([v.whole("beat",2),v.whole("tempo",60)])])]);
    return d.overlay(session(clips),[d.member("picture",cut),d.member("world",ledger),d.member("map",music)]);
}
fn cue()->j.Json {
    let base=j.object([v.whole("frame",8),v.whole("tick",17),v.whole("cueTick",18),v.whole("sample",13230),
        v.whole("showFrame",9),v.num("seconds",0.3f64),d.member("timecode",ratio(3,10))]);
    let at=j.object([v.whole("frame",17),v.whole("tick",35),v.whole("cueTick",36),v.whole("sample",28809),
        v.whole("showFrame",18),v.num("seconds",0.6002f64),d.member("timecode",ratio(3001,5000))]);
    let anchor=j.object([v.str("word","land"),v.str("edge","end")]);
    return j.object([v.str("id","phrase"),v.str("preset","blue"),v.str("source","harbor"),v.str("clip","entry"),
        d.member("anchor",anchor),d.member("original",base),d.member("at",at)]);
}
fn mapped(cues:List<j.Json>,clips:List<j.Json>)->j.Json {
    let fps=ratio(30000,1001);
    let clock=j.object([d.member("fps",fps),d.member("simulationRate",ratio(60000,1001)),v.whole("sampleRate",48000)]);
    let report=j.object([v.str("format","ink-studio/clock-map-report"),v.whole("version",1),v.str("id","new-cut"),d.member("clock",clock),
        v.entries("cues",cues),v.entries("issues",[])]);
    let cut=j.object([d.member("fps",fps),v.entries("shots",[shot("new-cut",24)])]);
    return d.overlay(session(clips),[v.whole("sampleRate",48000),d.member("clockMap",report),d.member("picture",cut)]);
}
