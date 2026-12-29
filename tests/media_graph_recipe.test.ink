module Studio.MediaGraphRecipeTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_recipe.ink" as r;
import "../src/portauthor_document.ink" as d;

fn source(family:String,seed:f64)->j.Json {
    return j.object([v.str("format","ink-studio/sound-recipe"),v.whole("version",1),v.str("family",family),v.num("seed",seed)]);
}
fn test_validate_family_version_seed_and_settings()->Bool {
    let valid=source("impact",8f64);
    let wrong=d.overlay(valid,[v.whole("version",2)]);
    let render=j.object([v.whole("sampleRate",44100),v.whole("duration",40)]);
    let error="Expected a version 1 sound recipe with a known family and an integer seed";
    return r.normalize(source("impact",0.5f64)).fold(fn(x)=>false,fn(e)=>true) &&
        r.normalize(wrong)==Err(error) && r.normalize(source("unknown",1f64))==Err(error) &&
        r.normalize(d.overlay(valid,[v.str("id","constructor")]))==Err(error) &&
        r.normalize(d.overlay(valid,[d.member("render",render)]))==Err("Sound recipes need a bounded duration, sample rate, peak and WAV encoding");
}
fn test_recipe_family_defaults_are_stable()->Bool {
    let names=["confirm","warning","pickup","impact","jump","charge"];
    let rows=names.map(fn(name)=>r.normalize(source(name,73f64)).fold(fn(x)=>x,fn(e)=>j.null()));
    let settings=rows.map(fn(row)=>d.get(row,"render"));
    return rows.map(fn(row)=>v.key(row))==names &&
        settings.map(fn(row)=>v.value(row,"duration"))==[0.26f64,0.58f64,0.42f64,0.31f64,0.36f64,0.92f64] &&
        foldl(settings,true,fn(row)=>fn(ok)=>ok && v.index(row,"sampleRate")==48000 && v.value(row,"peak")==0.75f64 &&
            d.text(row,"encoding")=="pcm24") && foldl(rows,true,fn(row)=>fn(ok)=>ok && !d.has(row,"shape") && r.normalize(row)==Ok(row));
}
fn step(at:f64,offset:f64)->j.Json {return j.object([v.num("at",at),v.num("semitones",offset)]);}
fn setup()->j.Json {
    let synth=j.object([d.member("pitchSweep",j.object([v.num("toSemitones",-24f64)])),
        v.entries("pitchSteps",[step(0f64,0f64),step(0.5f64,2f64)]),v.num("pulseWidth",0.05f64),
        d.member("noise",j.object([])),d.member("retrigger",j.object([v.entries("positions",[v.number(0f64),v.number(0.5f64)])])),
        d.member("filter",j.object([v.whole("fromHz",20),v.whole("toHz",3920)])),d.member("punch",j.object([]))]);
    return d.overlay(source("impact",-11f64),[d.member("render",j.object([v.whole("sampleRate",8000)])),
        d.member("shape",j.object([])),d.member("synth",synth),d.member("retro",j.object([]))]);
}
fn test_optional_control_defaults_and_normalization()->Bool {
    let row=r.normalize(setup()).fold(fn(x)=>x,fn(e)=>j.null());
    let synth=d.get(row,"synth");
    let retro=d.get(row,"retro");
    return r.normalize(row)==Ok(row) && v.value(d.get(row,"shape"),"attackReferenceDuration")==0.31f64 &&
        v.value(d.get(synth,"retrigger"),"gate")==0.8f64 && v.value(d.get(synth,"pitchSweep"),"curve")==1f64 &&
        v.value(d.get(synth,"noise"),"level")==0.4f64 && d.text(d.get(synth,"noise"),"color")=="white" &&
        d.text(d.get(synth,"filter"),"type")=="lowpass" && v.index(d.get(synth,"punch"),"decayMs")==24 &&
        v.index(retro,"rateHz")==8000 && d.text(retro,"interpolation")=="hold" && v.value(retro,"wet")==1f64;
}
fn test_control_bounds_and_subframe_retrigger()->Bool {
    let row=setup();
    let short=j.object([d.member("retrigger",j.object([v.entries("positions",[v.number(0f64),v.number(0.0001f64)])]))]);
    let order=j.object([v.entries("pitchSteps",[step(0f64,0f64),step(0f64,1f64)])]);
    let high=j.object([d.member("filter",j.object([v.whole("fromHz",20),v.whole("toHz",3921)]))]);
    return r.normalize(d.overlay(row,[d.member("synth",short)]))==Err(r.attackError()) &&
        r.normalize(d.overlay(row,[d.member("synth",order)])).fold(fn(x)=>false,fn(e)=>true) &&
        r.normalize(d.overlay(row,[d.member("synth",high)])).fold(fn(x)=>false,fn(e)=>true) &&
        r.normalize(d.overlay(row,[d.member("retro",j.object([v.whole("bits",1)]))])).fold(fn(x)=>false,fn(e)=>true) &&
        r.normalize(d.overlay(row,[d.member("shape",j.object([v.num("attack",3.1f64)]))]))==Err("Invalid sound recipe shape control attack");
}
