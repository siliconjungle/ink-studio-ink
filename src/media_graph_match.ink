module Studio.MediaGraphMatch;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_core.ink" as core;
import "media_graph_records.ink" as v;
import "media_graph_meter.ink" as meter;
import "media_graph_fft.ink" as fft;
import "media_graph_audio.ink" as pcm;
import "js_math.ink" as m;

// Only the print's scalar headroom is read from its report. A missing or null
// report leaves the original scale untouched.
record Print {value:pcm.Audio,headroom:Option<f64>,}
record Plan {tapes:List<pcm.Audio>,meters:List<j.Json>,gains:List<f64>,matching:String,
    level:f64,ceiling:f64,rate:u32,frames:u32,}
record Matched {audio:List<pcm.Audio>,report:j.Json,}
record Comparison {bypass:pcm.Audio,value:pcm.Audio,difference:pcm.Audio,effect:pcm.Audio,report:j.Json,}
fn empty()->pcm.Audio {return pcm.Audio{sampleRate:0,channels:0,samples:[]};}
fn scaled(s:pcm.Audio,gain:f64)->pcm.Audio {
    return pcm.Audio{..s,samples:core.adjust(s.samples,gain,false)};
}
fn tape(row:Print,n:u32)->pcm.Audio {
    let amount=row.headroom.fold(fn(x)=>x,fn(u)=>1f64);
    let samples=core.adjust(row.value.samples,amount,true);
    let zeros=buffer_fill(n-length(samples),0f64).freeze();
    return pcm.Audio{..row.value,samples:samples.concat(zeros)};
}
fn validate(takes:List<Print>)->Result<u32,String> {
    let source=takes.at_or(0,Print{value:empty(),headroom:None}).value;
    var size:u32=0;
    var error:String="";
    for take in takes {
        let s=take.value;
        if error=="" {
            error=meter.pcm(s).fold(fn(x)=>"",fn(e)=>e);
            if error=="" && (s.sampleRate!=source.sampleRate || s.channels!=source.channels) {
                error="Audition prints must share a sample format";
            }
            if error=="" && take.headroom.fold(fn(x)=> !is_finite(x) || x==0f64,fn(u)=>false) {
                error="A print needs finite nonzero headroom";
            }
        }
        if length(s.samples)>size {size=length(s.samples);}
    }
    if error!="" {return Err(error);}
    return Ok(size);
}
fn allMeasured(rows:List<j.Json>,key:String)->Bool {
    return foldl(rows,true,fn(row)=>fn(ok)=>ok && d.get(row,key)!=j.null());
}
fn method(rows:List<j.Json>)->String {
    if allMeasured(rows,"integratedLufs") {return "integratedLufs";}
    return if allMeasured(rows,"rmsDbFS") {"rmsDbFS"} else {""};
}
fn gain(value:f64,limit:f64,matching:String,ceiling:f64,peak:f64)->f64 {
    if matching=="" && is_nan(peak) {return 0f64;}
    return core.gain_db(matching!="",limit,value,ceiling,peak);
}
fn prepare(takes:List<Print>,settings:j.Json)->Result<Plan,String> {
    if !v.only(settings,["targetLufs","ceilingDbTP"]) {return Err("Invalid audition settings");}
    let requested=v.read(settings,"targetLufs",-18f64);
    let ceiling=v.read(settings,"ceilingDbTP",-1f64);
    if !v.range(requested,-36f64,-9f64) || !v.range(ceiling,-12f64,-0.1f64) {
        return Err("Invalid audition loudness target or ceiling");
    }
    let size=validate(takes)?;
    let tapes=takes.map(fn(row)=>tape(row,size));
    let source=tapes.at_or(0,empty());
    let frames=pcm.frames(source);
    let reports=tapes.map(fn(s)=>meter.measure(s,0,frames));
    let matching=method(reports);
    let peaks=reports.map(fn(r)=>v.value(r,"truePeakDbTP"));
    let values=reports.map(fn(r)=>v.value(r,matching));
    let target=if matching=="rmsDbFS" {values.at_or(0,requested)} else {requested};
    let limit=if matching!="" {core.match_floor(target,ceiling,values,peaks)} else {0f64};
    let gains=values.map_indexed(fn(i)=>fn(value)=>gain(value,limit,matching,ceiling,peaks.at_or(i,0f64)));
    return Ok(Plan{tapes:tapes,meters:reports,gains:gains,matching:matching,level:limit,ceiling:ceiling,
        rate:source.sampleRate,frames:frames});
}
fn header(plan:Plan,trimDb:f64)->List<j.Member> {
    let methodName=if plan.matching=="" {j.null()} else {j.text(plan.matching)};
    let value=meter.rounded(plan.level+trimDb);
    return [v.whole("sampleRate",plan.rate),v.whole("frames",plan.frames),d.member("matching",methodName),
        d.member("matchingLufs",if plan.matching=="integratedLufs" {value} else {j.null()}),
        d.member("matchingRmsDbFS",if plan.matching=="rmsDbFS" {value} else {j.null()})];
}
fn detail(plan:Plan,i:u32,trimDb:f64)->List<j.Member> {
    return [d.member("before",plan.meters.at_or(i,j.null())),v.num("gainDb",meter.round(plan.gains.at_or(i,0f64)+trimDb))];
}
fn listen(plan:Plan)->List<pcm.Audio> {
    let gains=plan.gains;
    return plan.tapes.map_indexed(fn(i)=>fn(s)=>scaled(s,core.gain(gains.at_or(i,0f64))));
}
pub fn match(takes:List<Print>,settings:j.Json)->Result<Matched,String> {
    if length(takes)<1 || length(takes)>9 {return Err("Match one to nine audition prints");}
    let plan=prepare(takes,settings)?;
    let audio=listen(plan);
    let reports=audio.map_indexed(fn(i)=>fn(s)=>j.object(detail(plan,i,0f64).concat([
        d.member("playback",meter.measure(s,0,plan.frames))])));
    let head=header(plan,0f64);
    let report=j.object(head.take(3).concat([v.num("ceilingDbTP",plan.ceiling)]).concat(head.drop(3)).concat([v.entries("takes",reports)]));
    return Ok(Matched{audio:audio,report:report});
}
fn subtract(a:pcm.Audio,b:pcm.Audio)->pcm.Audio {
    let right=fft.scratch(b.samples);
    var output:Buffer<f64>=Buffer.empty();
    var i:u32=0;
    let samples=a.samples;
    for x in samples {
        output=output.push(x-right.at_or(i,0f64));
        i=i+1;
    }
    return pcm.Audio{..a,samples:output.freeze()};
}
fn peakTrim(s:pcm.Audio,ceiling:f64)->f64 {
    let stats=core.sample_peak(s.samples,core.SamplePeak{maximum:0f64,overs:0,valid:true});
    return core.trim(core.gain(ceiling),meter.truePeak(s.samples,s.channels,stats.maximum));
}
fn comparison(plan:Plan,trim:f64,effectTrim:f64)->j.Json {
    let trimDb=meter.round(core.decibels(trim));
    let takes=j.object([d.member("bypass",j.object(detail(plan,0,trimDb))),d.member("rack",j.object(detail(plan,1,trimDb)))]);
    let polarity=v.str("polarity","processed-minus-bypass");
    return j.object(header(plan,trimDb).concat([v.num("ceilingDbTP",plan.ceiling),d.member("takes",takes),
        d.member("difference",j.object([polarity,v.num("sharedGainDb",trimDb)])),
        d.member("effect",j.object([polarity,d.member("gainDb",meter.level(effectTrim))]))]));
}
pub fn compare(dry:Print,wet:Print,settings:j.Json)->Result<Comparison,String> {
    let plan=prepare([dry,wet],settings)?;
    let pair=listen(plan);
    let a=pair.at_or(0,empty());
    let b=pair.at_or(1,empty());
    let delta=subtract(b,a);
    let trim=peakTrim(delta,plan.ceiling);
    let bypass=if trim<1f64 {scaled(a,trim)} else {a};
    let value=if trim<1f64 {scaled(b,trim)} else {b};
    // Recompute from the two delivered signals for bit-exact null tests.
    let difference=if trim<1f64 {subtract(value,bypass)} else {delta};
    let raw=subtract(plan.tapes.at_or(1,empty()),plan.tapes.at_or(0,empty()));
    let effectTrim=peakTrim(raw,plan.ceiling);
    return Ok(Comparison{bypass:bypass,value:value,difference:difference,effect:scaled(raw,effectTrim),
        report:comparison(plan,trim,effectTrim)});
}
