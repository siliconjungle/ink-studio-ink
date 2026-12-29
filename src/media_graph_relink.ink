module Studio.MediaGraphRelink;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_packs.ink" as records;
import "portmedia_post.ink" as post;
import "media_graph_records.ink" as v;
import "media_graph_recorder.ink" as rec;
import "media_graph_assets.ink" as bank;
import "media_graph_editorial.ink" as edit;
import "media_graph_revise.ink" as revision;
import "media_graph_takes.ink" as takes;

record Output {value:j.Json,assets:rec.Bank,report:j.Json,}
record Context {catalog:rec.Catalog,original:j.Json,selected:j.Json,}
record State {values:List<bank.Asset>,generated:j.Json,cost:f64,changes:List<j.Json>,links:List<j.Json>,}
record Batch {state:State,alternates:List<j.Json>,issues:List<j.Json>,}
fn validLink(c:Context,row:j.Json)->Bool {
    let id=d.text(row,"clip");
    let extra=v.coalesce(row,"alternates",j.array([]));
    return v.only(row,["clip","scene","take","anchor","recorderSample","alternates","prefer","handles"]) &&
        v.id(id) && d.has(c.selected,id) && rec.token(d.text(row,"scene")) && rec.token(d.text(row,"take")) &&
        (!d.has(row,"anchor") || v.id(d.text(row,"anchor"))) && (!d.has(row,"recorderSample") || rec.clockSample(d.get(row,"recorderSample"))) &&
        (d.has(row,"anchor") || d.has(row,"recorderSample")) && (!d.has(row,"prefer") || v.id(d.text(row,"prefer"))) &&
        v.integer(v.orNumber(row,"handles",0f64),0f64,c.catalog.rate*10f64) && v.isArray(extra) && length(v.items(extra))<=12;
}
fn invalidLink()->String {return "A recorder link needs a unique clip, exact scene/take, and source anchor or recorder sample";}
fn candidates(c:Context,row:j.Json)->Result<List<rec.Recording>,String> {
    if !validLink(c,row) {return Err(invalidLink());}
    let scene=d.text(row,"scene");
    let take=d.text(row,"take");
    let recordings=c.catalog.rows;
    var choices:List<rec.Recording>=recordings.filter(fn(t)=>t.scene==scene && t.take==take);
    var ids:List<String>=choices.map(fn(t)=>t.id);
    var error:String="";
    for raw in v.rows(row,"alternates") {
        let name=v.string(raw);
        if !v.inSet(name,ids) {
            let matchRows=recordings.filter(fn(t)=>t.id==name && t.scene==scene);
            if length(matchRows)==0 {error=invalidLink();}
            choices=choices.concat(matchRows);
            ids=ids.concat([name]);
        }
    }
    if error!="" {return Err(error);}
    if length(choices)>15 || (d.has(row,"prefer") && !v.inSet(d.text(row,"prefer"),ids)) {
        return Err("Recorder link has too many matches or an unknown preferred take");
    }
    return Ok(choices);
}
// Recorder take edits are compared in wire order. Two JSON numbers with
// different decimal spelling still represent the same serialized value.
fn fields(row:j.Json)->List<String> {return d.fields(row).map(fn(x)=>x.key);}
fn sameTrim(a:j.Json,b:j.Json)->Bool {
    return fields(a)==fields(b) && fields(d.get(a,"handles"))==fields(d.get(b,"handles")) && records.equal(a,b);
}
fn extract(c:Context,s:State,t:rec.Recording,asset:String)->Result<State,String> {
    if !v.id(asset) || (!t.direct && bank.find(c.catalog.assets.values,asset)!=None) {
        return Err("Recorder channel asset ID collides with the existing bank");
    }
    if t.direct || d.has(s.generated,asset) {return Ok(s);}
    let cost=s.cost+t.frames*f64_from_u32(length(t.channels));
    if cost>16e6f64 {return Err("Recorder channel extraction exceeds its PCM budget");}
    let output=bank.Asset{name:asset,source:rec.pick(t)};
    return Ok(State{..s,cost:cost,values:s.values.concat([output]),generated:d.overlay(s.generated,[v.str(asset,t.asset)])});
}
fn apply(c:Context,b:Batch,row:j.Json,recording:rec.Recording,sync:rec.Sync,trim:post.Span)->Result<Batch,String> {
    let asset=if recording.direct {recording.asset} else {string_concat("rec-",recording.id)};
    let state=extract(c,b.state,recording,asset)?;
    let clip=d.text(row,"clip");
    let raw=j.object([v.str("asset",asset),d.member("sync",j.object([v.num("sample",sync.pin)])),v.num("fromSample",trim.first),
        v.num("toSample",trim.last),d.member("handles",takes.range(trim.head,trim.tail))]);
    let existing=d.get(d.get(c.original,clip),"takes");
    if d.has(existing,recording.id) && !sameTrim(d.get(existing,recording.id),raw) {
        return Err(string_concat("Recorder take ID collides with an existing edit on ",clip));
    }
    let change=j.object([v.str("op","put-take"),v.str("clip",clip),v.str("take",recording.id),d.member("source",raw)]);
    let channels=recording.channels.map(fn(x)=>v.number(f64_from_u32(x)));
    let alt=j.object([v.str("id",recording.id),v.str("kind",recording.kind),v.str("asset",asset),v.entries("channels",channels),
        v.num("sourceSample",sync.pin),v.str("alignment",sync.alignment)]);
    let next=State{..state,changes:state.changes.concat([change])};
    return Ok(Batch{..b,state:next,alternates:b.alternates.concat([alt])});
}
fn offer(c:Context,b:Batch,row:j.Json,take:rec.Recording,current:j.Json)->Result<Batch,String> {
    let sync=rec.sync(take,row,c.catalog.rate);
    if sync.pin<0f64 {
        let issue=j.object([v.str("source",take.id),v.str("reason","missing-sync")]);
        return Ok(Batch{..b,issues:b.issues.concat([issue])});
    }
    let source=d.get(current,"source");
    let span=post.trim(sync.pin,take.frames,f64_from_u32(take.source.sampleRate),c.catalog.rate,
        v.value(source,"first"),v.value(source,"last"),v.orNumber(row,"handles",0f64));
    if !span.valid {
        let issue=j.object([v.str("source",take.id),v.str("reason","insufficient-media"),v.num("sourceSample",sync.pin)]);
        return Ok(Batch{..b,issues:b.issues.concat([issue])});
    }
    return apply(c,b,row,take,sync,span);
}
fn finish(batch:Batch,row:j.Json,current:j.Json)->State {
    let clip=d.text(row,"clip");
    let preferred=d.text(row,"prefer");
    let available=foldl(batch.alternates,false,fn(x)=>fn(hit)=>hit || v.key(x)==preferred);
    let selected=if available {preferred} else {d.text(current,"take")};
    var changes:List<j.Json>=batch.state.changes;
    if selected!=d.text(current,"take") {
        if length(v.rows(current,"comp"))>0 {
            changes=changes.concat([j.object([v.str("op","comp"),v.str("clip",clip),v.entries("ranges",[])])]);
        }
        changes=changes.concat([j.object([v.str("op","take"),v.str("clip",clip),v.str("take",selected)])]);
    }
    let result=j.object([v.str("clip",clip),v.str("scene",d.text(row,"scene")),v.str("take",d.text(row,"take")),
        v.entries("alternates",batch.alternates),v.entries("issues",batch.issues),v.str("selected",selected)]);
    return State{..batch.state,changes:changes,links:batch.state.links.concat([result])};
}
fn link(c:Context,state:State,row:j.Json)->Result<State,String> {
    let choices=candidates(c,row)?;
    let current=d.get(c.selected,d.text(row,"clip"));
    let issues=if length(choices)==0 {[j.object([v.str("reason","scene-take-not-found")])]} else {[]};
    let initial:Result<Batch,String>=Ok(Batch{state:state,alternates:[],issues:issues});
    let batch=foldl(choices,initial,fn(t)=>fn(s)=>s.fold(fn(b)=>offer(c,b,row,t,current),fn(e)=>Err(e)))?;
    return Ok(finish(batch,row,current));
}
fn prepare(session:j.Json,assets:rec.Bank,settings:j.Json)->Result<State,String> {
    let base=edit.inspect(session,assets.values)?;
    let catalog=rec.catalog(settings,assets,v.value(session,"sampleRate"))?;
    let rows=v.rows(settings,"links");
    if !v.distinct(rows.map(fn(x)=>d.text(x,"clip"))) {return Err(invalidLink());}
    let original=j.object(v.rows(session,"clips").map(fn(x)=>d.member(v.key(x),x)));
    let selected=j.object(v.rows(base,"clips").map(fn(x)=>d.member(v.key(x),x)));
    let c=Context{catalog:catalog,original:original,selected:selected};
    let initial:Result<State,String>=Ok(State{values:assets.values,generated:j.object([]),cost:0f64,changes:[],links:[]});
    return foldl(rows,initial,fn(row)=>fn(s)=>s.fold(fn(x)=>link(c,x,row),fn(e)=>Err(e)));
}
pub fn relink(session:j.Json,assets:rec.Bank,settings:j.Json)->Result<Output,String> {
    let state=prepare(session,assets,settings)?;
    let updated=revision.revise(session,state.values,j.array(state.changes))?;
    let report=j.object([v.entries("links",state.links),d.member("generated",state.generated)]);
    return Ok(Output{value:updated.value,assets:rec.Bank{..assets,values:state.values},report:report});
}
