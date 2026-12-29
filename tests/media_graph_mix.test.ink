module Studio.MediaGraphMixTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_mix.ink" as mix;
import "../src/media_graph_assets.ink" as bank;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;
import "media_graph_editorial_fixture.ink" as fx;
import "media_graph_edit_audio.ink" as pcm;
import "media_graph_stereo.ink" as stereo;

fn checkStems(x:mix.Output)->Bool {
    let dry=bank.find(x.stems,"dry").fold(fn(s)=>s.samples,fn(u)=>[]);
    let wet=bank.find(x.stems,"wet").fold(fn(s)=>s.samples,fn(u)=>[]);
    let sum=dry.map_indexed(fn(i)=>fn(value)=>value+wet.at_or(i,0f64));
    return x.stems.map(fn(s)=>s.name)==["dry","wet"] && length(dry)==32 && length(wet)==32 &&
        dry.drop(4).take(8)==[0.25f64,0.5f64,0.25f64,0.5f64,-0.5f64,-0.75f64,0.5f64,1f64] &&
        wet.drop(6).take(8)==[0.125f64,0.25f64,0.125f64,0.25f64,-0.25f64,-0.375f64,0.25f64,0.5f64] &&
        sum==x.value.samples;
}
fn test_graph_stem_peak_sets_one_gain_for_every_output()->Bool {
    let session=stereo.session([stereo.dry(),stereo.wet()]);
    let result=mix.renderEditorial(session,stereo.assets(),j.object([v.flag("stems",true)]));
    let main=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let report=result.fold(fn(x)=>x.report,fn(e)=>j.null());
    let noStems=mix.render(session,stereo.assets(),j.object([]));
    return v.value(report,"peak")==4f64 && v.value(report,"headroom")==0.25f64 && result.fold(fn(x)=>checkStems(x),fn(e)=>false) &&
        main.take(4)==buffer_fill(4,0f64).freeze() && main.drop(14)==buffer_fill(18,0f64).freeze() &&
        main.drop(4).take(10)==[0.25f64,0.5f64,0.375f64,0.75f64,-0.375f64,-0.5f64,0.25f64,0.625f64,0.25f64,0.5f64] &&
        noStems.fold(fn(x)=>v.value(x.report,"peak")==3f64 && length(x.stems)==0 && x.value.samples.at_or(7,0f64)==1f64,fn(e)=>false);
}
fn test_clock_mapped_word_renders_at_edited_sample_with_original_coordinates()->Bool {
    let row=fx.cue();
    let cue=j.object([v.str("id","cue"),d.member("spot",j.object([v.str("cue","phrase")])),v.str("take","main"),
        d.member("takes",j.object([d.member("main",pcm.source("tap",12))]))]);
    let project=fx.mapped([row],[cue]);
    let source=pcm.at(pcm.mono(48000,buffer_fill(40,0f64).freeze()),12,0.5f64);
    let result=mix.render(project,[pcm.asset("tap",source)],j.object([]));
    let spot=result.fold(fn(x)=>d.get(v.rows(x.report,"clips").at_or(0,j.null()),"spot"),fn(e)=>j.null());
    let placed=v.index(spot,"sample");
    let original=d.get(spot,"original");
    let samples=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return placed==v.index(d.get(row,"at"),"sample") && placed==28809 && original==d.get(row,"original") &&
        v.value(original,"sample")==13230f64 && length(samples)==76876 && samples.at_or(placed*2,0f64)==0.5f64 &&
        samples.at_or(placed*2+1,0f64)==0.5f64 && samples.at_or(13230*2,1f64)==0f64;
}
fn test_fade_and_equal_power_comp_hold_relative_to_the_unclipped_take()->Bool {
    let comp=j.object([v.str("take","b"),v.num("fromOffset",-2f64),v.whole("toOffset",3),v.whole("fadeSamples",2),v.str("curve","equal-power")]);
    let fades=j.object([v.whole("inSamples",4),v.whole("outSamples",2),v.str("curve","equal-power")]);
    let takes=j.object([d.member("a",pcm.source("left",4)),d.member("b",pcm.source("right",3))]);
    let clip=d.overlay(stereo.dry(),[v.whole("gain",1),v.entries("comp",[comp]),d.member("fades",fades),d.member("takes",takes),
        d.member("spot",j.object([v.whole("samples",2)]))]);
    let a=pcm.asset("left",pcm.mono(8000,buffer_fill(10,0.2f64).freeze()));
    let b=pcm.asset("right",pcm.mono(8000,buffer_fill(10,0.4f64).freeze()));
    let result=mix.render(stereo.session([clip]),[a,b],j.object([]));
    let data=result.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return m.abs(data.at_or(0,0f64)-0.1414213562373095f64)<1e-12f64 &&
        m.abs(data.at_or(2,0f64)-0.39196888946291297f64)<1e-12f64 && data.at_or(4,0f64)==0.4f64 &&
        m.abs(data.at_or(6,0f64)-0.42426406871192857f64)<1e-12f64 && data.at_or(8,0f64)==0.2f64 &&
        m.abs(data.at_or(12,0f64)-0.1414213562373095f64)<1e-12f64 && data.at_or(14,1f64)==0f64;
}
fn test_graph_requires_explicit_unresolved_preview_and_checks_output_budget()->Bool {
    let session=stereo.session([stereo.lost()]);
    let assets=stereo.assets();
    let options=j.object([v.flag("allowUnresolved",true),v.flag("stems",true)]);
    let result=mix.renderEditorial(session,assets,options);
    let huge=d.overlay(fx.session([]),[d.member("picture",fx.picture([fx.shot("shot",25001)]))]);
    return mix.renderEditorial(session,assets,j.object([]))==Err("Resolve the missing editorial spots or preview with allowUnresolved") &&
        result.fold(fn(x)=>x.value.samples==buffer_fill(32,0f64).freeze() && length(x.stems)==1 && v.value(x.report,"headroom")==1f64,fn(e)=>false) &&
        mix.renderEditorial(session,assets,j.object([v.whole("stems",1)]))==Err("Invalid editorial render options") &&
        mix.renderEditorial(session,assets,j.object([v.flag("preview",true)]))==Err("Invalid editorial render options") &&
        mix.render(huge,[],j.object([]))==Err("Editorial render exceeds its PCM budget");
}
