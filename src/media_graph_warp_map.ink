module Studio.MediaGraphWarpMap;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_spectral.ink" as kernel;
import "animation_timecode.ink" as tc;
import "media_graph_time.ink" as time;
import "media_graph_records.ink" as v;
import "media_graph_audio.ink" as audio;
import "media_graph_transients.ink" as transients;
import "js_number.ink" as num;

record Config {mode:String,frames:f64,max:f64,hz:f64,picture:Option<tc.Ratio>,rows:List<j.Json>,}
record Plan {mode:String,map:kernel.WarpMap,report:j.Json,}
fn fieldCount(row:j.Json,fields:List<String>)->u32 {return length(v.keep(row,fields));}
fn picture(settings:j.Json)->Result<Option<tc.Ratio>,String> {
    if !d.has(settings,"fps") {return Ok(None);}
    let fps=time.read(d.get(settings,"fps"))?;
    if !v.range(time.seconds(fps),1f64,1000f64) {return Err("Invalid picture frame rate");}
    return Ok(Some(fps));
}
fn options(s:audio.Audio,o:j.Json)->Result<Config,String> {
    let mode=if d.get(o,"mode")==j.null() {"beats"} else {d.text(o,"mode")};
    let detect=d.get(o,"detect");
    if !v.only(o,["mode","targetFrames","tempo","speed","fps","markers","detect"]) ||
        !v.inSet(mode,["beats","tones","speech","repitch"]) || fieldCount(o,["targetFrames","tempo","speed"])>1 ||
        (d.has(o,"detect") && (mode!="beats" || (detect!=j.boolean(false) && !d.object(detect)))) {
        return Err("Choose a warp mode and at most one duration control");
    }
    let frames=f64_from_u32(audio.frames(s));
    let max=floor(16e6f64/f64_from_u32(s.channels));
    let markers=v.field(o,"markers",j.array([]));
    let tempo=d.get(o,"tempo");
    if frames<1f64 || frames>max || !v.isArray(markers) || length(v.items(markers))>4096 ||
        (d.has(o,"tempo") && (!v.only(tempo,["from","to"]) || !v.range(v.value(tempo,"from"),1f64,1000f64) ||
            !v.range(v.value(tempo,"to"),1f64,1000f64))) || !v.range(v.read(o,"speed",1f64),0.125f64,8f64) ||
        !v.integer(v.read(o,"targetFrames",frames),1f64,max) {
        return Err("Invalid audio warp length, tempo, speed or marker count");
    }
    let fps=picture(o)?;
    return Ok(Config{mode:mode,frames:frames,max:max,hz:f64_from_u32(s.sampleRate),picture:fps,rows:v.items(markers)});
}
fn nearest(x:tc.Ratio)->f64 {return time.scalar(tc.round_down(tc.add(x,time.number(0.5f64))));}
fn duration(config:Config,o:j.Json)->f64 {
    let count=time.number(config.frames);
    if d.has(o,"tempo") {
        let tempo=d.get(o,"tempo");
        let ratio=tc.div(time.number(v.value(tempo,"from")),time.number(v.value(tempo,"to")));
        return nearest(tc.mul(count,ratio));
    }
    if d.has(o,"speed") {return nearest(tc.div(count,time.number(v.value(o,"speed"))));}
    return v.read(o,"targetFrames",-1f64);
}
fn target(row:j.Json,c:Config)->Result<f64,String> {
    if d.has(row,"targetTime") {
        let point=time.read(d.get(row,"targetTime"))?;
        if !v.range(time.seconds(point),0f64,c.max/c.hz) {return Err("Warp marker time is outside the output");}
        return Ok(time.scalar(tc.round_down(tc.mul(point,time.number(c.hz)))));
    }
    if d.has(row,"targetFrame") {
        let frame=v.value(row,"targetFrame");
        if c.picture==None || !v.integer(frame,0f64,1e9f64) {return Err("Picture markers need a frame index and fps");}
        let fps=c.picture.fold(fn(x)=>x,fn(u)=>time.number(1f64));
        return Ok(time.scalar(tc.round_down(tc.div(time.number(frame*c.hz),fps))));
    }
    return Ok(v.value(row,"targetSample"));
}
fn invalidPin()->String {return "Warp markers need one source sample and one target position";}
fn marker(row:j.Json,index:u32,c:Config)->Result<kernel.Pin,String> {
    let position=v.value(row,"sourceSample");
    if !v.only(row,["id","sourceSample","targetSample","targetTime","targetFrame"]) ||
        !v.integer(position,0f64,c.frames) || (d.has(row,"id") && !v.id(v.key(row))) ||
        fieldCount(row,["targetSample","targetTime","targetFrame"])!=1 {return Err(invalidPin());}
    let placed=target(row,c)?;
    if !v.integer(placed,0f64,c.max) {return Err("Warp marker target is outside the output");}
    return Ok(kernel.Pin{sourceSample:position,targetSample:placed,index:index,strength:-1f64});
}
fn pins(c:Config,requested:f64)->Result<kernel.WarpMap,String> {
    let names=c.rows.filter(fn(x)=>d.has(x,"id")).map(fn(x)=>v.key(x));
    if !v.distinct(names) {return Err(invalidPin());}
    var out:Buffer<kernel.Pin>=Buffer.empty();
    var i:u32=1;
    var error:String="";
    for row in c.rows {
        if error=="" {
            let result=marker(row,i,c);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            out=out.push(result.fold(fn(x)=>x,fn(e)=>kernel.pin(0f64,0f64)));
        }
        i=i+1;
    }
    if error!="" {return Err(error);}
    let plan=kernel.pin_map(out.freeze(),c.frames,requested,c.max);
    if plan.error==1 {return Err("Warp endpoints must agree with the requested output duration");}
    if plan.error==2 {return Err("Warp pins must increase in both source and target time");}
    if plan.error==3 {return Err("Each pinned interval must play between one-eighth and eight times its original speed");}
    return Ok(plan);
}
// A detector suggestion close to either authored pin already belongs to
// the pinned attack. Keep the original map's neutral flag through analysis.
fn addHits(s:audio.Audio,map:kernel.WarpMap,rows:List<j.Json>)->kernel.WarpMap {
    let guard=num.round(f64_from_u32(s.sampleRate)*0.012f64);
    var out:Buffer<kernel.Pin>=Buffer.empty();
    var at:u32=0;
    var i:u32=0;
    for piece in map.pieces {
        out=out.push(map.pins.at_or(i,kernel.pin(0f64,0f64)));
        var previous:f64=piece.start;
        while at<length(rows) && v.value(d.get(rows.at_or(at,j.null()),"detected"),"sample")<piece.to limit 4096 {
            let info=d.get(rows.at_or(at,j.null()),"detected");
            let sample=v.value(info,"sample");
            let placed=piece.start+num.round((sample-piece.from)/piece.rate);
            if sample-piece.from>guard && piece.to-sample>guard && placed>previous && placed<piece.end {
                out=out.push(kernel.Pin{sourceSample:sample,targetSample:placed,index:0,strength:v.value(info,"strength")});
                previous=placed;
            }
            at=at+1;
        }
        i=i+1;
    }
    out=out.push(map.pins.at_or(i,kernel.pin(0f64,0f64)));
    let markers=out.freeze();
    return kernel.WarpMap{..map,pins:markers,pieces:kernel.intervals(markers)};
}
fn resolved(s:audio.Audio,raw:j.Json,c:Config)->Result<kernel.WarpMap,String> {
    let map=pins(c,duration(c,raw))?;
    let detect=v.field(raw,"detect",j.object([]));
    if c.mode!="beats" || detect==j.boolean(false) {return Ok(map);}
    let hits=transients.detectTransients(s,detect)?;
    return Ok(addHits(s,map,hits.events));
}
fn describe(pin:kernel.Pin,rows:List<j.Json>)->j.Json {
    let fields=[v.num("sourceSample",pin.sourceSample),v.num("targetSample",pin.targetSample)];
    if pin.index>0 {
        let info=v.keep(rows.at_or(pin.index-1,j.null()),["id","targetFrame"]);
        return j.object(fields.concat([v.str("kind","pin")]).concat(info));
    }
    if pin.strength>=0f64 {return j.object(fields.concat([v.str("kind","transient"),v.num("strength",pin.strength)]));}
    return j.object(fields.concat([v.str("kind","boundary")]));
}
pub fn build(s:audio.Audio,raw:j.Json)->Result<Plan,String> {
    let config=options(s,raw)?;
    let map=resolved(s,raw,config)?;
    let records=map.pins.map(fn(pin)=>describe(pin,config.rows));
    let fields=[v.str("mode",config.mode),v.whole("sampleRate",s.sampleRate),v.num("sourceFrames",config.frames),
        v.num("targetFrames",map.target),v.num("gain",1f64),v.entries("markers",records)];
    return Ok(Plan{mode:config.mode,map:map,report:j.object(fields.concat(v.keep(raw,["tempo","fps"])))});
}
