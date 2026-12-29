module Studio.MediaGraphStereo;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_assets.ink" as bank;
import "../src/portauthor_document.ink" as d;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;

fn assets()->List<bank.Asset> {
    let data=[0.25f64,0.5f64,0.25f64,0.5f64,-0.5f64,-0.75f64,0.5f64,1f64];
    return [pcm.asset("tap",audio.Audio{sampleRate:8000,channels:2,samples:data})];
}
fn clip(name:String,spot:j.Json,track:String,gain:u32)->j.Json {
    return j.object([v.str("id",name),d.member("spot",spot),v.str("track",track),v.whole("gain",gain),v.str("take","a"),
        d.member("takes",j.object([d.member("a",pcm.source("tap",1))]))]);
}
fn dry()->j.Json {return clip("front",j.object([v.whole("samples",3)]),"dry",4);}
fn wet()->j.Json {return clip("back",j.object([v.whole("samples",4)]),"wet",2);}
fn lost()->j.Json {return clip("lost",fx.event("gone"),"dry",1);}
fn session(clips:List<j.Json>)->j.Json {
    let picture=j.object([v.whole("fps",1000),v.entries("shots",[fx.shot("one",2)])]);
    return d.overlay(fx.session(clips),[d.member("picture",picture)]);
}
