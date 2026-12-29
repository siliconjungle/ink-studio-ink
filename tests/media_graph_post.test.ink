module Studio.MediaGraphPostTests;
import "std:json" as j;
import "../src/portauthor_document.ink" as d;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_revise.ink" as edit;
import "../src/media_graph_editorial.ink" as editorial;
import "../src/media_graph_mix.ink" as mix;
import "../src/media_graph_post.ink" as post;
import "../src/media_graph_assets.ink" as bank;
import "../src/media_graph_audio.ink" as audio;
import "../src/js_math.ink" as m;
import "media_graph_post_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;
import "media_graph_editorial_fixture.ink" as picture;
import "media_graph_stereo.ink" as stereo;

fn nudged(stock:List<bank.Asset>)->j.Json {
    let change=j.object([v.str("op","nudge"),v.str("clip","hinge"),v.whole("offsetSamples",21)]);
    return edit.revise(fx.session(),stock,j.array([change])).fold(fn(x)=>x.value,fn(e)=>j.null());
}
fn revision()->j.Json {return j.object([d.member("picture",fx.picture(11,9))]);}
fn test_picture_review_preserves_sample_nudges_and_flags_lost_source_frames()->Bool {
    let stock=fx.stock();
    let result=post.reviewPicture(nudged(stock),stock,revision());
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let changes=v.rows(report,"changes");
    let shots=v.rows(report,"picture");
    let hinge=d.get(changes.at_or(1,j.null()),"after");
    let action=j.object([v.str("clip","temp"),v.str("reason","source-frame-trimmed"),v.str("action","respots-or-remove")]);
    let attention=v.rows(report,"attention");
    return attention==[action] && shots.map(fn(x)=>d.text(x,"change"))==["trimmed","moved"] &&
        d.text(changes.at_or(0,j.null()),"status")=="moved" && v.value(hinge,"sample")==v.value(hinge,"anchorSample")+21f64 &&
        v.value(hinge,"sourceFrame")==40f64 && d.text(d.get(changes.at_or(2,j.null()),"after"),"issue")=="source-frame-trimmed";
}
fn test_reviewed_stems_rebuild_print_and_offset_owns_its_floored_frame()->Bool {
    let stock=fx.stock();
    let reviewed=post.reviewPicture(nudged(stock),stock,revision());
    let doc=reviewed.fold(fn(x)=>x.session,fn(e)=>j.null());
    let render=mix.render(doc,stock,j.object([v.flag("stems",true),v.flag("allowUnresolved",true)]));
    let verified=render.fold(fn(x)=>post.verify(x.value,x.stems),fn(e)=>Err(e));
    let line=v.rows(fx.session(),"clips").at_or(0,j.null());
    let moved=d.overlay(line,[d.member("spot",picture.frame(0)),v.whole("offsetSamples",667)]);
    let fraction=editorial.inspect(d.overlay(fx.session(),[v.entries("clips",[moved])]),stock);
    let spot=fraction.fold(fn(x)=>d.get(v.rows(x,"clips").at_or(0,j.null()),"spot"),fn(e)=>j.null());
    return verified.fold(fn(x)=>x.maxError<1e-12f64 && x.stems==["dialogue","foley","effects"] && x.channels==2,fn(e)=>false) &&
        v.value(spot,"frame")==2f64;
}
fn test_review_shot_union_and_new_overlap_attention_order()->Bool {
    let a=stereo.clip("late",picture.sourceFrame("tail",0),"wet",1);
    let b=stereo.clip("fixed",picture.frame(1),"wet",1);
    let base=j.object([v.whole("fps",1000),v.entries("shots",[picture.shot("intro",2),picture.shot("tail",1)])]);
    let revised=j.object([v.whole("fps",1000),v.entries("shots",[picture.shot("new",1),picture.shot("tail",1)])]);
    let doc=d.overlay(stereo.session([a,b]),[d.member("picture",base)]);
    let result=post.reviewPicture(doc,stereo.assets(),j.object([d.member("picture",revised)]));
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let shots=v.rows(report,"picture");
    let overlap=v.rows(report,"attention").at_or(0,j.null());
    return shots.map(fn(x)=>v.key(x))==["intro","tail","new"] && shots.map(fn(x)=>d.text(x,"change"))==["removed","moved","added"] &&
        d.get(shots.at_or(0,j.null()),"after")==j.null() && d.get(shots.at_or(2,j.null()),"before")==j.null() &&
        d.text(overlap,"action")=="audition-overlap" && v.rows(overlap,"clips")==[j.text("fixed"),j.text("late")];
}
fn stereoSignal(data:List<f64>)->audio.Audio {return audio.Audio{sampleRate:8000,channels:2,samples:data};}
fn test_verification_tracks_rms_and_first_worst_interleaved_frame()->Bool {
    let source=stereoSignal([0f64,0f64,0.5f64,0.5f64,1f64,1f64]);
    let lane=pcm.asset("m",stereoSignal([0f64,0.1f64,0.5f64,0f64,0.5f64,1f64]));
    let result=post.verify(source,[lane]);
    let data=buffer_fill(520,0f64).freeze();
    let hit=pcm.asset("hit",stereoSignal(data.take(515).concat([0.75f64,0.75f64]).concat(data.drop(517))));
    let late=post.verify(stereoSignal(data),[hit]);
    return result.fold(fn(x)=>x.maxError==0.5f64 && x.worstSample==1f64 && x.frames==3 &&
        m.abs(x.rmsError-0.29154759474226505f64)<1e-14f64,fn(e)=>false) &&
        late.fold(fn(x)=>x.maxError==0.75f64 && x.worstSample==257f64,fn(e)=>false);
}
fn test_verification_rejects_misaligned_invalid_or_empty_lane_sets()->Bool {
    let source=pcm.mono(8000,[0f64]);
    let lane=pcm.asset("tap",source);
    return post.verify(source,[])==Err("Verify at least one aligned stem") &&
        post.verify(source,[lane,lane])==Err("Verify at least one aligned stem") &&
        post.verify(source,buffer_fill(49,lane).freeze())==Err("Verify at least one aligned stem") &&
        post.verify(source,[pcm.asset("bad",pcm.mono(8001,[0f64]))])==Err("Stem clock differs from the print: bad") &&
        post.verify(source,[pcm.asset("bad",pcm.mono(8000,[2f64]))])==Err("Expected bounded interleaved normalized audio");
}
