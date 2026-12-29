module Studio.MediaGraphSampleTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_sample.ink" as s;
import "../src/media_graph_sample_edit.ink" as edit;
import "../src/media_graph_sample_play.ink" as play;
import "../src/media_graph_audio.ink" as a;
import "../src/portauthor_document.ink" as d;
import "../src/js_math.ink" as m;

fn source(rate:u32,channels:u32,n:u32)->j.Json {
    return j.object([v.str("id","recording"),v.whole("sampleRate",rate),v.whole("channels",channels),v.whole("frames",n)]);
}
fn clip(id:String,first:u32,last:u32)->j.Json {
    return j.object([v.str("id",id),v.whole("from",first),v.whole("to",last)]);
}
fn base(rate:u32,channels:u32,n:u32)->j.Json {
    return s.document(source(rate,channels,n),[],[clip("original",0,n)],[]);
}
fn mark(id:String,at:u32)->j.Json {return j.object([v.str("id",id),v.whole("at",at)]);}
fn validate(rows:List<j.Json>)->Result<j.Json,String> {
    return s.validate(s.document(source(8,1,8),rows,[clip("one",0,8)],[]));
}
fn test_validation_orders_source_markers_and_defaults()->Bool {
    let doc=s.validate(s.document(source(8,1,8),[mark("end",7),mark("first",0)],[clip("one",0,8)],[]));
    let rows=doc.fold(fn(x)=>v.rows(x,"markers"),fn(e)=>[]);
    let first=rows.at_or(0,j.null());
    return length(rows)==2 && v.key(first)=="first" && d.text(first,"kind")=="slice" &&
        doc.fold(fn(x)=>d.get(v.rows(x,"clips").at_or(0,j.null()),"reverse")==j.boolean(false),fn(e)=>false);
}
fn test_invalid_source_markers_clips_and_budget()->Bool {
    let bad=d.overlay(source(8,1,8),[v.str("asset","xyz")]);
    let duplicate="Markers need unique IDs and source frames";
    let beyond=s.document(source(8,64,500000),[],[clip("first",0,500000),clip("second",0,1)],[]);
    return s.validate(s.document(bad,[],[clip("x",0,8)],[]))==Err("Invalid sample edit source") &&
        validate([mark("m",1),mark("m",2)])==Err(duplicate) && validate([mark("n",2),mark("m",2)])==Err(duplicate) &&
        validate([mark("leading",0)])==Err("Invalid sample marker") && validate([mark("constructor",3)])==Err("Invalid sample marker") &&
        validate([mark("end",8)])==Err("Invalid sample marker") &&
        s.validate(s.document(source(8,1,8),[],[clip("x",3,3)],[]))==Err("Invalid sample clip range") &&
        s.validate(s.document(source(8,1,8),[],[clip("x",0,3),clip("x",4,8)],[]))==Err("Clip IDs must be unique") &&
        s.validate(beyond)==Err("Sample edit exceeds the output PCM budget");
}
fn changes()->List<j.Json> {
    return [j.object([v.str("op","add"),v.str("id","hit"),v.whole("at",1),v.str("label","click")]),
        j.object([v.str("op","splitHit"),v.str("id","hit")]),
        j.object([v.str("op","assemble"),v.entries("clips",[
            j.object([v.str("id","A"),v.str("slice","leading")]),
            j.object([v.str("id","B"),v.str("slice","hit-body"),v.flag("reverse",true)])])])];
}
fn ramp()->a.Audio {return a.Audio{sampleRate:8,channels:1,samples:[0.125f64,0.25f64,0.375f64,0.5f64,0.625f64,0.75f64,0.875f64,1f64]};}
fn edited()->j.Json {return edit.edit(base(8,1,8),changes()).fold(fn(x)=>x,fn(e)=>j.null());}
fn test_graph_splits_and_assembles_by_slice()->Bool {
    let start=base(8,1,8);
    let result=edit.editSample(start,changes());
    let project=result.fold(fn(x)=>x.value,fn(e)=>j.null());
    let markers=v.rows(project,"markers");
    let hit=markers.at_or(0,j.null());
    let render=play.renderSampleEdit(ramp(),project,j.object([]));
    let pcm=render.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let clips=render.fold(fn(x)=>v.rows(x.report,"clips"),fn(e)=>[]);
    return length(v.rows(start,"markers"))==0 && markers.map(fn(x)=>v.index(x,"at"))==[1,2,5] &&
        markers.map(fn(x)=>d.text(x,"kind"))==["attack","body","tail"] && d.text(hit,"label")=="click" &&
        pcm==[0.125f64,0.625f64,0.5f64,0.375f64] && clips.map(fn(x)=>v.index(x,"start"))==[0,1];
}
fn test_single_slice_and_marker_preview_use_source_pcm()->Bool {
    let project=edited();
    let slice=play.render(ramp(),project,j.object([v.str("slice","hit-body")]));
    let marker=play.auditionSampleEdit(ramp(),project,j.object([v.str("marker","hit"),v.whole("before",1),v.whole("after",2)]));
    let clip=slice.fold(fn(x)=>v.rows(x.report,"clips").at_or(0,j.null()),fn(e)=>j.null());
    return d.text(clip,"kind")=="body" && !d.has(clip,"reverse") &&
        slice.fold(fn(x)=>x.value.samples==[0.375f64,0.5f64,0.625f64],fn(e)=>false) &&
        marker.fold(fn(x)=>x.alternatives.hardCut==None && v.index(x.report,"center")==1 &&
            x.value.samples==[0.125f64,0.25f64,0.375f64],fn(e)=>false);
}
fn move(id:String,at:u32)->j.Json {return j.object([v.str("op","move"),v.str("id",id),v.whole("at",at)]);}
fn test_edit_batch_allows_marker_swap_but_rejects_final_collisions()->Bool {
    let doc=edited();
    let result=edit.edit(doc,[move("hit",2),move("hit-body",1),j.object([v.str("op","delete"),v.str("id","hit-tail")])]);
    let ids=result.fold(fn(x)=>v.rows(x,"markers").map(fn(row)=>v.key(row)),fn(e)=>[]);
    return ids==["hit-body","hit"] && length(v.rows(doc,"markers"))==3 &&
        edit.edit(doc,[move("hit",2)])==Err("Markers need unique IDs and source frames") &&
        edit.edit(doc,[move("hit",4),move("missing",0)])==Err("Unknown sample marker missing") &&
        edit.edit(doc,[j.object([v.str("op","add"),v.str("id","fresh"),v.whole("at",0),v.whole("strength",1)])])==Err("Invalid add marker edit") &&
        edit.edit(doc,buffer_fill(513,j.null()).freeze())==Err("Sample edit needs up to 512 operations");
}
fn join(left:String,right:String,frames:u32,curve:String)->j.Json {
    return j.object([v.str("op","crossfade"),v.str("left",left),v.str("right",right),v.whole("frames",frames),v.str("curve",curve)]);
}
fn assemble(left:j.Json,right:j.Json)->j.Json {return j.object([v.str("op","assemble"),v.entries("clips",[left,right])]);}
fn stereoProject()->j.Json {
    let list=[assemble(clip("first",1,7),clip("second",4,10)),j.object([v.str("op","reverse"),v.str("id","second")]),
        j.object([v.str("op","trim"),v.str("id","second"),v.whole("head",1),v.whole("tail",1)]),
        j.object([v.str("op","slip"),v.str("id","second"),v.whole("frames",1)]),join("first","second",2,"linear")];
    return edit.edit(base(8000,2,12),list).fold(fn(x)=>x,fn(e)=>j.null());
}
fn stereo(frames:List<u32>)->List<f64> {
    var out:Buffer<f64>=Buffer.empty();
    for i in frames {
        let x=f64_from_u32(i)/12f64;
        out=out.push(x).push(-x);
    }
    return out.freeze();
}
fn stereoSource()->a.Audio {return a.Audio{sampleRate:8000,channels:2,samples:stereo([0,1,2,3,4,5,6,7,8,9,10,11])};}
fn handles(left:String,right:String,n:u32)->j.Json {
    return j.object([v.str("left",left),v.str("right",right),v.whole("before",n),v.whole("after",n)]);
}
fn test_source_first_stereo_join_and_dry_preview()->Bool {
    let doc=stereoProject();
    let pcm=stereoSource();
    let render=play.render(pcm,doc,j.object([]));
    let at=render.fold(fn(x)=>v.index(v.rows(x.report,"joins").at_or(0,j.null()),"at"),fn(e)=>0);
    let data=render.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    let joined=play.auditionSampleEdit(pcm,doc,handles("first","second",2));
    let dry=joined.fold(fn(x)=>x.alternatives.hardCut.fold(fn(y)=>y.samples,fn(u)=>[]),fn(e)=>[]);
    return at==4 && length(data)==16 && data.take(8)==stereo([1,2,3,4]) && data.drop(12)==stereo([7,6]) &&
        m.abs(data.at_or(8,0f64)-19f64/36f64)<1e-12f64 && m.abs(data.at_or(10,0f64)-22f64/36f64)<1e-12f64 &&
        data.at_or(8,0f64)== -data.at_or(9,1f64) && data.at_or(10,0f64)== -data.at_or(11,1f64) &&
        dry==stereo([5,6,9,8]) && joined.fold(fn(x)=>x.value.samples==data.drop(4).take(12),fn(e)=>false);
}
fn test_equal_power_headroom_shared_across_ranges_and_comparison()->Bool {
    let pcm=a.Audio{sampleRate:8000,channels:1,samples:buffer_fill(12,1f64).freeze()};
    let edits=[assemble(clip("one",0,8),clip("two",4,12)),join("one","two",3,"equal-power")];
    let doc=edit.edit(base(8000,1,12),edits).fold(fn(x)=>x,fn(e)=>j.null());
    let wide=play.render(pcm,doc,j.object([]));
    let crop=play.render(pcm,doc,j.object([v.whole("firstSample",0),v.whole("endSample",3)]));
    let preview=play.audition(pcm,doc,handles("one","two",1));
    let gain=wide.fold(fn(x)=>v.value(x.report,"gain"),fn(e)=>0f64);
    let croppedGain=crop.fold(fn(x)=>v.value(x.report,"gain"),fn(e)=>-1f64);
    let data=wide.fold(fn(x)=>x.value.samples,fn(e)=>[]);
    return gain==croppedGain && gain<1f64 && gain>0f64 && data.at_or(6,0f64)==1f64 &&
        crop.fold(fn(x)=>x.value.samples==data.take(3),fn(e)=>false) &&
        preview.fold(fn(x)=>v.value(x.report,"gain")==gain && x.hardCut.fold(fn(y)=>y.samples==[gain,gain],fn(u)=>false),fn(e)=>false);
}
fn test_reject_mismatched_pcm_ranges_and_joins()->Bool {
    let doc=stereoProject();
    let sound=stereoSource();
    let trim=j.object([v.str("op","trim"),v.str("id","second"),v.whole("head",3)]);
    return edit.edit(doc,[trim])==Err("Crossfades overlap or exceed a clip") &&
        edit.edit(doc,[join("second","first",0,"linear")])==Err("A join needs adjacent clips in playback order") &&
        edit.edit(doc,[join("first","second",0,"linear")]).fold(fn(x)=>length(v.rows(x,"joins"))==0,fn(e)=>false) &&
        play.render(ramp(),doc,j.object([]))==Err("PCM does not match the sample edit source") &&
        play.render(sound,doc,j.object([v.num("endSample",-1f64)]))==Err("Sample render is outside the playback range") &&
        play.render(sound,doc,j.object([v.str("slice","no")]))==Err("Unknown sample slice no") &&
        play.audition(sound,doc,handles("first","second",0))==Err("Audition handles need a nonempty range of up to two seconds on each side");
}
