module Studio.MediaGraphPatternTests;
import "std:json" as j;
import "../src/media_graph_records.ink" as v;
import "../src/media_graph_pattern.ink" as pattern;
import "../src/portauthor_document.ink" as d;

fn ratio(n:f64,q:f64)->j.Json {return j.object([v.num("numerator",n),v.num("denominator",q)]);}
fn step(id:String,at:f64,extra:List<j.Member>)->j.Json {
    return j.object([v.str("id",id),v.num("beat",at),v.str("pad","hat")].concat(extra));
}
fn when(fields:List<j.Member>)->j.Member {return d.member("when",j.object(fields));}
fn roll(fields:List<j.Member>)->j.Member {return d.member("roll",j.object(fields));}
fn fill(id:String,name:String,add:Bool)->j.Json {
    let fields=[v.str("id",id),v.whole("from",3),v.whole("to",4),v.entries("steps",[step(name,3.5f64,[])])];
    return j.object(if add {fields.concat([v.str("mode","add")])} else {fields});
}
fn place(cycle:u32,id:String)->j.Json {return j.object([v.whole("cycle",cycle),v.str("id",id)]);}
fn program(rows:List<j.Json>)->j.Json {
    return j.object([v.str("id","quay"),v.whole("length",4),v.whole("seed",22),v.entries("steps",rows)]);
}
fn source(extra:Bool)->j.Json {
    let subdivision=roll([v.whole("count",4),d.member("spacing",ratio(1f64,4f64)),
        v.entries("velocity",[j.number("0.25"),j.number("1")]),v.entries("tune",[j.number("0"),j.number("-300")])]);
    let rows=[step("start",0f64,[]),step("odd",1f64,[when([v.whole("every",2),v.whole("phase",1)])]),
        step("never",0.5f64,[when([v.whole("chance",0)])]),step("chance",2f64,[when([v.num("chance",0.45f64)])]),
        step("anticipate",1.75f64,[when([v.flag("fill",true)])]),
        step("roll",2.5f64,[v.num("gate",0.25f64),v.num("velocity",0.8f64),v.num("offset",-0.006f64),subdivision])];
    let main=program(if extra {[step("unrelated",0.25f64,[])].concat(rows)} else {rows});
    return d.overlay(main,[v.entries("fills",[fill("cut","rim",false),fill("overlay","tick",true)])]);
}
fn render()->j.Json {
    return j.object([v.whole("sampleRate",8000),d.member("map",j.object([v.whole("tempo",120),v.num("swing",0.58f64)]))]);
}
fn settings()->j.Json {
    return j.object([v.whole("cycles",16),v.entries("fills",[place(1,"cut"),place(2,"overlay")]),d.member("render",render())]);
}
fn byStep(rows:List<j.Json>,name:String)->List<j.Json> {return rows.filter(fn(row)=>d.text(row,"step")==name);}
fn rolls(rows:List<j.Json>,cycle:u32)->List<u32> {
    return byStep(rows,"roll").filter(fn(row)=>v.index(row,"cycle")==cycle).map(fn(row)=>v.index(row,"sub"));
}
fn choices(rows:List<j.Json>)->List<String> {return byStep(rows,"chance").map(fn(row)=>v.key(row));}
fn id(rows:List<j.Json>,name:String)->j.Json {return rows.filter(fn(row)=>v.key(row)==name).at_or(0,j.null());}
fn test_pinned_pattern_rolls_replacement_overlay_and_decisions()->Bool {
    let run=pattern.perform(source(false),settings());
    let events=run.fold(fn(x)=>x.events,fn(e)=>[]);
    let rows=run.fold(fn(x)=>v.rows(x.report,"events"),fn(e)=>[]);
    let odd=length(byStep(rows,"odd"));
    let cut=rolls(rows,1);
    let overlay=rolls(rows,2);
    let anticipate=byStep(rows,"anticipate").map(fn(row)=>v.index(row,"cycle"));
    let last=id(events,"p0-roll-3");
    let time=j.object([d.member("beat",ratio(13f64,4f64)),d.member("offset",ratio(-3f64,500f64))]);
    let until=d.overlay(time,[d.member("beat",ratio(7f64,2f64))]);
    return odd==8 && cut==[0,1] && overlay==[0,1,2,3] && anticipate==[1,2] && byStep(rows,"never")==[] &&
        length(rows)==93 && events.map(fn(x)=>v.key(x))==rows.map(fn(x)=>v.key(x)) &&
        choices(rows)==["p10-chance-0","p11-chance-0","p12-chance-0"] && d.text(id(rows,"p1-rim-0"),"fill")=="cut" &&
        d.text(last,"pad")=="hat" && v.value(last,"velocity")==0.8f64 && d.get(last,"time")==time && d.get(last,"until")==until &&
        v.value(d.get(last,"play"),"tune")== -300f64 && d.get(d.get(last,"play"),"gate")==j.boolean(true);
}
fn test_graph_seed_decisions_survive_an_unrelated_insert()->Bool {
    let out=pattern.programPads(source(true),settings());
    let events=out.fold(fn(x)=>x.events,fn(e)=>[]);
    let value=out.fold(fn(x)=>x.value,fn(e)=>j.null());
    let report=out.fold(fn(x)=>x.report,fn(e)=>j.null());
    return choices(v.rows(report,"events"))==["p10-chance-0","p11-chance-0","p12-chance-0"] && length(events)==109 &&
        v.rows(value,"events")==events && v.index(report,"cycles")==16 && v.index(report,"seed")==22 &&
        out.fold(fn(x)=>x.options==render() && d.get(x.value,"options")==x.options,fn(e)=>false);
}
fn test_exact_cut_edges_and_reordered_trace()->Bool {
    let rush=step("rush",0f64,[roll([v.whole("count",4),d.member("spacing",ratio(1f64,3f64))])]);
    let cut=j.object([v.str("id","middle"),d.member("from",ratio(1f64,3f64)),d.member("to",ratio(2f64,3f64)),
        v.entries("steps",[step("fill",0.5f64,[v.num("offset",0.25f64)])])]);
    let early=d.overlay(cut,[v.entries("steps",[step("fill",0.5f64,[v.num("offset",0.2f64)])])]);
    let spec=d.overlay(program([rush]),[v.entries("fills",[early])]);
    let tied=d.overlay(program([rush]),[v.entries("fills",[cut])]);
    let options=j.object([v.entries("fills",[place(0,"middle")]),d.member("startBeat",ratio(1f64,3f64))]);
    let result=pattern.programPads(spec,options);
    let events=result.fold(fn(x)=>x.events,fn(e)=>[]);
    let trace=result.fold(fn(x)=>v.rows(x.report,"events"),fn(e)=>[]);
    let tie=pattern.programPads(tied,options).fold(fn(x)=>x.events.map(fn(row)=>v.key(row)),fn(e)=>[]);
    let expected=["p0-rush-0","p0-rush-2","p0-fill-0","p0-rush-3"];
    return tie==["p0-rush-0","p0-rush-2","p0-rush-3","p0-fill-0"] &&
        events.map(fn(x)=>v.key(x))==expected && trace.map(fn(x)=>v.key(x))==expected &&
        d.get(d.get(events.at_or(1,j.null()),"time"),"beat")==j.number("1") && d.text(trace.at_or(2,j.null()),"fill")=="middle";
}
fn rejects(spec:j.Json,options:j.Json)->Bool {return pattern.perform(spec,options).fold(fn(x)=>false,fn(e)=>true);}
fn rejectsStep(extra:List<j.Member>)->Bool {return rejects(program([step("a",1f64,extra)]),j.object([]));}
fn test_reject_steps_ramps_gate_and_window_overrun()->Bool {
    let over=program([step("over",3.75f64,[roll([v.whole("count",2),v.num("spacing",0.25f64)])])]);
    let same=step("same",0f64,[]);
    let badGate=d.member("play",j.object([v.flag("gate",true)]));
    return pattern.perform(over,j.object([]))==Err("Pad step or roll exceeds its pattern or fill window") &&
        rejects(program([same,same]),j.object([])) && rejectsStep([badGate]) && rejectsStep([v.whole("gate",0)]) &&
        rejectsStep([roll([v.whole("count",33)])]) && rejectsStep([roll([v.whole("spacing",0)])]) &&
        rejectsStep([roll([v.entries("tune",[j.number("-4801"),j.number("0")])])]) &&
        rejectsStep([roll([v.entries("velocity",[j.number("0")])])]) && rejectsStep([when([v.whole("phase",1)])]) &&
        rejectsStep([when([v.whole("fill",1)])]) && rejectsStep([v.num("offset",0.251f64)]) &&
        rejectsStep([d.member("play",j.object([v.whole("tune",4800)])),roll([v.entries("tune",[j.number("1"),j.number("1")])])]);
}
fn test_cycle_fill_id_and_render_validation()->Bool {
    let patternWithFill=d.overlay(program([]),[v.entries("fills",[fill("cut","rim",false)])]);
    let twice=j.object([v.whole("cycles",2),v.entries("fills",[place(0,"cut"),place(0,"cut")])]);
    let duplicate=d.overlay(program([step("rim",0f64,[])]),[v.entries("fills",[fill("cut","rim",false)])]);
    let tiny=d.overlay(program([]),[v.whole("length",0)]);
    let malformed=pattern.programPads(patternWithFill,j.object([v.whole("cycles",513)]));
    return malformed==Err("Invalid pad cycle count or seed") && rejects(patternWithFill,twice) &&
        rejects(patternWithFill,j.object([v.entries("fills",[place(0,"missing")])])) && rejects(duplicate,j.object([])) &&
        rejects(patternWithFill,j.object([v.entries("fills",[place(1,"cut")])])) && rejects(tiny,j.object([])) &&
        rejects(program([]),j.object([v.num("seed",2147483648f64)])) &&
        rejects(program([]),j.object([d.member("render",j.object([v.whole("sampleRate",7999)]))])) &&
        rejects(program([step("a",0f64,[v.num("offset",-0.1f64)])]),j.object([]));
}
fn test_fractional_fill_roll_with_gate_and_signed_seed()->Bool {
    let control=d.member("play",j.object([v.whole("tune",12),v.flag("gate",true)]));
    let subdivision=roll([v.whole("count",2),d.member("spacing",ratio(1f64,7f64)),v.entries("velocity",[j.number("2"),j.number("0")])]);
    let variation=step("rim",3.5f64,[subdivision,control,d.member("gate",ratio(1f64,7f64)),v.num("offset",-0.011f64)]);
    let active=d.overlay(fill("cut","rim",false),[v.entries("steps",[variation])]);
    let options=j.object([v.entries("fills",[place(0,"cut")]),v.num("seed",-2147483648f64)]);
    let spec=d.overlay(program([]),[v.entries("fills",[active])]);
    let result=pattern.programPads(spec,options);
    let events=result.fold(fn(x)=>x.events,fn(e)=>[]);
    let a=events.at_or(0,j.null());
    let b=events.at_or(1,j.null());
    return length(events)==2 && d.get(a,"until")==d.get(b,"time") && v.value(a,"velocity")==1f64 && v.value(b,"velocity")==0f64 &&
        result.fold(fn(x)=>v.value(x.report,"seed")== -2147483648f64,fn(e)=>false);
}
