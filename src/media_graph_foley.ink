module Studio.MediaGraphFoley;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portauthor_json.ink" as data;
import "portauthor_records.ink" as keys;
import "portmedia_rhythm.ink" as rhythm;
import "media_graph_records.ink" as v;
import "media_graph_conditions.ink" as filters;
import "media_graph_spots.ink" as spots;
import "media_graph_takes.ink" as takes;
import "media_graph_editorial.ink" as edit;
import "media_graph_assets.ink" as bank;

record Setup {
    source:j.Json,kit:j.Json,clock:spots.Clock,bindings:List<j.Json>,aliases:List<j.Member>,
    seed:j.Json,perspective:j.Json,
}
record Selection {key:String,take:String,performance:String,perspective:String,takes:j.Json,}
record State {clips:List<j.Json>,contacts:List<j.Json>,skipped:j.Json,ids:List<String>,}
record Output {value:j.Json,report:j.Json,}
fn side(name:String)->Bool {return name=="close" || name=="distant";}
fn mic(side:String,name:String)->String {return string_concat(side,string_concat("-",name));}
fn pair(entry:j.Member)->Bool {
    let row=entry.value;
    if !v.only(row,["close","distant"]) {return false;}
    return foldl(["close","distant"],true,fn(s)=>fn(ok)=>ok && v.id(mic(s,entry.key)) && d.object(d.get(row,s)) &&
        v.id(d.text(d.get(row,s),"asset")));
}
fn named(row:j.Json,limit:u32)->Bool {return takes.table(row,limit) && length(d.fields(row))>0;}
fn materials(raw:j.Json)->Result<Bool,String> {
    if !named(raw,64) {return Err("Invalid Foley materials");}
    var error:String="";
    for material in d.fields(raw) {
        if error=="" && !named(material.value,32) {error="Invalid Foley actions";}
        if error=="" {
            for action in d.fields(material.value) {
                if !named(action.value,8) {error="Invalid Foley performances";}
                if error=="" && !foldl(d.fields(action.value),true,fn(row)=>fn(ok)=>ok && pair(row)) {
                    error="Each Foley performance needs a named close and distant take";
                }
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(true);
}
fn binding(row:j.Json,library:j.Json,perspective:j.Json)->Bool {
    let on=d.get(row,"on");
    return v.only(row,["id","on","material","action","perspective","gain"]) && v.id(v.key(row)) &&
        v.only(on,["kind","system","where"]) && v.id(d.text(on,"kind")) && (!d.has(on,"system") || v.id(d.text(on,"system"))) &&
        (!d.has(row,"material") || d.has(library,d.text(row,"material"))) && (!d.has(row,"action") || v.id(d.text(row,"action"))) &&
        side(v.string(v.coalesce(row,"perspective",perspective))) && v.range(v.orNumber(row,"gain",1f64),0f64,4f64);
}
fn ordered(raw:j.Json)->List<j.Member> {
    let entries=d.fields(raw);
    let indices=v.order(entries.map(fn(x)=>x.key));
    return indices.map(fn(i)=>entries.at_or(i,d.member("",j.null())));
}
fn setup(source:j.Json)->Result<Setup,String> {
    let kit=d.get(source,"kit");
    let bindings=v.rows(source,"bindings");
    if !v.only(source,["kit","picture","world","sampleRate","map","sourceEdits","bindings","perspective","seed"]) ||
        !v.only(kit,["id","materials"]) || !v.id(v.key(kit)) || !v.integer(v.orNumber(source,"sampleRate",48000f64),8000f64,96000f64) ||
        !d.object(d.get(source,"world")) || length(bindings)<1 || length(bindings)>64 ||
        !v.integer(v.orNumber(source,"seed",0f64),0f64,4294967295f64) || !side(v.string(v.coalesce(source,"perspective",j.text("close")))) {
        return Err("Expected a Foley kit, picture, committed world ledger, and bindings");
    }
    let clock=spots.compile(source)?;
    let library=d.get(kit,"materials");
    let checked=materials(library)?;
    let perspective=v.field(source,"perspective",j.text("close"));
    if !v.distinct(bindings.map(fn(x)=>v.key(x))) || !foldl(bindings,true,fn(x)=>fn(ok)=>ok && binding(x,library,perspective)) {
        return Err("Invalid Foley event binding");
    }
    return Ok(Setup{source:source,kit:kit,clock:clock,bindings:bindings,aliases:ordered(clock.world.aliases),
        seed:v.field(source,"seed",j.number("0")),perspective:perspective});
}
fn alias(config:Setup,id:String)->String {
    var found:String="";
    for p in config.aliases {if found=="" && v.string(p.value)==id {found=p.key;}}
    return if found=="" {id} else {found};
}
fn hex(value:f64)->String {
    var n:u32=v.natural(value);
    var result:String="";
    for i in 0..8 {
        if i==0 || n>0 {
            let k=word_and(n,15);
            let char=string_slice("0123456789abcdef",k,k+1).fold(fn(x)=>x,fn(e)=>"");
            result=string_concat(char,result);
            n=wrapping_shr(n,4);
        }
    }
    return result;
}
fn choosePair(config:Setup,rule:j.Json,anchor:String,pairs:List<j.Member>)->Selection {
    // Both IDs have been restricted to ASCII without quotes or backslashes.
    // Serialize the pair exactly as the original seed input.
    let address=string_concat("[\"",string_concat(v.key(rule),string_concat("\",\"",string_concat(anchor,"\"]"))));
    let first=hex(keys.hashText(address,None));
    let second=hex(keys.hashText(address,Some(2463534242f64)));
    let key=string_concat("foley-",string_concat(first,string_concat("-",second)));
    let seed=v.orNumber(config.source,"seed",0f64);
    let index=rem_or(v.natural(keys.hashText(address,Some(seed))),length(pairs),0);
    let performance=pairs.at_or(index,d.member("",j.null())).key;
    let perspective=v.string(v.coalesce(rule,"perspective",config.perspective));
    var variants:Buffer<j.Member>=Buffer.empty();
    for pair in pairs {
        for s in ["close","distant"] {variants=variants.push(d.member(mic(s,pair.key),d.get(pair.value,s)));}
    }
    return Selection{key:key,performance:performance,perspective:perspective,take:mic(perspective,performance),takes:j.object(variants.freeze())};
}
fn place(c:Setup,s:State,event:j.Json,rule:j.Json,anchor:String,spot:j.Json)->Result<State,String> {
    let material=v.string(v.coalesce(rule,"material",d.get(event,"material")));
    let action=v.string(v.coalesce(rule,"action",d.get(event,"action")));
    let source=d.get(d.get(d.get(c.kit,"materials"),material),action);
    if !d.object(source) {return Err(string_concat("Foley binding ",string_concat(v.key(rule)," needs a kit action")));}
    let strength=v.orNumber(event,"strength",1f64);
    if !v.range(strength,0f64,1f64) {return Err("Foley strength must be in [0,1]");}
    let picked=choosePair(c,rule,anchor,ordered(source));
    if length(s.clips)>=512 || v.inSet(picked.key,s.ids) {return Err("Foley exceeds its editable contact budget or has duplicate IDs");}
    let gain=strength*v.orNumber(rule,"gain",1f64);
    let clip=j.object([v.str("id",picked.key),v.str("track","foley"),d.member("spot",j.object([v.str("event",anchor)])),
        v.str("take",picked.take),d.member("takes",picked.takes),v.num("gain",gain)]);
    let alternates=d.fields(picked.takes).filter(fn(x)=>x.key!=picked.take).map(fn(x)=>j.text(x.key));
    let row=j.object([v.str("clip",picked.key),v.str("binding",v.key(rule)),v.str("event",anchor),v.str("eventId",v.key(event)),
        v.str("material",material),v.str("action",action),v.str("performance",picked.performance),v.str("perspective",picked.perspective),
        v.str("take",picked.take),d.member("spot",spot),v.entries("alternates",alternates)]);
    return Ok(State{..s,clips:s.clips.concat([clip]),contacts:s.contacts.concat([row]),ids:s.ids.concat([picked.key])});
}
fn dispatch(c:Setup,s:State,event:j.Json,rule:j.Json)->Result<State,String> {
    let on=d.get(rule,"on");
    if d.text(on,"kind")!=d.text(event,"kind") || (d.has(on,"system") && d.text(on,"system")!=d.text(event,"system")) {return Ok(s);}
    let applies=filters.condition(on,event)?;
    if !applies {return Ok(s);}
    let key=alias(c,v.key(event));
    let spot=spots.spot(c.clock,j.object([v.str("event",key)]),0f64)?;
    if d.has(spot,"issue") {
        let reason=d.text(spot,"issue");
        let count=v.read(s.skipped,reason,0f64);
        return Ok(State{..s,skipped:d.overlay(s.skipped,[v.num(reason,count+1f64)])});
    }
    return place(c,s,event,rule,key,spot);
}
fn sequence(c:Setup)->Result<State,String> {
    // First order IDs, then stably sort ticks. Neither ledger insertion
    // order nor microphone choice changes the seeded performance.
    let events=ordered(c.clock.world.events).map(fn(x)=>x.value);
    let indices=rhythm.order(events.map(fn(x)=>v.value(x,"tick")));
    var state:State=State{clips:[],contacts:[],skipped:j.object([]),ids:[]};
    var error:String="";
    for i in indices {
        let event=events.at_or(i,j.null());
        for rule in c.bindings {
            if error=="" {
                let next=dispatch(c,state,event,rule);
                error=next.fold(fn(x)=>"",fn(e)=>e);
                for out in next.fold(fn(x)=>[x],fn(e)=>[]) {state=out;}
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(state);
}
fn project(c:Setup,s:State)->Result<Output,String> {
    let fields=[v.str("format","ink-studio/audio-editorial"),v.whole("version",1),v.str("id",v.key(c.kit)),
        d.member("picture",d.get(c.source,"picture")),d.member("world",d.get(c.source,"world")),
        v.num("sampleRate",v.read(c.source,"sampleRate",48000f64)),v.entries("clips",s.clips)];
    let optional=v.keep(c.source,["map"]).concat(v.keep(c.source,["sourceEdits"]));
    let value=data.clone(j.object(fields.concat(optional)))?;
    let report=j.object([v.str("kit",v.key(c.kit)),d.member("perspective",c.perspective),d.member("seed",c.seed),
        v.entries("contacts",s.contacts),d.member("skipped",s.skipped)]);
    return Ok(Output{value:value,report:report});
}
fn generate(source:j.Json)->Result<Output,String> {
    let config=setup(source)?;
    let state=sequence(config)?;
    return project(config,state);
}
pub fn plan(source:j.Json,assets:List<bank.Asset>)->Result<Output,String> {
    let result=generate(source)?;
    let verified=edit.inspect(result.value,assets)?;
    return Ok(result);
}
pub fn spotFoley(source:j.Json,assets:List<bank.Asset>)->Result<Output,String> {return plan(source,assets);}
