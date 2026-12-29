module Studio.MediaGraphSamplePlay;
import "std:json" as j;
import "media_graph_records.ink" as v;
import "media_graph_sample.ink" as sample;
import "media_graph_audio.ink" as audio;
import "portauthor_document.ink" as d;
import "portmedia_samples.ink" as kernel;
import "portmedia_core.ink" as signal;
import "js_number.ink" as number;

record Take {project:sample.Project,pcm:signal.Recording,}
record Render {value:audio.Audio,report:j.Json,}
record Audition {value:audio.Audio,hardCut:Option<audio.Audio>,report:j.Json,}
record Alternatives {hardCut:Option<audio.Audio>,}
record Comparison {value:audio.Audio,alternatives:Alternatives,report:j.Json,}
fn openSource(input:audio.Audio,raw:j.Json)->Result<Take,String> {
    let s=audio.audio(input)?;
    let project=sample.project(raw)?;
    let source=project.source;
    if s.sampleRate!=v.index(source,"sampleRate") || s.channels!=v.index(source,"channels") ||
        audio.frames(s)!=v.index(source,"frames") {return Err("PCM does not match the sample edit source");}
    return Ok(Take{project:project,pcm:signal.Recording{samples:s.samples,channels:s.channels,
        frames:v.value(source,"frames"),rate:v.value(source,"sampleRate")}});
}
fn placed(row:kernel.Span,clips:List<j.Json>,slices:List<j.Json>,slice:String)->j.Json {
    let base=if slice=="" {clips.at_or(row.clip.id-1,j.null())} else {slices.at_or(sample.locate(slices,slice),j.null())};
    return d.overlay(base,[v.whole("start",row.start),v.whole("end",row.end)]);
}
fn join(row:kernel.PlacedJoin,clips:List<j.Json>)->j.Json {
    let fade=row.fade;
    return j.object([v.str("left",v.key(clips.at_or(fade.left-1,j.null()))),
        v.str("right",v.key(clips.at_or(fade.right-1,j.null()))),v.whole("frames",fade.frames),
        v.str("curve",choose(fade.power,"equal-power","linear")),v.whole("at",row.at)]);
}
fn report(t:Take,play:kernel.Render,slice:String)->j.Json {
    let clips=v.rows(t.project.value,"clips");
    let slices=sample.regions(v.rows(t.project.value,"markers"),t.pcm.frames);
    let positions=play.rows.map(fn(row)=>placed(row,clips,slices,slice));
    return j.object([d.member("source",t.project.source),v.num("firstSample",play.value.firstSample),
        v.num("endSample",play.value.endSample),v.num("gain",play.gain),v.entries("slices",slices),
        v.entries("clips",positions),v.entries("joins",play.joins.map(fn(edge)=>join(edge,clips)))]);
}
fn cutId(t:Take,name:String)->u32 {
    if name=="leading" {return 1;}
    return sample.locate(v.rows(t.project.value,"markers"),name)+2;
}
fn windowIssue(code:u32)->String {
    return if code==31 {"Sample audition exceeds the output PCM budget"} else {"Sample render is outside the playback range"};
}
pub fn render(input:audio.Audio,raw:j.Json,options:j.Json)->Result<Render,String> {
    if !v.only(options,["firstSample","endSample","slice"]) {return Err("Invalid sample render options");}
    let t=openSource(input,raw)?;
    let name=d.text(options,"slice");
    let id:u32=if d.has(options,"slice") {cutId(t,name)} else {0};
    let first=v.read(options,"firstSample",0f64);
    let end=v.read(options,"endSample",-1f64);
    if !v.integer(first,0f64,32000000f64) || (d.has(options,"endSample") && !v.integer(end,first+1f64,32000000f64)) {
        return Err(windowIssue(30));
    }
    let play=kernel.render(t.pcm,t.project.plan,1,id,first,end);
    if play.value.issue==32 {return Err(string_concat("Unknown sample slice ",name));}
    if play.value.issue!=0 {return Err(windowIssue(play.value.issue));}
    return Ok(Render{value:audio.Audio{..input,samples:play.value.data},report:report(t,play,name)});
}
pub fn renderSampleEdit(source:audio.Audio,doc:j.Json,options:j.Json)->Result<Render,String> {
    return render(source,doc,options);
}
fn detail(w:kernel.Window)->j.Json {
    return j.object([v.num("firstSample",w.firstSample),v.num("endSample",w.endSample),v.num("center",w.center)]);
}
fn previewReport(t:Take,preview:kernel.Preview,opts:j.Json)->j.Json {
    let source=d.member("source",t.project.source);
    if d.has(opts,"marker") {return d.overlay(detail(preview.edited),[d.member("marker",d.get(opts,"marker")),source]);}
    let fade=preview.fade;
    let curve=if fade.frames==0 {j.null()} else {j.text(choose(fade.power,"equal-power","linear"))};
    return j.object([d.member("edited",detail(preview.edited)),d.member("dry",detail(preview.dry)),
        v.num("gain",preview.gain),source,v.str("left",d.text(opts,"left")),v.str("right",d.text(opts,"right")),
        v.whole("overlap",fade.frames),d.member("curve",curve)]);
}
fn handles(t:Take,opts:j.Json)->Result<kernel.Handles,String> {
    let rate=t.pcm.rate;
    let before=v.read(opts,"before",number.round(0.2f64*rate));
    let after=v.read(opts,"after",number.round(0.35f64*rate));
    if !v.integer(before,0f64,2f64*rate) || !v.integer(after,0f64,2f64*rate) || before+after==0f64 {
        return Err("Audition handles need a nonempty range of up to two seconds on each side");
    }
    let marker:u32=if d.has(opts,"marker") {cutId(t,d.text(opts,"marker"))} else {0};
    let clips=v.rows(t.project.value,"clips");
    return Ok(kernel.Handles{marker:marker,before:before,after:after,left:sample.locate(clips,d.text(opts,"left"))+1,
        right:sample.locate(clips,d.text(opts,"right"))+1});
}
pub fn audition(input:audio.Audio,raw:j.Json,opts:j.Json)->Result<Audition,String> {
    let marker=d.has(opts,"marker");
    let target=if marker {!d.has(opts,"left") && !d.has(opts,"right")} else {v.id(d.text(opts,"left")) && v.id(d.text(opts,"right"))};
    if !v.only(opts,["marker","left","right","before","after"]) || !target {
        return Err("Choose a source marker or an adjacent clip join");
    }
    let t=openSource(input,raw)?;
    let h=handles(t,opts)?;
    let preview=kernel.audition(t.pcm,t.project.plan,h);
    if preview.edited.issue==4 {return Err("A join needs adjacent clips in playback order");}
    if preview.edited.issue==34 {return Err(string_concat("Unknown audition marker ",d.text(opts,"marker")));}
    if preview.edited.issue!=0 {return Err(windowIssue(preview.edited.issue));}
    if preview.dry.issue!=0 {return Err(windowIssue(preview.dry.issue));}
    let hard:Option<audio.Audio>=if marker {None} else {Some(audio.Audio{..input,samples:preview.dry.data})};
    return Ok(Audition{value:audio.Audio{..input,samples:preview.edited.data},hardCut:hard,report:previewReport(t,preview,opts)});
}
pub fn auditionSampleEdit(source:audio.Audio,doc:j.Json,options:j.Json)->Result<Comparison,String> {
    let x=audition(source,doc,options)?;
    return Ok(Comparison{value:x.value,alternatives:Alternatives{hardCut:x.hardCut},report:x.report});
}
