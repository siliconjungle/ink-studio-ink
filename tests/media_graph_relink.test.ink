module Studio.MediaGraphRelinkTests;
import "std:json" as j;
import "../src/media_graph_assets.ink" as bank;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_recorder.ink" as rec;
import "../src/media_graph_relink.ink" as post;
import "../src/media_graph_revise.ink" as edit;
import "../src/portauthor_document.ink" as d;
import "media_graph_relink_fixture.ink" as fx;
import "media_graph_post_fixture.ink" as base;
import "media_graph_edit_audio.ink" as pcm;

fn first(value:j.Json)->j.Json {return v.rows(value,"clips").at_or(0,j.null());}
fn linked(r:Result<post.Output,String>)->j.Json {
    return r.fold(fn(x)=>v.rows(x.report,"links").at_or(0,j.null()),fn(e)=>j.text(e));
}
fn take(r:Result<post.Output,String>,name:String)->j.Json {
    return r.fold(fn(x)=>d.get(d.get(first(x.value),"takes"),name),fn(e)=>j.null());
}
fn test_roll_relink_extracts_boom_lav_and_named_adr_without_replacing_guide()->Bool {
    let assets=fx.stock();
    let session=base.session();
    let result=post.relink(session,assets,fx.settings(fx.recordings(),[fx.link()]));
    let row=linked(result);
    let selected=d.text(row,"selected");
    let choices=v.rows(row,"alternates");
    let sources=result.fold(fn(x)=>x.assets.values,fn(e)=>[]);
    let generated=result.fold(fn(x)=>d.get(x.report,"generated"),fn(e)=>j.null());
    return selected=="boom" && choices.map(fn(x)=>v.key(x))==["boom","lav","adr"] &&
        choices.map(fn(x)=>v.index(x,"sourceSample"))==[600,600,874] &&
        choices.map(fn(x)=>d.text(x,"alignment"))==["broadcast-wave","broadcast-wave","marked"] &&
        bank.find(sources,"rec-boom")==bank.find(assets.values,"guide") && bank.find(sources,"rec-lav")==bank.find(assets.values,"metal") &&
        generated==j.object([v.str("rec-boom","poly"),v.str("rec-lav","poly")]) &&
        take(result,"guide")==d.get(d.get(first(session),"takes"),"guide") && v.value(take(result,"adr"),"fromSample")==674f64;
}
fn option(out:post.Output,name:String)->j.Json {
    let changes=j.array([j.object([v.str("op","take"),v.str("clip","line"),v.str("take",name)])]);
    return edit.revise(out.value,out.assets.values,changes).fold(fn(x)=>first(x.report),fn(e)=>j.null());
}
fn aligned(out:post.Output)->Bool {
    let rows=[option(out,"boom"),option(out,"lav"),option(out,"adr")];
    let samples=rows.map(fn(x)=>v.value(d.get(x,"spot"),"sample"));
    let starts=rows.map(fn(x)=>v.value(d.get(x,"range"),"fromSample"));
    let sample=samples.at_or(0,0f64);
    return sample>0f64 && samples==[sample,sample,sample] && starts==[sample-200f64,sample-200f64,sample-200f64];
}
fn test_relinked_options_remain_aligned_and_missing_roll_retains_selection()->Bool {
    let result=post.relink(base.session(),fx.stock(),fx.settings(fx.recordings(),[fx.link()]));
    let missing=d.overlay(v.omit(fx.link(),["prefer"]),[v.str("take","missing"),v.entries("alternates",[])]);
    let settings=fx.settings(fx.recordings(),[missing]);
    let rerun=result.fold(fn(x)=>post.relink(x.value,x.assets,settings),fn(e)=>Err(e));
    let issues=v.rows(linked(rerun),"issues");
    return result.fold(fn(x)=>aligned(x),fn(e)=>false) && issues==[j.object([v.str("reason","scene-take-not-found")])] &&
        rerun.fold(fn(o)=>d.text(first(o.value),"take")=="boom",fn(e)=>false);
}
fn test_uint64_epoch_subtraction_and_reordered_polyphonic_pair()->Bool {
    let settings=fx.settings([fx.boom()],[fx.request()]);
    let result=post.relink(fx.tiny(),fx.bank3(),settings);
    let source=take(result,"boom");
    let alternate=v.rows(linked(result),"alternates").at_or(0,j.null());
    let data=result.fold(fn(x)=>bank.find(x.assets.values,"rec-boom").fold(fn(s)=>s.samples,fn(u)=>[]),fn(e)=>[]);
    return v.value(alternate,"sourceSample")==4f64 && d.text(alternate,"alignment")=="broadcast-wave" &&
        v.rows(alternate,"channels")==[j.number("2"),j.number("0")] && v.value(source,"fromSample")==3f64 &&
        v.value(source,"toSample")==7f64 && d.get(source,"handles")==pcm.range(1,9) &&
        data==[0.05f64,0f64,0.125f64,0.075f64,0.2f64,0.15f64,0.275f64,0.225f64,0.35f64,0.3f64,
            0.425f64,0.375f64,0.5f64,0.45f64,0.575f64,0.525f64,0.65f64,0.6f64,0.725f64,0.675f64];
}
fn small(recording:j.Json,request:j.Json)->Result<post.Output,String> {
    return post.relink(fx.tiny(),fx.bank3(),fx.settings([recording],[request]));
}
fn anchored(pin:u32)->j.Json {
    return d.overlay(fx.boom(),[d.member("anchors",j.object([v.whole("mark",pin)]))]);
}
fn test_marker_priority_and_unavailable_media_leave_original_selected()->Bool {
    let link=d.overlay(fx.request(),[v.str("anchor","mark")]);
    let marked=post.relink(fx.tiny(),fx.bank3(),fx.settings([anchored(1)],[link]));
    let hit=v.rows(linked(marked),"alternates").at_or(0,j.null());
    let short=small(anchored(0),link);
    let absent=small(d.overlay(fx.boom(),[v.str("timeReference","0")]),fx.request());
    let padded=small(d.overlay(fx.boom(),[v.str("timeReference","00000000000000000000")]),
        d.overlay(link,[v.str("recorderSample","00000000000000000004")]));
    return d.text(hit,"alignment")=="marked" && v.value(hit,"sourceSample")==1f64 && d.get(take(marked,"boom"),"handles")==pcm.range(0,6) &&
        v.rows(linked(short),"issues")==[j.object([v.str("source","boom"),v.str("reason","insufficient-media"),v.whole("sourceSample",0)])] &&
        d.text(linked(short),"selected")=="a" && d.text(linked(absent),"selected")=="a" &&
        v.rows(linked(absent),"issues")==[j.object([v.str("source","boom"),v.str("reason","missing-sync")])] &&
        v.value(d.get(take(padded,"boom"),"sync"),"sample")==4f64;
}
fn test_preferred_replacement_clears_comp_and_rejects_existing_asset_or_take_collisions()->Bool {
    let settings=fx.settings([fx.boom()],[fx.request()]);
    let row=first(fx.tiny());
    let alternative=pcm.source("tap",1);
    let options=d.overlay(d.get(row,"takes"),[d.member("other",alternative)]);
    let comp=j.object([v.str("take","other"),v.whole("fromOffset",0),v.whole("toOffset",1)]);
    let clip=d.overlay(row,[d.member("takes",options),v.entries("comp",[comp])]);
    let project=d.overlay(fx.tiny(),[v.entries("clips",[clip])]);
    let result=post.relink(project,fx.bank3(),settings);
    let chosen=result.fold(fn(x)=>first(x.value),fn(e)=>j.null());
    let existing=d.overlay(row,[d.member("takes",d.overlay(options,[d.member("boom",alternative)]))]);
    let collision=d.overlay(project,[v.entries("clips",[existing])]);
    let assets=fx.bank3();
    let bankWithName=rec.Bank{..assets,values:assets.values.concat([pcm.asset("rec-boom",pcm.mono(8000,[0f64]))])};
    return d.text(chosen,"take")=="boom" && d.get(chosen,"comp")==j.array([]) && v.rows(first(project),"comp")==[comp] &&
        post.relink(collision,assets,settings)==Err("Recorder take ID collides with an existing edit on cue") &&
        post.relink(project,bankWithName,settings)==Err("Recorder channel asset ID collides with the existing bank");
}
fn test_invalid_uint64_catalog_channels_and_recorder_link_limits()->Bool {
    let r=fx.boom();
    let q=fx.request();
    let unsupported="Choose the channel or stereo pair on a polyphonic recorder file";
    let invalid="A recorder link needs a unique clip, exact scene/take, and source anchor or recorder sample";
    return small(d.overlay(r,[v.str("timeReference","18446744073709551616")]),q)==Err("Invalid or duplicate field-recorder source") &&
        small(d.overlay(r,[v.str("scene"," 24C")]),q)==Err("Invalid or duplicate field-recorder source") &&
        small(v.omit(r,["channels"]),q)==Err(unsupported) && small(d.overlay(r,[v.entries("channels",[j.number("1"),j.number("1")])]),q)==Err(unsupported) &&
        small(anchored(10),q)==Err("Recorder anchor lies outside its source") &&
        small(r,d.overlay(q,[v.num("recorderSample",9007199254740992f64)]))==Err(invalid) &&
        small(r,d.overlay(q,[v.str("prefer","missing")]))==Err("Recorder link has too many matches or an unknown preferred take") &&
        post.relink(fx.tiny(),fx.bank3(),fx.settings([r],[q,q]))==Err(invalid) &&
        post.relink(fx.tiny(),fx.bank3(),fx.settings(buffer_fill(257,j.null()).freeze(),[]))==Err("Relink needs a field-recorder catalog and a clip link list");
}
