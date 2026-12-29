module Studio.MediaGraphPost;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "js_math.ink" as math;
import "portmedia_post.ink" as post;
import "media_graph_audio.ink" as audio;
import "media_graph_assets.ink" as bank;
import "media_graph_records.ink" as v;
import "media_graph_spots.ink" as spots;
import "media_graph_reconform.ink" as edit;

record Verification {
    frames:u32,sampleRate:u32,channels:u32,stems:List<String>,maxError:f64,rmsError:f64,worstSample:f64,
}
fn aligned(source:audio.Audio,lane:bank.Asset)->String {
    let s=lane.source;
    if s.sampleRate!=source.sampleRate || s.channels!=source.channels || length(s.samples)!=length(source.samples) {
        return string_concat("Stem clock differs from the print: ",lane.name);
    }
    return audio.audio(s).fold(fn(x)=>"",fn(e)=>e);
}
fn accumulate(prior:Buffer<f64>,samples:List<f64>)->Buffer<f64> {
    var sum:Buffer<f64>=prior;
    var i:u32=0;
    for sample in samples {
        let value=sum.at_or(i,0f64)+sample;
        sum=sum.set(i,value);
        i=i+1;
    }
    return sum;
}
fn measure(sum:Buffer<f64>,samples:List<f64>,channels:u32)->post.Verification {
    var position:u32=0;
    var peak:f64=0f64;
    var power:f64=0f64;
    var worst:f64=0f64;
    for value in samples {
        let error=math.abs(sum.at_or(position,0f64)-value);
        if error>peak {
            peak=error;
            worst=f64_from_u32(quot_or(position,channels,0));
        }
        power=power+error*error;
        position=position+1;
    }
    return post.Verification{maxError:peak,power:power,worstSample:worst};
}
pub fn verify(mix:audio.Audio,stems:List<bank.Asset>)->Result<Verification,String> {
    let source=audio.audio(mix)?;
    if length(stems)<1 || length(stems)>48 || !bank.distinct(stems) {return Err("Verify at least one aligned stem");}
    let issue=foldl(stems,"",fn(lane)=>fn(error)=>if error=="" {aligned(source,lane)} else {error});
    if issue!="" {return Err(issue);}
    // Add each aligned stem once, in caller order. Scan the resulting
    // interleaved sum in order so ties keep the first frame of maximum error.
    let n=length(source.samples);
    var sum:Buffer<f64>=buffer_fill(n,0f64);
    for stem in stems {sum=accumulate(sum,stem.source.samples);}
    let meter=measure(sum,source.samples,source.channels);
    return Ok(Verification{frames:audio.frames(source),sampleRate:source.sampleRate,channels:source.channels,stems:stems.map(fn(s)=>s.name),
        maxError:meter.maxError,rmsError:post.rms(meter.power,f64_from_u32(n)),worstSample:meter.worstSample});
}
fn shot(row:j.Json)->post.Shot {
    return post.Shot{start:v.read(row,"start",0f64),frames:v.read(row,"frames",0f64),in_frame:v.read(row,"inFrame",0f64),
        from:v.read(row,"fromSample",0f64),to:v.read(row,"toSample",0f64)};
}
fn picture(before:spots.Clock,after:spots.Clock)->List<j.Json> {
    let left=spots.spans(before);
    let right=spots.spans(after);
    let prior=j.object(left.map(fn(x)=>d.member(v.key(x),x)));
    let proposed=j.object(right.map(fn(x)=>d.member(v.key(x),x)));
    let ordered=left.concat(right.filter(fn(x)=>!d.has(prior,v.key(x))));
    var out:Buffer<j.Json>=Buffer.empty();
    for row in ordered {
        let id=v.key(row);
        let a=d.get(prior,id);
        let b=d.get(proposed,id);
        out=out.push(j.object([v.str("id",id),v.str("change",post.change(shot(a),shot(b))),d.member("before",a),d.member("after",b)]));
    }
    return out.freeze();
}
fn attention(report:j.Json)->List<j.Json> {
    var result:Buffer<j.Json>=Buffer.empty();
    for row in v.rows(report,"changes") {
        let range=d.get(row,"afterRange");
        let issue=d.text(d.get(row,"after"),"issue");
        let reason=post.attention(issue!="",d.text(row,"status")=="trimmed",v.value(range,"fromSample"),v.value(range,"toSample"));
        if reason==1 {result=result.push(j.object([v.str("clip",v.key(row)),v.str("reason",issue),v.str("action","respots-or-remove")]));}
        if reason==2 {result=result.push(j.object([v.str("clip",v.key(row)),v.str("reason","range-changed"),v.str("action","check-handles")]));}
    }
    for row in v.rows(report,"collisions") {
        result=result.push(j.object([d.member("clips",d.get(row,"clips")),v.str("reason","new-overlap"),v.str("action","audition-overlap")]));
    }
    return result.freeze();
}
pub fn reviewPicture(session:j.Json,assets:List<bank.Asset>,revision:j.Json)->Result<edit.Output,String> {
    let comparison=edit.reconform(session,assets,revision)?;
    let before=spots.compile(session)?;
    let after=spots.compile(comparison.session)?;
    let extra=[v.entries("picture",picture(before,after)),v.entries("attention",attention(comparison.report))];
    return Ok(edit.Output{..comparison,report:d.overlay(comparison.report,extra)});
}
