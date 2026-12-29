module Studio.MediaGraphReconformTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_reconform.ink" as edit;
import "../src/media_graph_mix.ink" as mix;
import "../src/media_graph_assets.ink" as bank;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;
import "media_graph_stereo.ink" as stereo;

fn assets()->List<bank.Asset> {return [pcm.asset("main",pcm.at(pcm.tone(8000,0f64),200,0.9f64))];}
fn project()->j.Json {
    let world=fx.world([fx.entry("16.0",16),fx.entry("90.0",90)],[v.str("bolt","16.0")]);
    let picture=fx.picture([fx.shot("approach",7),fx.shot("door",19)]);
    let clips=[pcm.clip("latch",fx.sourceFrame("door",5)),pcm.clip("cut",fx.frame(4)),pcm.clip("spill",fx.sourceFrame("door",1)),
        pcm.clip("bolt",fx.event("bolt")),pcm.clip("lost",fx.event("90.0"))];
    return d.overlay(fx.session(clips),[d.member("world",world),d.member("picture",picture)]);
}
fn revision()->j.Json {
    let picture=fx.picture([fx.shot("approach",2),d.overlay(fx.shot("door",30),[v.whole("inFrame",3)])]);
    let world=fx.world([fx.entry("28.0",28)],[v.str("bolt","28.0")]);
    return j.object([d.member("picture",picture),d.member("world",world)]);
}
fn test_reconform_pairs_moved_fixed_and_removed_spots_and_new_collisions()->Bool {
    let result=edit.reconform(project(),assets(),revision());
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let changes=v.rows(report,"changes");
    let collisions=v.rows(report,"collisions").map(fn(row)=>d.get(row,"clips"));
    let trimmed=d.text(d.get(changes.at_or(2,j.null()),"after"),"issue");
    let missing=d.text(d.get(changes.at_or(4,j.null()),"after"),"issue");
    let before=result.fold(fn(x)=>x.before.samples,fn(e)=>[]);
    let after=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return changes.map(fn(x)=>v.key(x))==["latch","cut","spill","bolt","lost"] &&
        changes.map(fn(x)=>d.text(x,"status"))==["moved","unchanged","unresolved","moved","unresolved"] &&
        changes.map(fn(x)=>d.get(x,"shiftSamples"))==[v.number(-2560f64),v.number(0f64),j.null(),v.number(960f64),j.null()] &&
        trimmed=="source-frame-trimmed" && missing=="missing-world-event" && collisions==[j.array([j.text("cut"),j.text("latch")])] &&
        length(before)==32*320*2 && length(after)==length(before) && m.abs(after.at_or(2560,0f64)-1f64)<1e-9f64 &&
        m.abs(before.at_or(2560,0f64)-1f64)<1e-9f64 && after.at_or(7680,1f64)==0f64;
}
fn test_revised_session_requires_preview_permission_to_skip_unresolved()->Bool {
    let result=edit.reconformEditorial(project(),assets(),revision());
    let updated=result.fold(fn(o)=>o.session,fn(e)=>j.null());
    let skipped=mix.render(updated,assets(),j.object([v.flag("allowUnresolved",true)]));
    return d.get(updated,"picture")==d.get(revision(),"picture") &&
        mix.render(updated,assets(),j.object([]))==Err("Resolve the missing editorial spots or preview with allowUnresolved") &&
        skipped.fold(fn(x)=>x.value.samples,fn(e)=>[])==result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
}
fn cut(frames:u32,fps:u32)->j.Json {
    return j.object([v.whole("fps",fps),v.entries("shots",[fx.shot("one",frames)])]);
}
fn test_graph_resolves_missing_event_excludes_existing_and_cross_track_collisions()->Bool {
    let spot=j.object([v.whole("samples",7)]);
    let rows=[stereo.clip("lost",fx.event("tick"),"dry",1),stereo.clip("tail",spot,"dry",1),
        stereo.clip("pair",spot,"dry",1),stereo.clip("other",spot,"wet",1)];
    let session=d.overlay(stereo.session(rows),[d.member("picture",cut(1,1000))]);
    let world=j.object([v.whole("simulationRate",8000),v.entries("events",[fx.entry("tick",7)])]);
    let update=j.object([d.member("picture",cut(2,1000)),d.member("world",world)]);
    let source=pcm.asset("tap",pcm.mono(8000,[0.25f64,0.5f64,0.25f64,-0.5f64,0.5f64,1f64]));
    let result=edit.reconformEditorial(session,[source],update);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let changes=v.rows(report,"changes");
    let collisions=v.rows(report,"collisions");
    let before=result.fold(fn(x)=>x.before.samples,fn(e)=>[]);
    let after=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return changes.map(fn(x)=>d.text(x,"status"))==["resolved","trimmed","trimmed","trimmed"] &&
        !d.has(changes.at_or(0,j.null()),"beforeRange") && d.get(changes.at_or(1,j.null()),"beforeRange")==pcm.range(6,8) &&
        d.get(changes.at_or(1,j.null()),"afterRange")==pcm.range(6,12) && length(collisions)==2 &&
        collisions.map(fn(x)=>d.get(x,"clips"))==[j.array([j.text("lost"),j.text("tail")]),j.array([j.text("lost"),j.text("pair")])] &&
        v.value(report,"peak")==4f64 && v.value(report,"headroom")==0.25f64 && before.at_or(14,0f64)==0.375f64 &&
        before.drop(16)==buffer_fill(16,0f64).freeze() && after.at_or(22,0f64)==1f64;
}
fn test_graph_frame_only_motion_and_invalid_revision_budgets()->Bool {
    let clip=stereo.clip("pinned",j.object([v.whole("samples",9)]),"dry",1);
    let source=d.overlay(stereo.session([clip]),[d.member("picture",cut(4,1000))]);
    let result=edit.reconformEditorial(source,stereo.assets(),j.object([d.member("picture",cut(2,500))]));
    let delta=result.fold(fn(x)=>v.rows(x.report,"changes").at_or(0,j.null()),fn(e)=>j.null());
    let huge=j.object([d.member("picture",cut(500001,1000))]);
    return d.text(delta,"status")=="moved" && v.value(delta,"shiftSamples")==0f64 &&
        edit.reconformEditorial(source,stereo.assets(),huge)==Err("Reconform pair exceeds its combined PCM budget") &&
        edit.reconform(source,stereo.assets(),j.object([]))==Err("Give the revised picture, world ledger, tempo map, or clock map") &&
        edit.reconform(source,stereo.assets(),j.object([v.whole("sampleRate",16000)]))==Err("Give the revised picture, world ledger, tempo map, or clock map");
}
