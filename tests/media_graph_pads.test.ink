module Studio.MediaGraphPadTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_pads.ink" as pads;
import "../src/media_graph_pad_edit.ink" as edit;
import "../src/portauthor_document.ink" as d;

fn ratio(n:u32,q:u32)->j.Json {return j.object([v.whole("numerator",n),v.whole("denominator",q)]);}
fn beat(n:u32)->j.Json {return j.object([v.whole("beat",n)]);}
fn hit(id:String,at:j.Json)->j.Json {return j.object([v.str("id",id),v.str("pad","hat"),d.member("time",at)]);}
fn doc(events:List<j.Json>)->j.Json {return j.object([v.entries("events",events)]);}
fn play(fields:List<j.Member>)->j.Member {return d.member("play",j.object(fields));}
fn ids(rows:List<j.Json>)->List<String> {return rows.map(fn(row)=>v.key(row));}
fn names(raw:j.Json)->List<String> {return ids(v.rows(raw,"events"));}
fn small()->j.Json {
    let rows=[hit("late",beat(8)),hit("early",j.number("0")),hit("tied",j.object([v.whole("bar",2)])),hit("first",beat(0))];
    let map=j.object([v.entries("changes",[j.object([v.whole("beat",8),v.whole("tempo",100)])])]);
    return pads.document(rows,j.object([v.whole("sampleRate",96000),v.flag("stems",true),d.member("map",map)]));
}
fn options()->j.Json {return j.object([v.whole("sampleRate",8000)]);}
fn pulse(channel:String,at:j.Json,value:j.Json)->j.Json {
    return j.object([v.str("channel",channel),v.str("kind","pulse"),d.member("time",at),d.member("value",value)]);
}
fn recording()->j.Json {
    let row=pulse("hat",ratio(1,3),j.object([v.num("velocity",0.55f64),play([v.num("pan",-0.7f64)])]));
    let state=j.object([v.str("channel","hat"),v.num("time",0.82f64),v.num("value",0.77f64)]);
    return doc([row,pulse("other",j.number("0.42"),j.boolean(true)),pulse("hat",j.number("0.5"),j.boolean(false)),
        pulse("hat",j.number("0.61"),j.number("0.85")),state]);
}
fn sends()->j.Member {return d.member("sends",j.object([v.num("echo",0.4f64)]));}
fn routes()->j.Json {
    let route=j.object([v.str("pad","hat"),v.num("duration",0.08f64),play([v.flag("gate",true),sends()])]);
    return j.object([d.member("hat",route)]);
}
fn set(id:String,changes:List<j.Member>)->j.Json {
    return j.object([v.str("op","set"),v.str("id",id),d.member("changes",j.object(changes))]);
}
fn remove(id:String)->j.Json {return j.object([v.str("op","delete"),v.str("id",id)]);}
fn add(row:j.Json)->j.Json {return j.object([v.str("op","add"),d.member("event",row)]);}
fn test_performance_validates_and_sorts_exact_ties_without_rewriting()->Bool {
    let take=pads.validate(small()).fold(fn(x)=>x,fn(e)=>j.null());
    let rows=v.rows(take,"events");
    let empty=pads.validate(doc([]));
    return ids(rows)==["early","first","late","tied"] && d.get(rows.at_or(3,j.null()),"time")==j.object([v.whole("bar",2)]) &&
        d.get(take,"options")==d.get(small(),"options") && empty==Ok(pads.document([],j.object([]))) &&
        pads.validate(take)==Ok(take);
}
fn test_capture_routes_keep_exact_times_and_skipped_pulse_indices()->Bool {
    let take=edit.capture(recording(),routes(),options()).fold(fn(x)=>x,fn(e)=>j.null());
    let graph=edit.capturePadPerformance(recording(),routes(),options());
    let hits=names(take);
    let rows=v.rows(take,"events");
    let first=rows.at_or(0,j.null());
    let expected=j.object([v.flag("gate",true),sends(),v.num("pan",-0.7f64)]);
    return hits==["pulse-0","pulse-3"] && d.get(first,"time")==ratio(1,3) && d.get(first,"play")==expected &&
        v.value(first,"velocity")==0.55f64 && v.value(rows.at_or(1,j.null()),"velocity")==0.85f64 &&
        graph==Ok(pads.Output{value:take,events:rows,options:options()});
}
fn test_id_edits_merge_play_delete_nulls_and_preserve_original()->Bool {
    let take=edit.capture(recording(),routes(),options()).fold(fn(x)=>x,fn(e)=>j.null());
    let changes=set("pulse-0",[v.num("time",0.72f64),play([d.member("pan",j.null()),v.whole("tune",200)])]);
    let answer=d.overlay(hit("answer",j.number("0.49")),[v.num("velocity",0.35f64)]);
    let ops=[changes,remove("pulse-3"),add(answer)];
    let next=edit.edit(take,ops).fold(fn(x)=>x,fn(e)=>j.null());
    let graph=edit.editPadPerformance(take,ops);
    let updated=v.rows(next,"events");
    let after=d.get(updated.at_or(1,j.null()),"play");
    let before=d.get(v.rows(take,"events").at_or(0,j.null()),"play");
    let broken=edit.edit(take,[set("pulse-0",[d.member("duration",j.null())])]);
    return ids(updated)==["answer","pulse-0"] && after==j.object([v.flag("gate",true),sends(),v.whole("tune",200)]) &&
        v.value(before,"pan")== -0.7f64 && !d.has(before,"tune") && broken==Err("A per-hit gate needs a duration or until") &&
        graph==Ok(pads.Output{value:next,events:updated,options:options()});
}
fn test_reinserted_ties_and_atomic_edit_validation()->Bool {
    let take=small();
    let ops=[remove("early"),add(hit("early",j.number("0"))),set("tied",[d.member("time",beat(0))])];
    let reordered=edit.edit(take,ops).fold(fn(x)=>names(x),fn(e)=>[]);
    let repaired=[set("early",[v.num("velocity",2f64)]),set("early",[v.num("velocity",0.5f64)])];
    let reject=ops.concat([remove("missing")]);
    return reordered==["first","tied","early","late"] && edit.edit(take,reject)==Err("Unknown pad event to edit") &&
        edit.edit(take,[add(hit("early",beat(1)))])==Err("Invalid pad event to add") &&
        edit.edit(take,[set("early",[v.str("id","other")])])==Err("Invalid pad edit") &&
        edit.edit(take,[set("early",[v.whole("play",2)])])==Err("Per-hit changes need a record") &&
        edit.edit(take,repaired).fold(fn(x)=>v.value(v.rows(x,"events").at_or(0,j.null()),"velocity")==0.5f64,fn(e)=>false) &&
        names(take)==["late","early","tied","first"];
}
fn invalid(fields:List<j.Member>)->Bool {
    return pads.validate(doc([d.overlay(hit("ev",j.number("0")),fields)])).fold(fn(x)=>false,fn(e)=>true);
}
fn test_gate_and_per_hit_boundaries()->Bool {
    let settings=[v.str("sample","a"),v.str("layer","b"),v.whole("startSample",32000000),v.flag("gate",true),
        v.num("pan",-1f64),v.whole("tune",4800),d.member("filter",j.object([v.str("type","lowpass"),v.whole("hz",20)])),sends()];
    let row=d.overlay(hit("a",j.number("3600")),[v.str("note","C-1"),v.whole("duration",120),play(settings)]);
    let next=j.object([v.str("id","b"),v.str("note","G9"),d.member("time",beat(1)),d.member("until",beat(2))]);
    let accepted=pads.validate(pads.document([row,next],j.object([v.whole("duration",3600)]))).fold(fn(x)=>names(x),fn(e)=>[]);
    return accepted==["b","a"] && invalid([v.whole("duration",0)]) && invalid([v.whole("duration",121)]) &&
        invalid([v.whole("until",0)]) && invalid([v.whole("duration",1),v.whole("until",1)]) &&
        invalid([play([v.str("layer","a")])]) && invalid([play([v.num("pan",1.1f64)])]) && invalid([play([v.flag("gate",false)])]) &&
        invalid([v.num("note",1.2f64)]) && invalid([v.str("note","C10")]) && invalid([v.num("time",-0.01f64)]) &&
        invalid([play([d.member("sends",j.object([v.whole("prototype",0)]))])]) &&
        invalid([play([v.str("sample","a"),v.whole("startSample",32000001)])]);
}
fn test_reject_bad_route_pulse_controls_documents_and_budgets()->Bool {
    let hidden=doc([pulse("hat",j.number("0"),j.object([v.str("pad","other")]))]);
    let blocked=edit.capturePadPerformance(hidden,routes(),options());
    let unknown=j.object([d.member("prototype",j.object([v.str("pad","hat")]))]);
    let row=hit("a",j.number("0"));
    return blocked.fold(fn(x)=>false,fn(e)=>true) && edit.capture(doc([]),unknown,options())==Err("Pad capture needs named input channel routes") &&
        pads.validate(doc([row,row]))==Err("Pad IDs must be unique") && pads.validate(j.object([]))==Err("Invalid pad event list") &&
        pads.validate(pads.document([],j.object([v.whole("sampleRate",96001)])))==Err("Invalid pad render options") &&
        pads.validate(pads.document([],j.object([v.whole("duration",0)])))==Err("Performance duration must be positive") &&
        pads.validate(doc(buffer_fill(24577,j.null()).freeze()))==Err("Invalid pad event list") &&
        edit.editPadPerformance(doc([]),buffer_fill(8193,j.null()).freeze())==Err("Invalid pad edit list");
}
