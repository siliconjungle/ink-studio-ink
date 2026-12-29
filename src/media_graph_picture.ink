module Studio.MediaGraphPicture;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_packs.ink" as packs;
import "portauthor_records.ink" as keys;
import "animation_timecode.ink" as tc;
import "media_graph_records.ink" as v;
import "media_graph_time.ink" as time;

// Imported clock reports carry redundant coordinates. Check those coordinates
// against their original clock before using any edited cue as an audio anchor.
fn cut(row:j.Json)->Bool {
    let name=v.key(row);
    return v.only(row,["id","frame"]) && v.integer(v.value(row,"frame"),0f64,1e9f64) &&
        name!="" && string_byte_len(name)<=288 && v.units(name)<=96;
}
pub fn rates(settings:j.Json)->Result<tc.Rates,String> {
    if !v.only(settings,["fps","simulationRate","sampleRate","cuts"]) {return Err("Unknown take clock setting");}
    let fps=time.read(v.field(settings,"fps",j.number("24")))?;
    let simulation=time.read(v.field(settings,"simulationRate",j.number("60")))?;
    let rate=v.read(settings,"sampleRate",48000f64);
    if !tc.valid_rates(time.seconds(fps),time.seconds(simulation),rate) {return Err("Invalid take frame, simulation or sample rate");}
    let raw=v.field(settings,"cuts",j.array([]));
    let cuts=v.items(raw);
    if !v.isArray(raw) || length(cuts)>10000 || !foldl(cuts,true,fn(row)=>fn(ok)=>ok && cut(row)) {
        return Err("Take cuts need bounded frame indices and named shots");
    }
    if !v.distinct(cuts.map(fn(row)=>d.token(v.value(row,"frame")))) {return Err("Take cuts must have distinct frame indices");}
    return Ok(tc.Rates{picture:fps,simulation:simulation,audio:time.number(rate)});
}
pub fn boundary(clock:tc.Rates,frame:f64)->tc.Ratio {
    return tc.div(time.number(frame),clock.picture);
}
pub fn at(clock:tc.Rates,frame:f64)->f64 {
    return time.scalar(tc.coordinate(boundary(clock,frame),clock.audio,false));
}
pub fn describe(clock:tc.Rates,point:tc.Ratio)->Result<j.Json,String> {
    let loc=tc.locate(clock,point);
    let frame=time.scalar(loc.frame);
    let tick=time.scalar(loc.tick);
    let cueTick=time.scalar(loc.cueTick);
    let sample=time.scalar(loc.sample);
    let showFrame=time.scalar(loc.showFrame);
    if !tc.safe_index(frame) || !tc.safe_index(tick) || !tc.safe_index(cueTick) || !tc.safe_index(sample) || !tc.safe_index(showFrame) {
        return Err("Timecode index exceeds safe integer range");
    }
    let code=time.pack(point)?;
    return Ok(j.object([v.num("frame",frame),v.num("tick",tick),v.num("cueTick",cueTick),v.num("sample",sample),
        v.num("showFrame",showFrame),v.num("seconds",time.seconds(point)),d.member("timecode",code)]));
}
fn identity(event:j.Json)->Result<String,String> {
    let world=d.text(event,"world");
    let branch=d.text(event,"branch");
    let key=v.key(event);
    if !keys.worldName(world) || !keys.worldName(branch) || !keys.worldName(key) {return Ok("");}
    let address=string_concat(world,string_concat("/",string_concat(branch,string_concat("/",key))));
    let native=string_concat("ink:beat:",address);
    if !d.has(event,"beatId") {return Ok(native);}
    let beat=d.text(event,"beatId");
    if beat!=native && beat!=string_concat("ink:public-beat:",address) {return Err("Beat ID differs from its event identity");}
    return Ok(beat);
}
fn cue(clock:tc.Rates,row:j.Json)->Result<j.Json,String> {
    let address=d.get(row,"at");
    if !d.object(row) || !keys.worldName(v.key(row)) || !keys.worldName(d.text(row,"preset")) ||
        !d.object(address) || !d.has(address,"timecode") || (d.has(row,"clip") && !keys.worldName(d.text(row,"clip"))) ||
        (d.has(row,"source") && !keys.worldName(d.text(row,"source"))) {return Err("Invalid clock map cue result");}
    let point=time.read(d.get(address,"timecode"))?;
    if !v.range(time.seconds(point),0f64,1e9f64) {return Err("Clock map address must be between 0 and 1e9 seconds");}
    let exact=describe(clock,point)?;
    if !packs.equal(exact,address) {return Err("Clock map cue coordinates differ from its exact time");}
    let anchor=d.get(row,"anchor");
    let beat=identity(d.get(anchor,"event"))?;
    if d.has(row,"beatId") && (beat=="" || d.text(row,"beatId")!=beat) {return Err("Clock map cue beat ID differs from its event");}
    return Ok(if beat=="" {row} else {d.overlay(row,[v.str("beatId",beat)])});
}
pub fn cues(settings:tc.Rates,report:j.Json)->Result<List<j.Json>,String> {
    let rows=v.rows(report,"cues");
    if d.text(report,"format")!="ink-studio/clock-map-report" || v.value(report,"version")!=1f64 ||
        !keys.worldName(v.key(report)) || !v.isArray(d.get(report,"cues")) || length(rows)>100000 ||
        !v.isArray(d.get(report,"issues")) {return Err("Expected a version 1 clock map report");}
    let clock=rates(d.get(report,"clock"))?;
    if tc.compare(settings.picture,clock.picture)!=0f64 || tc.compare(settings.audio,clock.audio)!=0f64 {
        return Err("Editorial clock map needs the same picture and sample rates");
    }
    var out:Buffer<j.Json>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let value=cue(clock,row);
            error=value.fold(fn(x)=>"",fn(e)=>e);
            for item in value.fold(fn(x)=>[x],fn(e)=>[]) {out=out.push(item);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
