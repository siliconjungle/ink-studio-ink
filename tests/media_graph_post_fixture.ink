module Studio.MediaGraphPostFixture;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_assets.ink" as bank;
import "../src/js_math.ink" as m;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;

fn tone(n:u32,hz:f64,level:f64)->audio.Audio {
    let data=buffer_fill(n,0f64).freeze().map_indexed(fn(i)=>fn(x)=>m.sin(2f64*3.141592653589793f64*hz*f64_from_u32(i)/8000f64)*level);
    return pcm.mono(8000,data);
}
fn stock()->List<bank.Asset> {
    return [pcm.asset("guide",tone(1800,210f64,0.24f64)),pcm.asset("metal",tone(1800,500f64,0.24f64))];
}
fn clip(id:String,track:String,spot:j.Json,take:String,asset:String)->j.Json {
    let source=d.overlay(pcm.source(asset,500),d.fields(pcm.range(300,1100)));
    return j.object([v.str("id",id),v.str("track",track),d.member("spot",spot),v.str("take",take),d.member("takes",j.object([d.member(take,source)]))]);
}
fn picture(start:u32,frames:u32)->j.Json {
    let rows=[d.overlay(fx.shot("approach",frames),[v.whole("inFrame",start)]),d.overlay(fx.shot("gate",36),[v.whole("inFrame",27)])];
    return j.object([d.member("fps",fx.ratio(24000,1001)),v.whole("startFrame",5),v.entries("shots",rows)]);
}
fn session()->j.Json {
    let rows=[clip("line","dialogue",fx.sourceFrame("gate",32),"guide","guide"),clip("hinge","foley",fx.sourceFrame("gate",40),"metal","metal"),
        clip("temp","effects",fx.sourceFrame("approach",9),"noise","guide")];
    return j.object([v.str("format","ink-studio/audio-editorial"),v.whole("version",1),v.str("id","post-round-trip"),
        v.whole("sampleRate",8000),d.member("picture",picture(8,12)),v.entries("clips",rows)]);
}
