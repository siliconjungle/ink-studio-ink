module Studio.MediaGraphDecayTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_assets.ink" as pool;
import "../src/media_graph_mix.ink" as mix;
import "../src/media_graph_revise.ink" as edit;
import "../src/js_math.ink" as m;
import "media_graph_edit_audio.ink" as pcm;
import "media_graph_editorial_fixture.ink" as fx;

fn impulse(i:f64)->f64 {return 0.32f64*m.sin(i*3.141592653589793f64/5f64)*m.exp(-i/800f64);}
fn assets()->List<pool.Asset> {
    let signal=buffer_fill(1400,0).freeze().map_indexed(fn(i)=>fn(x)=>if i==20 {0.82f64} else {impulse(f64_from_u32(i))});
    return [pcm.asset("tone",pcm.mono(8000,signal))];
}
fn source()->j.Json {
    let picture=j.object([v.whole("fps",30),v.entries("shots",[fx.shot("catwalk",30)])]);
    let clip=j.object([v.str("id","hit"),d.member("spot",j.object([v.whole("samples",320)])),v.str("take","a"),
        d.member("takes",j.object([d.member("a",pcm.source("tone",20))]))]);
    return d.overlay(fx.session([clip]),[v.str("id","door"),d.member("picture",picture)]);
}
fn command(tail:j.Json)->j.Json {
    return j.array([j.object([v.str("op","stretch-tail"),v.str("clip","hit"),d.member("tail",tail)])]);
}
fn extension()->j.Json {return command(j.object([v.whole("fromSample",220),v.num("factor",1.5f64),v.whole("joinSamples",64)]));}
fn row(report:j.Json)->j.Json {return v.rows(report,"clips").at_or(0,j.null());}
fn crossings(data:List<f64>)->f64 {
    var n:f64=0f64;
    var i:u32=0;
    var previous:f64=0f64;
    for x in data.drop(1800).take(1200) {
        if word_and(i,1)==0 {
            if i>0 && previous<=0f64 && x>0f64 {n=n+1f64;}
            previous=x;
        }
        i=i+1;
    }
    return n;
}
fn test_stretched_tail_keeps_onset_and_extends_decay_without_retuning()->Bool {
    let input=source();
    let bank=assets();
    let before=mix.render(input,bank,j.object([]));
    let revised=edit.revise(input,bank,extension());
    let project=revised.fold(fn(x)=>x.value,fn(e)=>j.null());
    let extended=mix.render(project,bank,j.object([]));
    let prior=before.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let data=extended.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let old=before.fold(fn(x)=>row(x.report),fn(e)=>j.null());
    let hit=revised.fold(fn(x)=>row(x.report),fn(e)=>j.null());
    let delta=v.value(d.get(hit,"range"),"toSample")-v.value(d.get(old,"range"),"toSample");
    return delta==590f64 && v.value(d.get(hit,"spot"),"sample")==320f64 && prior.take(1042)==data.take(1042) &&
        prior.at_or(4202,1f64)==0f64 && foldl(data.drop(3600).take(920),false,fn(x)=>fn(loud)=>loud || m.abs(x)>0.01f64) &&
        m.abs(crossings(data)-60f64)<4f64;
}
fn test_removing_warp_restores_samples_and_rejects_tail_before_sync()->Bool {
    let input=source();
    let bank=assets();
    let revised=edit.revise(input,bank,extension());
    let project=revised.fold(fn(x)=>x.value,fn(e)=>j.null());
    let cleared=edit.revise(project,bank,command(j.null()));
    let restored=cleared.fold(fn(x)=>x.value,fn(e)=>j.null());
    let bad=command(j.object([v.whole("fromSample",19),v.whole("factor",2)]));
    return restored==input && mix.render(input,bank,j.object([]))==mix.render(restored,bank,j.object([])) &&
        edit.revise(input,bank,bad)==Err("Choose a tail start after sync, a factor in [.5,3], and a decay warp mode");
}
