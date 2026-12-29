module Studio.MediaGraphEditorial;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_rhythm.ink" as rhythm;
import "media_graph_records.ink" as v;
import "media_graph_spots.ink" as spots;
import "media_graph_takes.ink" as takes;
import "media_graph_assets.ink" as bank;
import "js_math.ink" as m;

// Compilation is atomic. Resolve every alternate and comp interval on
// its own source grid, then place the selected interval on the picture.
record Named {name:String,take:takes.Take,}
record Choices {state:takes.Cache,rows:List<Named>,}
record Range {from:f64,to:f64,fade:f64,curve:String,name:String,alt:takes.Take,}
record Fades {attack:f64,release:f64,curve:String,}
record Clip {
    raw:j.Json,report:j.Json,track:String,choice:takes.Take,ranges:List<Range>,fades:Fades,
    gain:f64,placed:Bool,pin:f64,from:f64,to:f64,cost:f64,
}
record Plan {id:String,sampleRate:u32,clock:spots.Clock,tracks:List<String>,clips:List<Clip>,}
record Piece {state:takes.Cache,clip:Clip,}
record Output {value:j.Json,}
fn choices(state:takes.Cache,raw:j.Json)->Result<Choices,String> {
    if !takes.table(raw,16) {return Err("Invalid alternate take table");}
    var current:takes.Cache=state;
    var out:Buffer<Named>=Buffer.empty();
    var error:String="";
    for pair in d.fields(raw) {
        if error=="" {
            let item=takes.build(current,pair.value);
            error=item.fold(fn(x)=>"",fn(e)=>e);
            for x in item.fold(fn(value)=>[value],fn(e)=>[]) {
                current=x.state;
                out=out.push(Named{name:pair.key,take:x.take});
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Choices{state:current,rows:out.freeze()});
}
fn pick(rows:List<Named>,name:String)->Result<takes.Take,String> {
    var found:Option<takes.Take>=None;
    for item in rows {
        if name==item.name {found=Some(item.take);}
    }
    return found.fold(fn(x)=>Ok(x),fn(u)=>Err("Choose an existing take for the clip"));
}
fn curve(row:j.Json)->String {return v.string(v.coalesce(row,"curve",j.text("linear")));}
fn fades(row:j.Json,count:f64)->Result<Fades,String> {
    let attack=v.orNumber(row,"inSamples",0f64);
    let release=v.orNumber(row,"outSamples",0f64);
    if !v.only(row,["inSamples","outSamples","curve"]) || !v.integer(attack,0f64,count) ||
        !v.integer(release,0f64,count-attack) || !v.inSet(curve(row),["linear","equal-power"]) {
        return Err("Clip fades must fit within the selected take");
    }
    return Ok(Fades{attack:attack,release:release,curve:curve(row)});
}
fn interval(row:j.Json,name:String,choice:takes.Take,rows:List<Named>)->Result<Range,String> {
    let other=d.text(row,"take");
    if !v.only(row,["take","fromOffset","toOffset","fadeSamples","curve"]) || !v.id(other) || other==name {
        return Err("Comp range needs an alternate take");
    }
    let alt=pick(rows,other)?;
    let from=v.value(row,"fromOffset");
    let to=v.value(row,"toOffset");
    let fade=v.read(row,"fadeSamples",0f64);
    if !v.integer(from,m.max(choice.first,alt.first),choice.last-1f64) || !v.integer(to,from+1f64,m.min(choice.last,alt.last)) ||
        !v.integer(fade,0f64,floor((to-from-1f64)/2f64)) || !v.inSet(curve(row),["linear","equal-power"]) {
        return Err("Comp range and fades must fit both takes");
    }
    return Ok(Range{from:from,to:to,fade:fade,curve:curve(row),name:other,alt:alt});
}
fn comp(raw:j.Json,name:String,choice:takes.Take,rows:List<Named>)->Result<List<Range>,String> {
    let list=v.items(raw);
    if !v.isArray(raw) || length(list)>128 {return Err("Invalid time-range comp");}
    var result:Buffer<Range>=Buffer.empty();
    var error:String="";
    var last:f64=choice.first;
    // Sort the tiny offset descriptors, never the associated PCM buffers.
    let entries=list.map(fn(row)=>interval(row,name,choice,rows));
    for item in entries {if error=="" {error=item.fold(fn(x)=>"",fn(e)=>e);}}
    if error!="" {return Err(error);}
    for i in rhythm.order(list.map(fn(x)=>v.value(x,"fromOffset"))) {
        let entry=entries.at_or(i,Err("Invalid time-range comp"));
        for r in entry.fold(fn(x)=>[x],fn(e)=>[]) {
            if r.from<last {error="Comp ranges may not overlap";}
            last=r.to;
            result=result.push(r);
        }
    }
    if error!="" {return Err(error);}
    return Ok(result.freeze());
}
fn describeRange(row:Range)->j.Json {
    return j.object([v.num("fromOffset",row.from),v.num("toOffset",row.to),v.num("fadeSamples",row.fade),
        v.str("curve",row.curve),v.str("take",row.name),v.str("asset",row.alt.asset),v.num("sourceSync",row.alt.pin)]);
}
fn track(raw:j.Json)->String {return v.string(v.coalesce(raw,"track",j.text("main")));}
fn validClip(raw:j.Json)->Bool {
    return v.only(raw,["id","track","spot","take","takes","comp","fades","gain","offsetSamples"]) && v.id(v.key(raw)) &&
        v.id(track(raw)) && v.id(d.text(raw,"take")) && v.range(v.orNumber(raw,"gain",1f64),0f64,4f64) &&
        v.integer(v.orNumber(raw,"offsetSamples",0f64),-1e9f64,1e9f64);
}
record Address {raw:j.Json,spot:j.Json,}
fn resolve(c:spots.Clock,rows:List<j.Json>)->Result<List<Address>,String> {
    var out:Buffer<Address>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let position=spots.spot(c,d.get(row,"spot"),v.orNumber(row,"offsetSamples",0f64));
            error=position.fold(fn(x)=>"",fn(e)=>e);
            for item in position.fold(fn(x)=>[x],fn(e)=>[]) {out=out.push(Address{raw:row,spot:item});}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
fn clip(state:takes.Cache,c:spots.Clock,raw:j.Json,spot:j.Json)->Result<Piece,String> {
    let options=choices(state,d.get(raw,"takes"))?;
    let name=d.text(raw,"take");
    let choice=pick(options.rows,name)?;
    let edges=fades(v.coalesce(raw,"fades",j.object([])),choice.last-choice.first)?;
    let ranges=comp(v.coalesce(raw,"comp",j.array([])),name,choice,options.rows)?;
    return Ok(placedClip(c,raw,options,choice,edges,ranges,spot));
}
fn placedClip(c:spots.Clock,raw:j.Json,options:Choices,choice:takes.Take,edges:Fades,ranges:List<Range>,spot:j.Json)->Piece {
    let name=d.text(raw,"take");
    let others=options.rows.filter(fn(x)=>x.name!=name).map(fn(x)=>j.text(x.name));
    let envelope=j.object([v.num("inSamples",edges.attack),v.num("outSamples",edges.release),v.str("curve",edges.curve)]);
    let base=j.object([v.str("id",v.key(raw)),v.str("track",track(raw)),v.str("take",name),d.member("source",choice.report),
        d.member("spot",spot),v.entries("alternates",others),d.member("fades",envelope),v.entries("comp",ranges.map(fn(x)=>describeRange(x)))]);
    let placed= !d.has(spot,"issue");
    let pin=v.read(spot,"sample",0f64);
    let start=pin+choice.first;
    let end=pin+choice.last;
    let from=if placed {m.max(0f64,start)} else {0f64};
    let to=if placed {m.min(c.cut.end,end)} else {0f64};
    let clipped=j.object([v.num("head",m.max(0f64,-start)),v.num("tail",m.max(0f64,end-c.cut.end))]);
    let report=if placed {d.overlay(base,[d.member("range",takes.range(from,to)),d.member("clipped",clipped)])} else {base};
    let cost=if placed {foldl(ranges,(to-from)*choice.cost,fn(r)=>fn(value)=>value+(r.to-r.from)*r.alt.cost)} else {0f64};
    let item=Clip{raw:raw,report:report,track:track(raw),choice:choice,ranges:ranges,fades:edges,
        gain:v.orNumber(raw,"gain",1f64),placed:placed,pin:pin,from:from,to:to,cost:cost};
    return Piece{state:options.state,clip:item};
}
record Input {rows:List<j.Json>,clock:spots.Clock,sources:takes.Cache,}
record Located {input:Input,addresses:List<Address>,}
fn input(session:j.Json,assets:List<bank.Asset>)->Result<Input,String> {
    let rows=v.rows(session,"clips");
    if !v.only(session,["format","version","id","sampleRate","picture","world","map","sourceEdits","clips","clockMap"]) ||
        d.text(session,"format")!="ink-studio/audio-editorial" || v.value(session,"version")!=1f64 || !v.id(v.key(session)) ||
        !v.integer(v.value(session,"sampleRate"),8000f64,96000f64) || !v.isArray(d.get(session,"clips")) || length(rows)>512 {
        return Err("Expected a bounded audio editorial session");
    }
    let clock=spots.compile(session)?;
    let sources=takes.cache(session,assets)?;
    if !foldl(rows,true,fn(row)=>fn(ok)=>ok && validClip(row)) || !v.distinct(rows.map(fn(row)=>v.key(row))) {
        return Err("Invalid or duplicate editorial clip");
    }
    return Ok(Input{rows:rows,clock:clock,sources:sources});
}
fn locate(source:Input)->Result<Located,String> {
    let addresses=resolve(source.clock,source.rows)?;
    return Ok(Located{input:source,addresses:addresses});
}
fn indexed(located:Located)->Result<Located,String> {
    let base=located.input;
    let sources=takes.indexMarkers(base.sources,base.rows)?;
    return Ok(Located{..located,input:Input{..base,sources:sources}});
}
pub fn compile(session:j.Json,assets:List<bank.Asset>)->Result<Plan,String> {
    // Run each validation pass at the same call depth, including when the
    // inspector is invoked by a session planner, revision or graph operation.
    let base=input(session,assets);
    let located=base.fold(fn(x)=>locate(x),fn(e)=>Err(e));
    let checked=located.fold(fn(x)=>indexed(x),fn(e)=>Err(e));
    return checked.fold(fn(x)=>assemble(session,x.addresses,x.input.clock,x.input.sources),fn(e)=>Err(e));
}
fn assemble(session:j.Json,rows:List<Address>,clock:spots.Clock,sources:takes.Cache)->Result<Plan,String> {
    var tracks:List<String>=[];
    var current:takes.Cache=sources;
    var clips:Buffer<Clip>=Buffer.empty();
    var error:String="";
    for row in rows {
        if error=="" {
            let result=clip(current,clock,row.raw,row.spot);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            for item in result.fold(fn(x)=>[x],fn(e)=>[]) {
                current=item.state;
                clips=clips.push(item.clip);
                if !v.inSet(item.clip.track,tracks) {tracks=tracks.concat([item.clip.track]);}
                if length(tracks)>48 {error="Editorial exceeds its track budget";}
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(Plan{id:v.key(session),sampleRate:v.index(session,"sampleRate"),clock:clock,tracks:tracks,clips:clips.freeze()});
}
pub fn describe(plan:Plan)->j.Json {
    return j.object([v.str("id",plan.id),v.whole("sampleRate",plan.sampleRate),v.num("pictureFrames",plan.clock.cut.frames),
        v.num("frames",plan.clock.cut.end),v.entries("clips",plan.clips.map(fn(row)=>row.report))]);
}
pub fn inspect(session:j.Json,assets:List<bank.Asset>)->Result<j.Json,String> {
    let plan=compile(session,assets)?;
    return Ok(describe(plan));
}
pub fn inspectEditorial(source:j.Json,assets:List<bank.Asset>)->Result<Output,String> {
    let value=inspect(source,assets)?;
    return Ok(Output{value:value});
}
