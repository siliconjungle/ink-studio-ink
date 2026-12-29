module Studio.MediaGraphCatalogTests;
import "std:json" as j;
import "../src/media_graph_audio.ink" as a;
import "../src/media_graph_catalog.ink" as c;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;
fn sample()->j.Json {
    let license=j.object([v.str("id","CC0-1.0"),v.str("credit","Ink test")]);
    return j.object([v.str("id","strike"),v.str("label","strike"),v.str("material","metal"),v.str("articulation","struck"),
        v.str("pitch","A4"),d.member("license",license)]);
}
fn origin()->j.Json {
    return j.object([v.str("kind","mic"),v.str("name","bench"),v.whole("firstSample",200),v.whole("endSample",204)]);
}
fn options()->j.Json {
    return j.object([d.member("sample",sample()),d.member("source",origin()),v.whole("firstSample",1),v.whole("endSample",4)]);
}
fn pcm()->a.Audio {return a.Audio{sampleRate:8000,channels:1,samples:[0.125f64,0.25f64,0.5f64,0.75f64]};}
fn raw()->j.Json {return c.capture(pcm(),options()).fold(fn(x)=>x.entry,fn(e)=>j.null());}
fn test_absolute_mic_capture_frames_pitch_and_length()->Bool {
    let capture=c.capture(pcm(),options());
    let entry=capture.fold(fn(x)=>x.entry,fn(e)=>j.null());
    let source=d.get(entry,"source");
    let first=v.index(source,"firstSample");
    let end=v.index(source,"endSample");
    let samples=capture.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return first==201 && end==204 && samples==[0.25f64,0.5f64,0.75f64] &&
        v.value(entry,"duration")==3f64/8000f64 && v.index(entry,"pitch")==69 && d.get(entry,"tags")==j.array([]) &&
        c.captureSample(pcm(),options())==capture && c.entry(entry)==Ok(d.overlay(v.omit(entry,["pitch"]),[v.whole("pitch",69)]));
}
fn test_normalize_pitch_spelling_and_fractional_values()->Bool {
    let row=raw();
    return c.pitchOf(j.text("C♯-1"))==Ok(1f64) && c.pitchOf(j.text("G9"))==Ok(127f64) &&
        c.pitchOf(j.text("Db4"))==Ok(61f64) && c.pitchOf(j.text("b♭3"))==Ok(58f64) &&
        c.entry(d.overlay(row,[v.num("pitch",69.14f64)])).fold(fn(x)=>v.value(x,"pitch")==69.14f64,fn(e)=>false) &&
        c.entry(d.overlay(row,[v.str("pitch","C")])).fold(fn(x)=>false,fn(e)=>true) &&
        c.entry(d.overlay(row,[v.str("pitch","B9")])).fold(fn(x)=>false,fn(e)=>true) &&
        c.entry(d.overlay(row,[v.num("pitch",127.01f64)])).fold(fn(x)=>false,fn(e)=>true);
}
fn test_catalog_tags_license_recipe_and_source_match()->Bool {
    let tags=v.entries("tags",[j.text("metal"),j.text("impact"),j.text("metal")]);
    let metadata=d.overlay(v.omit(sample(),["license"]),[tags]);
    let recipe=j.object([v.str("format","ink-studio/sound-recipe"),v.whole("version",1),v.str("family","impact"),v.whole("seed",7)]);
    let source=d.overlay(origin(),[v.whole("sampleRate",8000),d.member("recipe",recipe)]);
    let result=c.describe(pcm(),metadata,source);
    let entry=result.fold(fn(x)=>x,fn(e)=>j.null());
    let resolved=d.get(d.get(entry,"source"),"recipe");
    let bad=d.overlay(source,[v.whole("endSample",205)]);
    return v.key(d.get(entry,"license"))=="unknown" && d.get(entry,"tags")==j.array([j.text("metal"),j.text("impact")]) &&
        v.key(resolved)=="impact" && v.index(d.get(resolved,"render"),"sampleRate")==48000 &&
        c.describe(pcm(),metadata,bad)==Err("A sample needs a named source and a matching absolute sample range") &&
        c.describe(pcm(),d.overlay(metadata,[v.whole("frames",1)]),source)==Err("Invalid audio sample metadata");
}
fn test_catalog_rejects_unsafe_ranges_and_invalid_tags()->Bool {
    let row=raw();
    let invalid=d.overlay(origin(),[v.num("firstSample",9007199254740990f64)]);
    let tagError="Invalid audio sample tags or license";
    let invalidSource=d.overlay(d.get(row,"source"),[v.whole("gain",0)]);
    return c.captureSample(pcm(),d.overlay(options(),[d.member("source",invalid)]))==Err("Capture source does not match the input audio") &&
        c.capture(pcm(),d.overlay(options(),[v.whole("endSample",5)]))==Err("Capture range is outside the audio or has an invalid source") &&
        c.entry(d.overlay(row,[v.entries("tags",buffer_fill(33,j.text("x")).freeze())]))==Err(tagError) &&
        c.entry(d.overlay(row,[v.entries("tags",[j.text(" 　")])]))==Err(tagError) &&
        c.entry(d.overlay(row,[d.member("source",invalidSource)]))==Err("A sample needs a named source and a matching absolute sample range") &&
        c.entry(d.overlay(row,[v.str("asset","hex")]))==Err("Invalid audio sample catalog entry") &&
        c.entry(d.overlay(row,[v.num("duration",0.00038f64)]))==Err("Invalid audio sample catalog entry");
}
