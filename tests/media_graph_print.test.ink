module Studio.MediaGraphPrintTests;
import "std:json" as j;
import "../src/media_graph_audio.ink" as a;
import "../src/media_graph_print.ink" as p;
import "../src/media_graph_provenance.ink" as meta;
import "../src/media_graph_sample_play.ink" as play;
import "../src/media_graph_records.ink" as v;
import "../src/portauthor_document.ink" as d;

fn mark(id:String,at:u32)->j.Json {return j.object([v.str("id",id),v.whole("at",at),v.str("kind","attack")]);}
fn node(name:String)->j.Json {return j.object([v.str("node",name)]);}
fn hash()->String {return "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";}
fn settings()->j.Json {
    let sample=j.object([v.str("id","station"),v.str("label","Station relay"),v.str("material","metal")]);
    let range=j.object([v.whole("firstSample",16),v.whole("endSample",224)]);
    let dry=j.object([d.member("target",j.object([v.str("output","clean")])),v.entries("chain",[node("original")])]);
    let inputs=j.object([d.member("render",j.object([v.num("duration",0.06f64)]))]);
    let wet=j.object([d.member("target",node("rack/fx")),v.entries("chain",[node("original"),node("rack/bank"),node("rack/fx")]),
        d.member("inputs",inputs)]);
    return j.object([d.member("sample",sample),d.member("range",range),v.entries("markers",[mark("hit",40),mark("echo",120)]),
        v.whole("seed",711),v.str("projectHash",hash()),d.member("source",j.object([v.str("reference","fixture")])),
        d.member("traces",j.object([d.member("dry",dry),d.member("wet",wet)]))]);
}
fn clean()->a.Audio {return a.Audio{sampleRate:8000,channels:1,samples:buffer_fill(256,0f64).set(40,0.5f64).freeze()};}
fn effect()->a.Audio {return a.Audio{sampleRate:8000,channels:2,samples:buffer_fill(960,0f64).set(240,0.5f64).freeze()};}
fn takes()->p.Sources {return p.Sources{dry:Some(clean()),wet:Some(effect())};}
fn checkSamples(print:p.Print)->Bool {
    let dry=print.audio.dry.fold(fn(x)=>x,fn(u)=>clean());
    let wet=print.audio.wet.fold(fn(x)=>x,fn(u)=>effect());
    return dry.channels==1 && wet.channels==2 && length(dry.samples)==208 && length(wet.samples)==416 &&
        dry.samples.at_or(24,0f64)==0.5f64 && wet.samples.at_or(48,1f64)==0f64 && wet.samples.at_or(208,0f64)==0.5f64 &&
        d.get(print.report,"takes")==j.array([j.text("dry"),j.text("wet")]);
}
fn test_paired_graph_print_tap_ranges_and_provenance()->Bool {
    let result=p.printAudio(takes(),settings(),42f64,0.25f64);
    let entries=result.fold(fn(x)=>x.entries,fn(e)=>j.null());
    let dry=d.get(entries,"dry");
    let wet=d.get(entries,"wet");
    let info=d.get(wet,"print");
    let seed=v.index(info,"seed");
    let chain=v.rows(info,"chain").map(fn(x)=>d.text(x,"node"));
    let source=d.get(wet,"source");
    return seed==711 && v.value(info,"time")==0.25f64 && v.key(dry)=="station-dry" && v.key(wet)=="station-wet" &&
        d.text(wet,"label")=="Station relay (wet)" && d.text(source,"name")=="rack/fx" && d.text(d.get(dry,"source"),"name")=="clean" &&
        v.index(source,"firstSample")==16 && v.index(source,"endSample")==224 && d.text(source,"reference")=="fixture" &&
        v.rows(info,"markers")==[mark("hit",24),mark("echo",104)] && chain==["original","rack/bank","rack/fx"] &&
        v.value(d.get(d.get(info,"inputs"),"render"),"duration")==0.06f64 && d.text(info,"projectHash")==hash() &&
        result.fold(fn(x)=>checkSamples(x),fn(e)=>false);
}
fn test_print_reopens_marker_as_local_stereo_slice()->Bool {
    let result=p.prepare(takes(),settings(),p.defaults());
    let entry=result.fold(fn(x)=>d.get(x.entries,"wet"),fn(e)=>j.null());
    let pcm=result.fold(fn(x)=>x.audio.wet.fold(fn(y)=>y,fn(u)=>effect()),fn(e)=>effect());
    let doc=meta.edit(entry).fold(fn(x)=>x,fn(e)=>j.null());
    let audio=play.render(pcm,doc,j.object([v.str("slice","echo")]));
    let samples=audio.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let start=samples.at_or(0,0f64);
    return start==0.5f64 && length(samples)==208 && samples.at_or(1,1f64)==0f64 &&
        v.key(d.get(doc,"source"))=="station-wet" && v.index(d.get(doc,"source"),"frames")==208 &&
        v.rows(doc,"markers")==[mark("hit",24),mark("echo",104)];
}
fn test_single_take_defaults_and_explicit_time()->Bool {
    let sample=j.object([v.str("id","single"),v.str("label","Single")]);
    let raw=j.object([d.member("sample",sample),v.num("time",-3f64)]);
    let result=p.printAudio(p.Sources{dry:None,wet:Some(effect())},raw,-7f64,5f64);
    let row=result.fold(fn(x)=>d.get(x.entries,"wet"),fn(e)=>j.null());
    let info=d.get(row,"print");
    return v.key(row)=="single" && d.text(row,"label")=="Single" && v.value(info,"time")== -3f64 &&
        v.value(info,"seed")== -7f64 && d.text(d.get(row,"source"),"name")=="wet" &&
        result.fold(fn(x)=>x.audio.dry==None && x.audio.wet==Some(effect()),fn(e)=>false);
}
fn test_reject_misaligned_takes_markers_and_traces()->Bool {
    let o=settings();
    let range=d.overlay(o,[d.member("range",j.object([v.whole("firstSample",16),v.whole("endSample",500)]))]);
    let noEnd=d.overlay(o,[d.member("range",j.object([v.whole("firstSample",16)]))]);
    let end=d.overlay(o,[v.entries("markers",[mark("edge",224)])]);
    let ctx=p.defaults();
    let pairError="Paired prints need the same sample rate and an explicit end when tap lengths differ";
    let bad=p.Sources{..takes(),wet:Some(a.Audio{..effect(),sampleRate:8001})};
    let extra=p.Sources{..takes(),dry:None};
    return p.prepare(takes(),range,ctx)==Err("Audio print range is outside a selected tap") &&
        p.prepare(takes(),noEnd,ctx)==Err(pairError) && p.prepare(bad,o,ctx)==Err(pairError) &&
        p.prepare(takes(),end,ctx)==Err("Audio print marker is outside its source window") &&
        p.prepare(extra,o,ctx)==Err("Invalid audio print range or graph references") &&
        p.prepare(takes(),d.overlay(o,[v.str("projectHash","f")]),ctx)==Err("Invalid audio print provenance");
}
fn entry()->j.Json {
    return j.object([v.str("id","sample"),v.whole("sampleRate",8000),v.whole("channels",2),v.whole("frames",8),v.str("asset",hash())]);
}
fn provenance()->j.Json {
    return j.object([v.whole("version",1),v.str("take","dry"),v.whole("seed",11),v.num("time",0.5f64),v.entries("markers",[mark("tail",4),mark("start",0)])]);
}
fn test_provenance_validates_nested_data_and_restores_the_source_asset()->Bool {
    let base=provenance();
    let normalized=meta.metadata(base,entry());
    let bad=d.overlay(base,[d.member("inputs",j.object([d.member("constructor",j.object([]))]))]);
    let row=d.overlay(entry(),[d.member("print",base)]);
    let doc=meta.edit(row).fold(fn(x)=>x,fn(e)=>j.null());
    return d.text(d.get(doc,"source"),"asset")==hash() &&
        normalized.fold(fn(x)=>v.rows(x,"markers")==[mark("start",0),mark("tail",4)],fn(e)=>false) &&
        meta.metadata(bad,entry()).fold(fn(x)=>false,fn(e)=>true) &&
        meta.metadata(d.overlay(base,[v.entries("chain",buffer_fill(2001,j.null()).freeze())]),entry())==Err("Invalid audio print provenance") &&
        meta.metadata(d.overlay(base,[v.entries("markers",[mark("end",8)])]),entry())==Err("Invalid sample marker");
}
fn test_json_budget_counts_escaped_utf16_units()->Bool {
    let small=j.object([v.str("x","\n\"😀"),v.entries("numbers",[v.number(0f64),v.number(-1.52f64),j.boolean(true),j.boolean(false),j.null(),j.object([])])]);
    let mixed=repeat_until(6,"\n\"😀a",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,s));
    return v.jsonSize(small)==53f64 && v.jsonSize(j.text(mixed))==450f64;
}
// The surrounding record uses 152 UTF-16 units. Each control character
// expands to six more units in the serialized JSON.
fn exact(extra:String)->j.Json {
    let blocks=repeat_until(19,"\u0001",fn(s)=>false,fn(i)=>fn(s)=>string_concat(s,s));
    let data=string_slice(blocks,0,333308).fold(fn(x)=>x,fn(e)=>"");
    return d.overlay(provenance(),[d.member("assets",j.object([v.str("a",string_concat(data,extra))]))]);
}
fn test_budget_last_allowed()->Bool {return meta.metadata(exact(""),entry()).fold(fn(x)=>true,fn(e)=>false);}
fn test_budget_first_rejected()->Bool {return meta.metadata(exact("x"),entry())==Err("Audio print provenance exceeds its JSON budget");}
