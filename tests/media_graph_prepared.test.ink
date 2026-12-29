module Studio.MediaGraphPreparedTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_prepared.ink" as session;
import "../src/portauthor_document.ink" as d;
import "media_graph_stereo.ink" as stereo;
import "media_graph_edit_audio.ink" as pcm;

fn test_prepared_track_fingerprint_and_additive_window()->Bool {
    let doc=stereo.session([stereo.dry(),stereo.wet(),stereo.lost()]);
    let wet=session.prepare(doc,stereo.assets(),Some("wet"));
    let input=buffer_fill(8,0.125f64).freeze();
    let preview=wet.fold(fn(s)=>session.write(s,input,4f64,8f64),fn(e)=>Err(e));
    let active=wet.fold(fn(s)=>session.fingerprint(s,3f64,6f64),fn(e)=>[]);
    let key=j.array([stereo.wet(),v.number(4f64),pcm.range(3,7),j.array([j.null()])]);
    return wet.fold(fn(s)=>length(s.clips)==1 && length(s.unresolved)==0 && length(session.fingerprint(s,0f64,3f64))==0 &&
        length(session.fingerprint(s,7f64,8f64))==0,fn(e)=>false) && active==[key] &&
        preview==Ok([0.625f64,1.125f64,-0.875f64,-1.375f64,1.125f64,2.125f64,0.125f64,0.125f64]) &&
        input==buffer_fill(8,0.125f64).freeze();
}
fn test_cropped_comp_matches_full_mix_and_fingerprint_retains_source_docs()->Bool {
    let ranges=[j.object([v.str("take","wet"),v.num("fromOffset",-1f64),v.whole("toOffset",2),v.whole("fadeSamples",1)])];
    let options=j.object([d.member("a",pcm.source("tap",1)),d.member("wet",pcm.source("alt",1))]);
    let clip=d.overlay(stereo.dry(),[d.member("takes",options),v.entries("comp",ranges)]);
    let source=pcm.marker("observed",1,8000,4);
    let project=d.overlay(stereo.session([clip]),[d.member("sourceEdits",j.object([d.member("alt",source)]))]);
    let assets=stereo.assets().concat([pcm.asset("alt",pcm.mono(8000,[0f64,0.3f64,0.6f64,0f64]))]);
    let prepared=session.prepare(project,assets,None);
    let full=prepared.fold(fn(s)=>session.write(s,buffer_fill(32,0f64).freeze(),0f64,16f64),fn(e)=>Err(e));
    let cropped=prepared.fold(fn(s)=>session.write(s,buffer_fill(4,0f64).freeze(),3f64,5f64),fn(e)=>Err(e));
    let key=prepared.fold(fn(s)=>session.fingerprint(s,5f64,6f64).at_or(0,j.null()),fn(e)=>j.null());
    return v.items(key).at_or(3,j.null())==j.array([j.null(),source]) && cropped==Ok([1.2f64,1.2f64,-2f64,-3f64]) &&
        full.fold(fn(samples)=>cropped==Ok(samples.drop(6).take(4)),fn(e)=>false);
}
fn test_unresolved_blocks_write_but_keeps_placed_clip_fingerprints()->Bool {
    let doc=stereo.session([stereo.dry(),stereo.lost(),stereo.wet()]);
    let prepared=session.prepare(doc,stereo.assets(),None);
    let unresolved=prepared.fold(fn(x)=>x.unresolved,fn(e)=>[]);
    let keys=prepared.fold(fn(x)=>session.fingerprint(x,3f64,4f64),fn(e)=>[]);
    let preview=prepared.fold(fn(x)=>session.write(x,[0f64,0f64],3f64,4f64),fn(e)=>Err(e));
    return unresolved==["lost"] && length(keys)==2 && v.items(keys.at_or(0,j.null())).at_or(0,j.null())==stereo.dry() &&
        preview==Err("Resolve session editorial spots: lost") &&
        session.prepare(doc,stereo.assets(),Some("missing"))==Err("Unknown session editorial track missing");
}
