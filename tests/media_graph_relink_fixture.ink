module Studio.MediaGraphRelinkFixture;
import "std:json" as j;
import "../src/media_graph_assets.ink" as bank;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_recorder.ink" as rec;
import "../src/media_graph_fft.ink" as fft;
import "../src/portauthor_document.ink" as d;
import "media_graph_edit_audio.ink" as pcm;
import "media_graph_post_fixture.ink" as fx;
import "media_graph_stereo.ink" as stereo;

fn row(name:String,asset:String,kind:String,take:String,extra:List<j.Member>)->j.Json {
    return j.object([v.str("id",name),v.str("asset",asset),v.str("kind",kind),v.str("scene","24C"),v.str("take",take)].concat(extra));
}
fn settings(recordings:List<j.Json>,links:List<j.Json>)->j.Json {return j.object([v.entries("recordings",recordings),v.entries("links",links)]);}
fn recordings()->List<j.Json> {
    return [row("boom","poly","boom","02",[v.entries("channels",[j.number("0")])]),
        row("lav","poly","lav","02",[v.entries("channels",[j.number("1")])]),
        row("adr","adr-file","adr","08",[d.member("anchors",j.object([v.whole("delivery",874)]))]),
        row("outtake","adr-file","lav","04",[d.member("anchors",j.object([v.whole("delivery",230)]))])];
}
fn link()->j.Json {
    return j.object([v.str("clip","line"),v.str("scene","24C"),v.str("take","02"),v.str("recorderSample","100600"),
        v.str("anchor","delivery"),v.entries("alternates",[j.text("adr")]),v.whole("handles",256),v.str("prefer","boom")]);
}
fn stock()->rec.Bank {
    let sources=fx.stock();
    let left=bank.find(sources,"guide").fold(fn(s)=>s.samples,fn(u)=>[]);
    let right=fft.scratch(bank.find(sources,"metal").fold(fn(s)=>s.samples,fn(u)=>[]));
    var data:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    for x in left {data=data.push(x).push(right.at_or(i,0f64));i=i+1;}
    let poly=audio.Audio{sampleRate:8000,channels:2,samples:data.freeze()};
    let values=sources.concat([pcm.asset("poly",poly),pcm.asset("adr-file",fx.tone(2100,146f64,0.24f64))]);
    return rec.Bank{values:values,bwf:j.object([d.member("poly",j.object([v.str("timeReference","100000")]))])};
}
fn tiny()->j.Json {return stereo.session([stereo.clip("cue",j.object([v.whole("samples",4)]),"dry",1)]);}
fn bank3()->rec.Bank {
    let data=buffer_fill(30,0f64).freeze().map_indexed(fn(i)=>fn(x)=>f64_from_u32(i)/40f64);
    let poly=audio.Audio{sampleRate:8000,channels:3,samples:data};
    let values=[pcm.asset("tap",pcm.mono(8000,[0.2f64,0.3f64,0.4f64,0.5f64])),pcm.asset("poly",poly)];
    return rec.Bank{values:values,bwf:j.object([d.member("poly",j.object([v.str("timeReference","18446744073709551611")]))])};
}
fn boom()->j.Json {return row("boom","poly","boom","01",[v.entries("channels",[j.number("2"),j.number("0")])]);}
fn request()->j.Json {
    return j.object([v.str("clip","cue"),v.str("scene","24C"),v.str("take","01"),v.str("recorderSample","18446744073709551615"),
        v.whole("handles",2),v.str("prefer","boom")]);
}
