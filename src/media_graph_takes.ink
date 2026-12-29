module Studio.MediaGraphTakes;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "animation_timecode.ink" as tc;
import "media_graph_records.ink" as v;
import "media_graph_audio.ink" as audio;
import "media_graph_assets.ink" as bank;
import "media_graph_sample.ink" as edits;
import "media_graph_time.ink" as time;
import "media_graph_warp.ink" as warp;
import "js_math.ink" as m;
import "js_number.ink" as number;

// Budget the referenced sources, shifted recordings, and warped decays
// separately. Even a take not yet selected by a clip must be usable.
record Pitch {asset:String,semitones:f64,pcm:audio.Audio,gain:f64,}
record TailKey {
    asset:String,semitones:f64,first:u32,from:u32,to:u32,rendered:u32,mode:j.Json,join:u32,
}
record Cache {
    assets:List<bank.Asset>,docs:j.Json,rate:f64,loaded:List<String>,markers:j.Json,
    pitches:List<Pitch>,tails:List<TailKey>,sourceCost:f64,pitchCost:f64,tailCost:f64,
}
pub fn table(raw:j.Json,limit:u32)->Bool {
    return d.object(raw) && length(d.fields(raw))<=limit && foldl(d.fields(raw),true,fn(p)=>fn(ok)=>ok && v.id(p.key));
}
pub fn cache(session:j.Json,assets:List<bank.Asset>)->Result<Cache,String> {
    let docs=v.coalesce(session,"sourceEdits",j.object([]));
    if !table(docs,128) {return Err("Invalid source edit table");}
    if !bank.distinct(assets) {return Err("Expected distinct editorial asset names");}
    return Ok(Cache{assets:assets,docs:docs,rate:v.value(session,"sampleRate"),loaded:[],markers:j.object([]),
        pitches:[],tails:[],sourceCost:0f64,pitchCost:0f64,tailCost:0f64});
}
record Loaded {state:Cache,asset:String,pcm:audio.Audio,}
fn load(state:Cache,asset:String)->Result<Loaded,String> {
    if !v.id(asset) {return Err("Missing editorial source");}
    if v.inSet(asset,state.loaded) {
        return bank.find(state.assets,asset).fold(fn(pcm)=>Ok(Loaded{state:state,asset:asset,pcm:pcm}),fn(u)=>Err("Missing editorial source"));
    }
    let pcm=bank.get(state.assets,asset)?;
    let cost=state.sourceCost+f64_from_u32(length(pcm.samples));
    if pcm.channels>2 || audio.frames(pcm)==0 || cost>32e6f64 {return Err("Editorial source exceeds the stereo PCM budget");}
    let next=Cache{..state,sourceCost:cost,loaded:state.loaded.concat([asset])};
    return Ok(Loaded{state:next,asset:asset,pcm:pcm});
}
fn markerTable(loaded:Loaded)->Result<j.Json,String> {
    let name=loaded.asset;
    let state=loaded.state;
    if d.has(state.markers,name) {return Ok(state.markers);}
    if !d.has(state.docs,name) {return Err(string_concat("Named sync marker needs a source edit for ",name));}
    let doc=edits.validate(d.get(state.docs,name))?;
    let source=d.get(doc,"source");
    if v.index(source,"sampleRate")!=loaded.pcm.sampleRate || v.index(source,"channels")!=loaded.pcm.channels ||
        v.index(source,"frames")!=audio.frames(loaded.pcm) {return Err("Source edit does not match the editorial PCM");}
    let marks=j.object(v.rows(doc,"markers").map(fn(row)=>d.member(v.key(row),d.get(row,"at"))));
    return Ok(d.overlay(state.markers,[d.member(name,marks)]));
}
// Validate source documents once for the takes that name a marker. Keeping
// this stage independent of the clip and comp loops also bounds call depth.
fn markersFor(state:Cache,asset:String)->Result<Cache,String> {
    let source=load(state,asset)?;
    let indexed=markerTable(source)?;
    return Ok(Cache{..source.state,markers:indexed});
}
pub fn indexMarkers(state:Cache,clips:List<j.Json>)->Result<Cache,String> {
    if length(d.fields(state.docs))==0 {return Ok(state);}
    var current:Cache=state;
    var error:String="";
    for clip in clips {
        let rows=d.fields(d.get(clip,"takes"));
        if length(rows)<=16 {
            for entry in rows {
                let source=entry.value;
                let asset=d.text(source,"asset");
                if error=="" && d.has(d.get(source,"sync"),"marker") && !d.has(current.markers,asset) {
                    let next=markersFor(current,asset);
                    error=next.fold(fn(x)=>"",fn(e)=>e);
                    for item in next.fold(fn(x)=>[x],fn(e)=>[]) {current=item;}
                }
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(current);
}
record Trim {
    state:Cache,asset:String,pcm:audio.Audio,handles:j.Json,from:f64,to:f64,pin:f64,marker:String,step:f64,ratio:tc.Ratio,
}
pub fn range(from:f64,to:f64)->j.Json {return j.object([v.num("fromSample",from),v.num("toSample",to)]);}
fn trim(loaded:Loaded,raw:j.Json)->Result<Trim,String> {
    let pcm=loaded.pcm;
    let frames=f64_from_u32(audio.frames(pcm));
    let from=v.read(raw,"fromSample",0f64);
    let to=v.read(raw,"toSample",frames);
    let handles=v.coalesce(raw,"handles",range(0f64,frames));
    let a=v.value(handles,"fromSample");
    let b=v.value(handles,"toSample");
    if !v.only(handles,["fromSample","toSample"]) || !v.integer(a,0f64,frames-1f64) || !v.integer(b,a+1f64,frames) ||
        !v.integer(from,a,b-1f64) || !v.integer(to,from+1f64,b) {return Err("Take range exceeds its available source handles");}
    let sync=d.get(raw,"sync");
    let marker=d.text(sync,"marker");
    let marked=v.only(sync,["marker"]) && v.id(marker);
    if !marked && (!v.only(sync,["sample"]) || !v.integer(v.value(sync,"sample"),0f64,frames-1f64)) {
        return Err("A take needs a source sample or named sync marker");
    }
    let markers=(if marked {markerTable(loaded)} else {Ok(loaded.state.markers)})?;
    let pin=if marked {v.value(d.get(markers,loaded.asset),marker)} else {v.value(sync,"sample")};
    if !is_finite(pin) {return Err(string_concat("Unknown source sync marker ",marker));}
    if pin<from || pin>=to {return Err("Take trim would remove its sync sample");}
    let hz=f64_from_u32(pcm.sampleRate);
    let step=hz/loaded.state.rate;
    if !v.range(step,1f64/128f64,16f64) {return Err("Editorial resampling ratio exceeds its range");}
    let ratio=tc.div(time.number(loaded.state.rate),time.number(hz));
    return Ok(Trim{state:Cache{..loaded.state,markers:markers},asset:loaded.asset,pcm:pcm,handles:handles,from:from,to:to,
        pin:pin,marker:marker,step:step,ratio:ratio});
}
record Shift {state:Cache,pitch:Pitch,}
fn convert(s:audio.Audio,mode:j.Json,frames:f64)->Result<warp.Output,String> {
    return warp.warpAudio(s,j.object([d.member("mode",mode),v.num("targetFrames",frames)]));
}
fn transpose(t:Trim,amount:f64)->Result<Shift,String> {
    let state=t.state;
    let base=Pitch{asset:t.asset,semitones:amount,pcm:t.pcm,gain:1f64};
    if amount==0f64 {return Ok(Shift{state:state,pitch:base});}
    let prior=state.pitches.filter(fn(p)=>p.asset==t.asset && p.semitones==amount);
    if length(prior)>0 {return Ok(Shift{state:state,pitch:prior.at_or(0,base)});}
    let frames=f64_from_u32(audio.frames(t.pcm));
    let target=m.max(1f64,number.round(frames/m.pow(2f64,amount/12f64)));
    let cost=state.pitchCost+(frames+target)*f64_from_u32(t.pcm.channels);
    if cost>16e6f64 {return Err("Editorial take pitches exceed the PCM budget");}
    let shifted=convert(t.pcm,j.text("repitch"),target)?;
    let restored=convert(shifted.value,j.text("tones"),frames)?;
    let value=Pitch{..base,pcm:restored.value,gain:1f64/(v.value(shifted.report,"gain")*v.value(restored.report,"gain"))};
    return Ok(Shift{state:Cache{..state,pitches:state.pitches.concat([value]),pitchCost:cost},pitch:value});
}
record Tail {key:TailKey,info:j.Json,}
record Decay {state:Cache,end:f64,tail:Option<Tail>,}
fn decay(t:Trim,s:Shift,raw:j.Json)->Result<Decay,String> {
    let state=s.state;
    if !d.has(raw,"tail") {return Ok(Decay{state:state,end:t.to,tail:None});}
    let row=d.get(raw,"tail");
    let from=v.value(row,"fromSample");
    let factor=v.value(row,"factor");
    let mode=v.field(row,"mode",j.text("tones"));
    if !v.only(row,["fromSample","factor","mode","joinSamples"]) || !v.integer(from,t.pin+1f64,t.to-1f64) ||
        !v.range(factor,0.5f64,3f64) || (mode!=j.null() && !v.inSet(v.string(mode),["tones","speech","repitch"])) {
        return Err("Choose a tail start after sync, a factor in [.5,3], and a decay warp mode");
    }
    let frames=t.to-from;
    let rendered=m.max(1f64,number.round(frames*factor));
    let overlap=m.min(frames,rendered);
    let join=v.orNumber(row,"joinSamples",m.min(overlap,number.round(f64_from_u32(t.pcm.sampleRate)*0.015f64)));
    if !v.integer(join,0f64,overlap) {return Err("Tail join must fit both decays on the source sample grid");}
    let info=j.object([v.num("fromSample",from),v.num("factor",factor),d.member("mode",mode),v.num("joinSamples",join),
        v.num("renderedSamples",rendered)]);
    let first=m.max(t.from,from-48f64);
    let key=TailKey{asset:t.asset,semitones:s.pitch.semitones,first:v.natural(first),from:v.natural(from),to:v.natural(t.to),
        rendered:v.natural(rendered),mode:mode,join:v.natural(join)};
    let out=Decay{state:state,end:from+rendered,tail:Some(Tail{key:key,info:info})};
    if rendered==frames || foldl(state.tails,false,fn(x)=>fn(hit)=>hit || x==key) {return Ok(out);}
    let cost=state.tailCost+(from-first+rendered)*f64_from_u32(t.pcm.channels);
    if cost>16e6f64 {return Err("Editorial exceeds its warped tail sample budget");}
    return Ok(Decay{..out,state:Cache{..state,tailCost:cost,tails:state.tails.concat([key])}});
}
record Slip {reader:audio.Reader,samples:f64,join:f64,start:f64,end:f64,}
record Take {
    asset:String,report:j.Json,pin:f64,step:f64,first:f64,last:f64,cost:f64,gain:f64,
    original:audio.Reader,slip:Option<Slip>,tail:Option<Tail>,
}
record Build {state:Cache,take:Take,}
fn offset(t:Trim,sourceSample:f64)->f64 {
    return time.scalar(tc.coordinate(time.number(sourceSample-t.pin),t.ratio,true));
}
fn slip(t:Trim,pcm:audio.Audio,raw:j.Json,first:f64)->Result<Option<Slip>,String> {
    if !d.has(raw,"slip") {return Ok(None);}
    let row=d.get(raw,"slip");
    let frames=f64_from_u32(audio.frames(pcm));
    let delta=v.value(row,"samples");
    let join=v.value(row,"joinSamples");
    if !v.only(row,["samples","joinSamples"]) || !v.integer(delta,-frames,frames) || !v.integer(join,1f64,t.state.rate*2f64) {
        return Err("Invalid protected head slip");
    }
    if delta==0f64 {return Ok(None);}
    let end= -m.max(0f64,offset(t,t.pin+m.max(0f64,delta)));
    let start=end-join;
    let from=v.value(t.handles,"fromSample");
    if first>start || t.from+delta<from || t.from+delta>=t.pin {
        return Err("Head slip exceeds handles or leaves no join before the sync");
    }
    let reader=audio.pcmReader(pcm,v.natural(from),v.natural(t.pin),t.step);
    return Ok(Some(Slip{reader:reader,samples:delta,join:join,start:start,end:end}));
}
fn finish(t:Trim,s:Shift,raw:j.Json)->Result<Build,String> {
    let tail=decay(t,s,raw)?;
    let first=offset(t,t.from);
    let last=offset(t,tail.end);
    let pcm=s.pitch.pcm;
    let original=audio.pcmReader(pcm,v.natural(t.from),v.natural(t.to),t.step);
    let head=slip(t,pcm,raw,first)?;
    let source=[v.str("asset",t.asset),v.num("sourceSync",t.pin),v.whole("sourceRate",pcm.sampleRate),
        d.member("range",range(t.from,t.to)),d.member("handles",t.handles),v.num("first",first),v.num("last",last)];
    let marker:List<j.Member>=if t.marker=="" {[]} else {[v.str("marker",t.marker)]};
    let info=tail.tail.fold(fn(x)=>[d.member("tail",x.info)],fn(u)=>[]);
    let shift:List<j.Member>=if s.pitch.semitones==0f64 {[]} else {[v.num("transpose",s.pitch.semitones)]};
    let report=j.object(source.concat(marker).concat(v.keep(raw,["slip"])).concat(info).concat(shift));
    let value=Take{asset:t.asset,report:report,pin:t.pin,step:t.step,first:first,last:last,
        cost:original.cost*choose(head==None,1f64,2f64),gain:s.pitch.gain,original:original,slip:head,tail:tail.tail};
    return Ok(Build{state:tail.state,take:value});
}
pub fn build(state:Cache,raw:j.Json)->Result<Build,String> {
    let amount=v.orNumber(raw,"transpose",0f64);
    if !v.only(raw,["asset","sync","fromSample","toSample","handles","slip","tail","transpose"]) ||
        !v.range(amount,-24f64,24f64) {return Err("Invalid editorial take");}
    let loaded=load(state,d.text(raw,"asset"))?;
    let t=trim(loaded,raw)?;
    let s=transpose(t,amount)?;
    return finish(t,s,raw);
}
