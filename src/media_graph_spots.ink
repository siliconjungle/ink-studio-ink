module Studio.MediaGraphSpots;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "animation_events.ink" as text;
import "animation_timecode.ink" as tc;
import "media_graph_records.ink" as v;
import "media_graph_picture.ink" as picture;
import "media_graph_tempo.ink" as tempo;
import "media_graph_time.ink" as time;

record Ledger {events:j.Json,aliases:j.Json,rate:tc.Ratio,}
record Picture {
    rates:tc.Rates,start:f64,origin:tc.Ratio,frames:f64,first:f64,end:f64,shots:List<j.Json>,
}
record Clock {cut:Picture,musical:tempo.TempoMap,world:Ledger,cues:List<j.Json>,}

fn eventId(s:String)->Bool {
    let n=string_byte_len(s);
    if n==0 || n>96 {return false;}
    var i:u32=0;
    var ok:Bool=true;
    while i<n && ok limit 96 {
        let c=text.byte(s,i);
        ok=v.alpha(c) || v.digit(c) || (i>0 && (c==46 || c==95 || c==58 || c==47 || c==45));
        i=i+1;
    }
    return ok;
}
fn ledger(session:j.Json)->Result<Ledger,String> {
    if !d.has(session,"world") {return Ok(Ledger{events:j.object([]),aliases:j.object([]),rate:time.number(1f64)});}
    let w=d.get(session,"world");
    let rows=v.rows(w,"events");
    let aliases=v.coalesce(w,"aliases",j.object([]));
    if !v.only(w,["simulationRate","events","aliases"]) || !v.isArray(d.get(w,"events")) ||
        length(rows)>16384 || !d.object(aliases) || length(d.fields(aliases))>4096 {
        return Err("Editorial world needs a committed event ledger and simulation rate");
    }
    let rate=time.read(d.get(w,"simulationRate"))?;
    if !v.range(time.seconds(rate),0.01f64,1e6f64) {return Err("Invalid editorial simulation rate");}
    if !foldl(rows,true,fn(e)=>fn(ok)=>ok && d.object(e) && eventId(v.key(e)) && v.integer(v.value(e,"tick"),0f64,1e9f64)) ||
        !v.distinct(rows.map(fn(e)=>v.key(e))) {return Err("World events need unique IDs and committed ticks");}
    let events=j.object(rows.map(fn(e)=>d.member(v.key(e),e)));
    if !foldl(d.fields(aliases),true,fn(p)=>fn(ok)=>ok && eventId(p.key) && eventId(v.string(p.value)) &&
        (!d.has(events,p.key) || p.key==v.string(p.value))) {return Err("World aliases must be distinct from other event IDs");}
    return Ok(Ledger{events:events,aliases:aliases,rate:rate});
}
fn shot(row:j.Json)->Bool {
    return v.only(row,["id","frames","inFrame"]) && v.id(v.key(row)) &&
        v.integer(v.value(row,"frames"),1f64,1e6f64) && v.integer(v.orNumber(row,"inFrame",0f64),0f64,1e9f64);
}
fn sequence(raw:j.Json,rate:f64)->Result<Picture,String> {
    let start=v.orNumber(raw,"startFrame",0f64);
    let rows=v.rows(raw,"shots");
    if !v.only(raw,["fps","shots","startFrame"]) || !v.integer(start,0f64,1e9f64) || length(rows)<1 || length(rows)>2048 {
        return Err("Editorial needs a picture rate and a shot list");
    }
    let rates=picture.rates(j.object([d.member("fps",d.get(raw,"fps")),v.num("sampleRate",rate)]))?;
    if !foldl(rows,true,fn(row)=>fn(ok)=>ok && shot(row)) || !v.distinct(rows.map(fn(row)=>v.key(row))) {
        return Err("Picture needs unique shot IDs and bounded source frame ranges");
    }
    let frames=foldl(rows,0f64,fn(row)=>fn(total)=>total+v.value(row,"frames"));
    if frames>1e7f64 {return Err("Picture exceeds its frame budget");}
    if start+frames>1e9f64 || time.seconds(picture.boundary(rates,start+frames+1f64))>1e9f64 {
        return Err("Take exceeds its frame or time budget");
    }
    let first=picture.at(rates,start);
    let end=picture.at(rates,start+frames)-first;
    if end<=0f64 {return Err("Picture needs at least one audio sample");}
    var shots:Buffer<j.Json>=Buffer.empty();
    var offset:f64=0f64;
    for row in rows {
        shots=shots.push(j.object([v.str("id",v.key(row)),v.num("start",offset),v.num("frames",v.value(row,"frames")),
            v.num("inFrame",v.orNumber(row,"inFrame",0f64))]));
        offset=offset+v.value(row,"frames");
    }
    return Ok(Picture{rates:rates,start:start,origin:picture.boundary(rates,start),frames:frames,first:first,end:end,shots:shots.freeze()});
}
pub fn compile(session:j.Json)->Result<Clock,String> {
    let cut=sequence(d.get(session,"picture"),v.read(session,"sampleRate",48000f64))?;
    let musical=tempo.compile(v.field(session,"map",j.object([])))?;
    let cues=(if d.has(session,"clockMap") {picture.cues(cut.rates,d.get(session,"clockMap"))} else {Ok([])})?;
    let world=ledger(session)?;
    return Ok(Clock{cut:cut,musical:musical,world:world,cues:cues});
}
pub fn spans(c:Clock)->List<j.Json> {
    var rows:Buffer<j.Json>=Buffer.empty();
    var first:f64=0f64;
    for row in c.cut.shots {
        let end=picture.at(c.cut.rates,c.cut.start+v.value(row,"start")+v.value(row,"frames"))-c.cut.first;
        rows=rows.push(d.overlay(row,[v.num("fromSample",first),v.num("toSample",end)]));
        first=end;
    }
    return rows.freeze();
}

// A missing but well-formed target remains editable. Malformed addresses
// fail compilation, including an invalid target on an alternate take.
fn issue(reason:String)->j.Json {return j.object([v.str("issue",reason)]);}
fn locate(c:Clock,kind:String,details:List<j.Member>,point:tc.Ratio)->Result<j.Json,String> {
    let pos=picture.describe(c.cut.rates,point)?;
    let frame=v.value(pos,"frame");
    let sample=if kind=="samples" {v.value(pos,"sample")} else {
        time.scalar(tc.coordinate(tc.add(c.cut.origin,point),c.cut.rates.audio,false))-c.cut.first
    };
    if frame<0f64 || frame>=c.cut.frames || sample<0f64 || sample>=c.cut.end {return Ok(issue("outside-picture"));}
    let code=d.get(pos,"timecode");
    let musical=tempo.samplePoint(c.musical,point,None)?;
    return Ok(j.object([v.str("kind",kind)].concat(details).concat([v.num("sample",sample),v.num("frame",frame),
        d.member("timecode",code),v.num("beat",musical.beat)])));
}
fn truthy(x:j.Json)->Bool {
    return d.object(x) || v.isArray(x) || x==j.boolean(true) || v.string(x)!="" || (is_finite(d.number(x)) && d.number(x)!=0f64);
}
fn fromCue(c:Clock,row:j.Json)->Result<j.Json,String> {
    let name=d.text(row,"cue");
    let matches=c.cues.filter(fn(r)=>v.key(r)==name && (!d.has(row,"clip") || d.text(row,"clip")==d.text(r,"clip")));
    if length(matches)!=1 {return Ok(issue(if length(matches)>0 {"ambiguous-clock-cue"} else {"missing-clock-cue"}));}
    let cue=matches.at_or(0,j.null());
    let detail=[v.str("cue",name)].concat(v.keep(cue,["clip"])).concat(v.keep(cue,["original","anchor"]).filter(fn(p)=>truthy(p.value)));
    let point=time.read(d.get(d.get(cue,"at"),"timecode"))?;
    return locate(c,"clock-cue",detail,point);
}
pub fn position(musical:tempo.TempoMap,rate:tc.Ratio,row:j.Json)->Result<tc.Ratio,String> {
    if tempo.isPosition(row) {return tempo.resolve(musical,row);}
    if !v.only(row,["samples","seconds"]) || length(d.fields(row))!=1 {
        return Err("A mixer position needs samples, seconds, or a musical address");
    }
    if d.has(row,"samples") {
        let index=v.value(row,"samples");
        if !v.integer(index,0f64,time.seconds(rate)*3600f64) {return Err("Mixer position needs an integer sample address");}
        return Ok(tc.div(time.number(index),rate));
    }
    let point=time.read(d.get(row,"seconds"))?;
    if !v.range(time.seconds(point),0f64,3600f64) {return Err("Mixer position is outside the seconds range");}
    return Ok(point);
}
fn anchor(c:Clock,row:j.Json)->Result<j.Json,String> {
    let name=d.text(row,"shot");
    let source=v.value(row,"sourceFrame");
    if v.only(row,["shot","sourceFrame"]) && v.id(name) && v.integer(source,0f64,1e9f64) {
        let selected=c.cut.shots.filter(fn(r)=>v.key(r)==name).at_or(0,j.null());
        if selected==j.null() {return Ok(issue("missing-shot"));}
        let local=source-v.value(selected,"inFrame");
        if local<0f64 || local>=v.value(selected,"frames") {return Ok(issue("source-frame-trimmed"));}
        let point=picture.boundary(c.cut.rates,v.value(selected,"start")+local);
        return locate(c,"shot",[v.str("shot",name),v.num("sourceFrame",source)],point);
    }
    if v.only(row,["frame"]) && v.integer(v.value(row,"frame"),0f64,1e9f64) {
        return locate(c,"frame",[],picture.boundary(c.cut.rates,v.value(row,"frame")));
    }
    let alias=d.text(row,"event");
    if v.only(row,["event"]) && eventId(alias) {
        let key=v.string(v.field(c.world.aliases,alias,j.text(alias)));
        let event=d.get(c.world.events,key);
        if event==j.null() {return Ok(issue("missing-world-event"));}
        let tick=v.value(event,"tick");
        let point=tc.div(time.number(tick),c.world.rate);
        return locate(c,"event",[v.str("event",alias),v.str("eventId",key),v.num("tick",tick)],point);
    }
    if v.only(row,["cue","clip"]) && v.id(d.text(row,"cue")) && (!d.has(row,"clip") || v.id(d.text(row,"clip"))) {
        return fromCue(c,row);
    }
    let point=position(c.musical,c.cut.rates.audio,row)?;
    let kind=if tempo.isPosition(row) {"beat"} else {if d.has(row,"samples") {"samples"} else {"seconds"}};
    return locate(c,kind,[],point);
}
// The frame owning a floored sample boundary can differ from the frame
// obtained by converting its sample time back to a rational picture time.
fn owner(cut:Picture,sample:f64)->f64 {
    var lo:f64=0f64;
    var hi:f64=cut.frames;
    while lo+1f64<hi limit 24 {
        let mid=floor((lo+hi)*0.5f64);
        if picture.at(cut.rates,cut.start+mid)<=sample+cut.first {lo=mid;} else {hi=mid;}
    }
    return lo;
}
pub fn spot(c:Clock,row:j.Json,offset:f64)->Result<j.Json,String> {
    let at=anchor(c,row)?;
    if offset==0f64 || d.has(at,"issue") {return Ok(at);}
    let original=v.value(at,"sample");
    let sample=original+offset;
    if sample<0f64 || sample>=c.cut.end {
        return Ok(j.object([v.str("issue","offset-outside-picture"),v.num("anchorSample",original),v.num("offsetSamples",offset)]));
    }
    let point=tc.div(time.number(sample),c.cut.rates.audio);
    let code=time.pack(point)?;
    let musical=tempo.samplePoint(c.musical,point,None)?;
    return Ok(d.overlay(at,[v.num("sample",sample),v.num("frame",owner(c.cut,sample)),d.member("timecode",code),
        v.num("beat",musical.beat),v.num("anchorSample",original),v.num("anchorFrame",v.value(at,"frame")),v.num("offsetSamples",offset)]));
}
