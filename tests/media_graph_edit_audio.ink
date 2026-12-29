module Studio.MediaGraphEditAudio;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_audio.ink" as audio;
import "../src/media_graph_assets.ink" as bank;
import "../src/media_graph_sample.ink" as sample;
import "../src/portauthor_document.ink" as d;

fn mono(rate:u32,samples:List<f64>)->audio.Audio {return audio.Audio{sampleRate:rate,channels:1,samples:samples};}
fn asset(name:String,source:audio.Audio)->bank.Asset {return bank.Asset{name:name,source:source};}
fn tone(rate:u32,level:f64)->audio.Audio {return mono(rate,buffer_fill(400,level).freeze());}
fn at(s:audio.Audio,i:u32,level:f64)->audio.Audio {
    return audio.Audio{..s,samples:s.samples.take(i).concat([level]).concat(s.samples.drop(i+1))};
}
fn range(a:u32,b:u32)->j.Json {return j.object([v.whole("fromSample",a),v.whole("toSample",b)]);}
fn source(name:String,pin:u32)->j.Json {
    return j.object([v.str("asset",name),d.member("sync",j.object([v.whole("sample",pin)]))]);
}
fn marked(name:String,key:String)->j.Json {
    return j.object([v.str("asset",name),d.member("sync",j.object([v.str("marker",key)]))]);
}
fn take(name:String,pin:u32)->j.Json {
    return d.overlay(source(name,pin),[v.whole("fromSample",80),v.whole("toSample",300),d.member("handles",range(20,360))]);
}
fn marker(name:String,at:u32,rate:u32,n:u32)->j.Json {
    let info=j.object([v.str("id","recording"),v.whole("sampleRate",rate),v.whole("channels",1),v.whole("frames",n)]);
    let markers=j.array([j.object([v.str("id",name),v.whole("at",at)])]);
    return sample.original(info,markers).fold(fn(x)=>x,fn(e)=>j.text(e));
}
fn withTake(name:String,spot:j.Json,row:j.Json)->j.Json {
    return j.object([v.str("id",name),d.member("spot",spot),v.str("track","foley"),v.str("take","original"),
        d.member("takes",j.object([d.member("original",row)]))]);
}
fn clip(name:String,spot:j.Json)->j.Json {return withTake(name,spot,take("main",200));}
fn slip(delta:f64,join:u32)->j.Json {return j.object([v.num("samples",delta),v.whole("joinSamples",join)]);}
fn tap()->audio.Audio {
    return mono(8000,[0f64,0.25f64,0.5f64,-0.2f64,0.1f64,0.8f64,0.5f64,-0.5f64,0.1f64,0.2f64,0.05f64,0f64,0.02f64,0.1f64,-0.04f64,0.2f64]);
}
