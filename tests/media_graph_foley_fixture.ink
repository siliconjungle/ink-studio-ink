module Studio.MediaGraphFoleyFixture;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_assets.ink" as bank;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;

fn pair(a:String,b:String)->j.Json {return j.object([d.member("close",pcm.source(a,2)),d.member("distant",pcm.marked(b,"strike"))]);}
fn assets()->List<bank.Asset> {
    return [pcm.asset("heel",pcm.mono(8000,[0f64,0f64,0.6f64,0.4f64,0.1f64,0f64])),
        pcm.asset("room",pcm.mono(8000,[0f64,0f64,0f64,0f64,0.32f64,0.22f64,0.12f64,0f64])),
        pcm.asset("toe",pcm.mono(8000,[0f64,0f64,0.46f64,0.32f64,0.12f64,0f64])),
        pcm.asset("room-toe",pcm.mono(8000,[0f64,0f64,0f64,0f64,0.29f64,0.24f64,0.08f64,0f64]))];
}
fn kit(rows:List<j.Member>)->j.Json {
    let action=j.object([d.member("step",j.object(rows))]);
    return j.object([v.str("id","footsteps"),d.member("materials",j.object([d.member("steel",action)]))]);
}
fn rule(where:j.Json)->j.Json {
    let on=j.object([v.str("kind","surface-contact"),v.str("system","walker"),d.member("where",where)]);
    return j.object([v.str("id","contact"),d.member("on",on)]);
}
fn event(tick:u32,id:String,patch:List<j.Member>)->j.Json {
    let row=j.object([v.str("id",id),v.whole("tick",tick),v.str("kind","surface-contact"),v.str("system","walker"),
        v.str("material","steel"),v.str("action","step"),v.num("strength",0.5f64)]);
    return d.overlay(row,patch);
}
fn envelope(events:List<j.Json>)->j.Json {
    let library=kit([d.member("heel",pair("heel","room")),d.member("toe",pair("toe","room-toe"))]);
    let picture=j.object([v.whole("fps",30),v.entries("shots",[fx.shot("catwalk",30)])]);
    let world=j.object([v.whole("simulationRate",120),v.entries("events",events)]);
    let marker=pcm.marker("strike",4,8000,8);
    let sourceEdits=j.object([d.member("room",marker),d.member("room-toe",marker)]);
    let binding=rule(j.object([v.str("path","/action"),v.str("value","step")]));
    return j.object([d.member("kit",library),d.member("picture",picture),v.whole("sampleRate",8000),d.member("world",world),
        d.member("sourceEdits",sourceEdits),v.whole("seed",4),v.entries("bindings",[binding])]);
}
fn example(reverse:Bool)->j.Json {
    let a=event(121,"121.0",[]);
    let b=event(31,"31.0",[]);
    let c=event(31,"31.1",[v.str("system","other")]);
    let d1=event(60,"60.0",[]);
    let e=event(83,"83.0",[v.str("action","scrape")]);
    let source=envelope(if reverse {[e,d1,c,b,a]} else {[a,b,c,d1,e]});
    let world=d.overlay(d.get(source,"world"),[d.member("aliases",j.object([v.str("heel","31.0")]))]);
    let named=d.overlay(source,[d.member("world",world)]);
    return if reverse {d.overlay(named,[v.str("perspective","distant")])} else {named};
}
