module Studio.MediaGraphTempoTests;
import "std:json" as j;
import "../src/media_graph_tempo.ink" as tempo;
import "../src/media_graph_time.ink" as time;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_clock.ink" as media;
import "../src/animation_timecode.ink" as tc;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as math;

fn ratio(n:f64,q:f64)->j.Json {return j.object([v.num("numerator",n),v.num("denominator",q)]);}
fn frac(n:f64,q:f64)->tc.Ratio {return tc.div(time.number(n),time.number(q));}
fn map()->j.Json {
    return j.object([v.whole("tempo",120),v.whole("beatsPerBar",4),v.whole("barsPerPhrase",2),
        d.member("swing",ratio(2f64,3f64)),v.entries("changes",[
            j.object([v.whole("beat",8),v.whole("tempo",150)]),j.object([v.whole("beat",12),v.num("swing",0.5f64)])])]);
}
fn at(beat:f64)->j.Json {return j.object([v.num("beat",beat)]);}
fn instant(clock:tempo.TempoMap,position:j.Json)->f64 {
    return tempo.resolve(clock,position).fold(fn(t)=>time.seconds(t),fn(e)=>-99f64);
}
fn checkAddresses(clock:tempo.TempoMap)->Bool {
    let local=j.object([v.whole("bar",2),v.num("beat",0.5f64)]);
    let earlier=d.overlay(local,[d.member("offset",ratio(-1f64,30f64))]);
    let gate=tempo.offsetBeats(clock,frac(11f64,3f64),j.number("1"));
    return tempo.resolve(clock,at(0.5f64))==Ok(frac(1f64,3f64)) && tempo.resolve(clock,at(0.75f64))==Ok(frac(5f64,12f64)) &&
        tempo.resolve(clock,local)==Ok(frac(64f64,15f64)) && tempo.resolve(clock,earlier)==Ok(frac(127f64,30f64)) &&
        instant(clock,j.object([v.whole("phrase",1),v.whole("bar",1)]))==5.6f64 &&
        instant(clock,j.object([v.whole("phrase",1),v.whole("beat",4)]))==5.6f64 && gate==Ok(frac(62f64,15f64));
}
fn test_address_offsets_swing_and_tempo_changes()->Bool {
    let clock=tempo.compile(map());
    let first=clock.fold(fn(x)=>instant(x,j.object([v.whole("phrase",1)])),fn(e)=>-1f64);
    let expected=tempo.Sample{time:4f64,beat:8f64,beatInBar:0f64,bar:2f64,barInPhrase:0f64,phrase:1f64,tempo:150f64,swing:2f64/3f64};
    let hit=clock.fold(fn(x)=>tempo.sample(x,j.number("4"))==Ok(expected),fn(e)=>false);
    return first==4f64 && hit && clock.fold(fn(x)=>checkAddresses(x),fn(e)=>false) &&
        clock.fold(fn(x)=>tempo.sample(x,j.number("5.6")).fold(fn(s)=>s.swing==0.5f64,fn(e)=>false),fn(e)=>false);
}
fn near(result:Result<tempo.Sample,String>,beat:f64)->Bool {
    return result.fold(fn(x)=>math.abs(x.beat-beat)<1e-10f64,fn(e)=>false);
}
fn reverse(clock:tempo.TempoMap,beat:f64)->Result<Bool,String> {
    let exact=tempo.resolve(clock,at(beat))?;
    let portable=time.pack(exact)?;
    return Ok(near(tempo.sample(clock,portable),beat) && near(tempo.sample(clock,v.number(time.seconds(exact))),beat));
}
fn test_forward_and_reverse_authored_samples()->Bool {
    let beats=[0f64,0.23f64,0.5f64,3.75f64,7.9f64,8f64,8.5f64,8.75f64,11.25f64,12f64,15.875f64];
    let clock=tempo.compile(map());
    return clock.fold(fn(c)=>foldl(beats,true,fn(b)=>fn(ok)=>ok && reverse(c,b)==Ok(true)),fn(e)=>false);
}
fn ctx(frame:u32)->media.Context {
    return media.Context{time:4f64,take:Some(media.Take{frame:frame,picture:frac(30000f64,1001f64)})};
}
fn test_exact_graph_take_rewind_and_map_replacement()->Bool {
    let raw=j.object([d.member("tempo",ratio(225000f64,1001f64)),v.num("swing",0.625f64),
        v.entries("changes",[j.object([v.whole("beat",1),v.whole("tempo",100)])])]);
    let state=tempo.instantiate();
    let first=tempo.evaluate(state,raw,j.object([]),ctx(5));
    let next=tempo.evaluate(first.fold(fn(x)=>x.state,fn(e)=>state),raw,j.object([]),ctx(8));
    let cached=next.fold(fn(x)=>x.state,fn(e)=>state);
    let again=tempo.evaluate(cached,raw,j.object([]),ctx(5));
    let changed=tempo.evaluate(cached,map(),j.object([d.member("time",j.null())]),ctx(5));
    let override=tempo.evaluate(state,map(),j.object([d.member("time",ratio(1f64,3f64))]),ctx(8));
    let beat=first.fold(fn(x)=>x.outputs.beat,fn(e)=>-1f64);
    let bpm=next.fold(fn(x)=>x.outputs.value.tempo,fn(e)=>-1f64);
    return beat==0.5f64 && first==again && bpm==100f64 && next.fold(fn(x)=>x.outputs.beat==1f64,fn(e)=>false) &&
        changed.fold(fn(x)=>x.outputs.bar==2f64 && x.outputs.beat==8f64 && x.outputs.phrase==1f64,fn(e)=>false) &&
        override.fold(fn(x)=>x.outputs.beat==0.5f64,fn(e)=>false);
}
fn test_seconds_correction_and_negative_bars()->Bool {
    let offset=j.object([v.whole("origin",2),v.whole("tempo",140)]);
    let clock=tempo.compile(offset);
    let position=j.object([v.whole("bar",1)]);
    let value=clock.fold(fn(x)=>instant(x,position),fn(e)=>-1f64);
    let before=clock.fold(fn(x)=>tempo.sample(x,j.number("1")),fn(e)=>Err(e));
    let corrected=clock.fold(fn(x)=>tempo.sample(x,v.number(value)),fn(e)=>Err(e));
    return value==26f64/7f64 && before.fold(fn(x)=>x.bar== -1f64 && x.barInPhrase==3f64 && x.phrase== -1f64,fn(e)=>false) &&
        corrected.fold(fn(x)=>x.bar==1f64 && x.beatInBar==0f64,fn(e)=>false);
}
fn test_resolve_mixed_seconds_and_controls()->Bool {
    let exposure=j.object([v.whole("exposure",1)]);
    let first=j.object([v.whole("time",0),d.member("value",j.object([v.whole("exposure",0)]))]);
    let second=j.object([d.member("time",j.object([v.num("beat",0.5f64),v.num("offset",0.05f64)])),d.member("value",exposure)]);
    let last=j.object([d.member("time",j.object([v.flag("tag",true)]))]);
    let items=tempo.resolveItems(map(),[first,second,last]).fold(fn(x)=>x.value,fn(e)=>[]);
    let value=d.get(items.at_or(1,j.null()),"value");
    return value==exposure && items==[first,d.overlay(second,[v.num("time",23f64/60f64)]),last] && d.object(d.get(second,"time"));
}
fn rejectMap(fields:List<j.Member>)->Bool {
    return tempo.compile(j.object(fields)).fold(fn(c)=>false,fn(e)=>true);
}
fn reject(clock:tempo.TempoMap,p:j.Json)->Bool {return tempo.resolve(clock,p).fold(fn(x)=>false,fn(e)=>true);}
fn test_reject_invalid_maps_addresses_and_resolved_ranges()->Bool {
    let repeat=j.object([v.whole("beat",4),v.whole("tempo",120)]);
    let invalid=j.object([v.whole("phrase",0),v.whole("bar",2)]);
    let below=j.object([d.member("time",d.overlay(at(0f64),[v.num("offset",-0.1f64)]))]);
    let tooFast=j.object([v.str("numerator","10000000000000000001"),v.str("denominator","10000000000000000")]);
    let clock=tempo.compile(map());
    return rejectMap([v.entries("changes",[repeat,repeat])]) && rejectMap([v.entries("changes",[at(4f64)])]) &&
        rejectMap([v.entries("changes",buffer_fill(513,repeat).freeze())]) && rejectMap([v.whole("beatsPerBar",33)]) &&
        rejectMap([v.whole("barsPerPhrase",0)]) && rejectMap([v.num("swing",0.049f64)]) && rejectMap([d.member("tempo",tooFast)]) &&
        rejectMap([v.whole("tempo",1),v.entries("changes",[d.overlay(repeat,[v.whole("beat",1000000000)])])]) &&
        clock.fold(fn(c)=>reject(c,invalid) && reject(c,j.object([v.whole("bar",0),v.whole("beat",4)])) &&
            reject(c,j.object([v.whole("phrase",999999999)])) && reject(c,at(-0.01f64)),fn(e)=>false) &&
        tempo.resolveItems(map(),[below])==Err("Resolved musical items need nonnegative time") &&
        tempo.resolveItems(map(),[j.null()])==Err("Musical items need named fields") &&
        tempo.resolveItems(map(),buffer_fill(10001,j.null()).freeze())==Err("Expected a bounded array of musical items");
}
fn test_change_at_zero_and_address_limits()->Bool {
    let raw=j.object([v.whole("tempo",1),v.entries("changes",[j.object([v.whole("beat",0),v.whole("tempo",60),v.num("swing",0.95f64)])])]);
    let out=tempo.resolveItems(raw,[j.object([d.member("time",at(1e9f64))])]);
    let sample=tempo.evaluate(tempo.instantiate(),raw,j.object([]),media.Context{time:0.95f64,take:None});
    return out==Ok(tempo.Resolved{value:[j.object([v.whole("time",1000000000)])]}) &&
        sample.fold(fn(x)=>x.outputs.beat==0.5f64 && x.outputs.value.tempo==60f64,fn(e)=>false);
}
