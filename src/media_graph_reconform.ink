module Studio.MediaGraphReconform;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_json.ink" as data;
import "portmedia_editorial.ink" as kernel;
import "media_graph_records.ink" as v;
import "media_graph_editorial.ink" as edit;
import "media_graph_mix.ink" as mix;
import "media_graph_audio.ink" as audio;
import "media_graph_assets.ink" as bank;

record Output {value:audio.Audio,before:audio.Audio,session:j.Json,report:j.Json,}
fn placements(plan:edit.Plan)->List<kernel.Placement> {
    let slots=v.slots(plan.clips.map(fn(x)=>x.track));
    return plan.clips.map_indexed(fn(i)=>fn(row)=>kernel.Placement{track:slots.at_or(i,0),missing:!row.placed,
        frame:v.read(d.get(row.report,"spot"),"frame",0f64),sample:row.pin,start:row.from,end:row.to});
}
fn change(old:j.Json,now:j.Json,delta:kernel.Delta)->j.Json {
    let shift=if delta.valid {v.number(delta.shift)} else {j.null()};
    let base=j.object([v.str("id",v.key(now)),v.str("status",delta.status),d.member("shiftSamples",shift),
        d.member("before",d.get(old,"spot")),d.member("after",d.get(now,"spot"))]);
    let before=if d.has(old,"range") {d.overlay(base,[d.member("beforeRange",d.get(old,"range"))])} else {base};
    return if d.has(now,"range") {d.overlay(before,[d.member("afterRange",d.get(now,"range"))])} else {before};
}
fn collision(rows:List<j.Json>,pair:kernel.Collision)->j.Json {
    let a=rows.at_or(pair.a,j.null());
    let b=rows.at_or(pair.b,j.null());
    let names=[v.key(a),v.key(b)];
    let clips=v.order(names).map(fn(i)=>j.text(names.at_or(i,"")));
    return j.object([v.entries("clips",clips),v.str("track",d.text(a,"track")),v.num("fromSample",pair.start),v.num("toSample",pair.end)]);
}
fn report(before:edit.Plan,after:edit.Plan,frames:f64,scale:mix.Meter)->j.Json {
    let old=edit.describe(before);
    let now=edit.describe(after);
    let prior=v.rows(old,"clips");
    let current=v.rows(now,"clips");
    let comparison=kernel.compare(placements(before),placements(after));
    let changes=comparison.changes.map_indexed(fn(i)=>fn(delta)=>change(prior.at_or(i,j.null()),current.at_or(i,j.null()),delta));
    let collisions=comparison.collisions.map(fn(pair)=>collision(current,pair));
    let fields=[d.member("before",old),d.member("after",now),v.num("frames",frames),v.entries("changes",changes),v.entries("collisions",collisions)];
    return j.object(fields.concat(mix.levels(scale)));
}
// Use the longer picture and a single peak for both previews. A spot lost
// in the new cut remains in the comparison and contributes silence.
fn preview(session:j.Json,before:edit.Plan,after:edit.Plan)->Result<Output,String> {
    let frames=kernel.pair_frames(before.clock.cut.end,after.clock.cut.end);
    if frames==0f64 {return Err("Reconform pair exceeds its combined PCM budget");}
    let left=mix.raw(before,frames,false,true)?;
    let right=mix.raw(after,frames,false,true)?;
    let scale=mix.meter(left.samples,right.samples)?;
    let a=mix.stereo(before.sampleRate,mix.normalize(left.samples,scale.headroom));
    let b=mix.stereo(after.sampleRate,mix.normalize(right.samples,scale.headroom));
    return Ok(Output{value:b,before:a,session:session,report:report(before,after,frames,scale)});
}
pub fn reconform(session:j.Json,assets:List<bank.Asset>,revision:j.Json)->Result<Output,String> {
    if !v.only(revision,["picture","world","map","clockMap"]) || length(d.fields(revision))==0 {
        return Err("Give the revised picture, world ledger, tempo map, or clock map");
    }
    let updated=data.clone(d.overlay(session,d.fields(revision)))?;
    let before=edit.compile(session,assets)?;
    let after=edit.compile(updated,assets)?;
    return preview(updated,before,after);
}
pub fn reconformEditorial(source:j.Json,assets:List<bank.Asset>,revision:j.Json)->Result<Output,String> {
    return reconform(source,assets,revision);
}
