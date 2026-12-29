module Studio.MediaGraphPattern;
import "std:json" as j;
import "portauthor_document.ink" as d;
import "portmedia_rhythm.ink" as rhythm;
import "animation_timecode.ink" as tc;
import "animation_events.ink" as text;
import "media_graph_records.ink" as v;
import "media_graph_pads.ink" as pads;
import "media_graph_time.ink" as time;

record Condition {every:u32,phase:u32,chance:f64,fill:u32,}
record Ramp {low:f64,high:f64,}
record Roll {count:u32,spacing:tc.Ratio,velocity:Ramp,tune:Ramp,}
record Step {
    id:String,trigger:j.Json,local:List<tc.Ratio>,lag:tc.Ratio,gate:Option<tc.Ratio>,
    when:Condition,roll:Roll,
}
record Fill {id:String,first:tc.Ratio,last:tc.Ratio,replace:Bool,steps:List<Step>,}
record Source {id:String,seed:f64,cycles:u32,origin:tc.Ratio,span:tc.Ratio,main:List<Step>,fills:List<Fill>,}
record Program {value:j.Json,events:List<j.Json>,report:j.Json,}
record Output {value:j.Json,events:List<j.Json>,options:j.Json,report:j.Json,}

fn zero()->tc.Ratio {return time.number(0f64);}
fn condition(raw:j.Json)->Result<Condition,String> {
    if !v.only(raw,["every","phase","chance","fill"]) {return Err("Invalid pad condition");}
    let every=v.read(raw,"every",1f64);
    let phase=v.read(raw,"phase",0f64);
    let chance=v.read(raw,"chance",1f64);
    let fill=d.get(raw,"fill");
    if !v.integer(every,1f64,512f64) || !v.integer(phase,0f64,every-1f64) || !v.range(chance,0f64,1f64) ||
        (d.has(raw,"fill") && !v.boolean(fill)) {return Err("Invalid pad cycle, chance or fill condition");}
    return Ok(Condition{every:v.natural(every),phase:v.natural(phase),chance:chance,
        fill:if !d.has(raw,"fill") {0} else {choose(fill==j.boolean(true),2,1)}});
}
fn ramp(row:j.Json,key:String,fallback:f64,low:f64,high:f64)->Result<Ramp,String> {
    if !d.has(row,key) {return Ok(Ramp{low:fallback,high:fallback});}
    let pair=v.rows(row,key);
    let a=d.number(pair.at_or(0,j.null()));
    let b=d.number(pair.at_or(1,j.null()));
    if length(pair)!=2 || !v.range(a,low,high) || !v.range(b,low,high) {
        return Err("Invalid pad roll subdivision or ramp");
    }
    return Ok(Ramp{low:a,high:b});
}
fn roll(raw:j.Json)->Result<Roll,String> {
    if !v.only(raw,["count","spacing","velocity","tune"]) {return Err("Invalid pad roll");}
    let count=v.read(raw,"count",1f64);
    if !v.integer(count,1f64,32f64) {return Err("Invalid pad roll subdivision or ramp");}
    let spacing=pads.rational(v.field(raw,"spacing",j.number("0.125")),0f64,16f64,"roll spacing")?;
    let velocity=ramp(raw,"velocity",1f64,0f64,2f64)?;
    let tune=ramp(raw,"tune",0f64,-4800f64,4800f64)?;
    if tc.compare(spacing,zero())<=0f64 {return Err("Roll spacing must be positive");}
    return Ok(Roll{count:v.natural(count),spacing:spacing,velocity:velocity,tune:tune});
}
fn gate(raw:j.Json,play:j.Json)->Result<Option<tc.Ratio>,String> {
    if !d.has(raw,"gate") && !d.has(play,"gate") {return Ok(None);}
    let beats=pads.rational(v.field(raw,"gate",j.number("0")),0f64,64f64,"gate in beats")?;
    if tc.compare(beats,zero())<=0f64 {return Err("A pattern gate must cover a positive beat range");}
    return Ok(Some(beats));
}
fn positions(at:tc.Ratio,repeat:Roll)->List<tc.Ratio> {
    var local:Buffer<tc.Ratio>=Buffer.empty();
    var i:u32=0;
    while i<repeat.count limit 32 {
        let delay=tc.mul(repeat.spacing,time.number(f64_from_u32(i)));
        local=local.push(tc.add(at,delay));
        i=i+1;
    }
    return local.freeze();
}
fn step(raw:j.Json,first:tc.Ratio,last:tc.Ratio)->Result<Step,String> {
    let names=["id","beat","gate","offset","when","roll"];
    if !v.only(raw,names.concat(pads.triggerFields())) || !v.id(v.key(raw)) || string_byte_len(v.key(raw))>32 {
        return Err("A pattern step needs a short ID and a beat");
    }
    let trigger=v.omit(raw,names);
    let repeat=roll(v.field(raw,"roll",j.object([])))?;
    let play=pads.trigger(trigger)?;
    let at=pads.rational(d.get(raw,"beat"),0f64,64f64,"step beat")?;
    let lag=pads.rational(v.field(raw,"offset",j.number("0")),-0.25f64,0.25f64,"step offset")?;
    let duration=gate(raw,play)?;
    let locals=positions(at,repeat);
    if tc.compare(at,first)<0f64 || tc.compare(locals.at_or(repeat.count-1,at),last)>=0f64 {
        return Err("Pad step or roll exceeds its pattern or fill window");
    }
    let when=condition(v.field(raw,"when",j.object([])))?;
    return Ok(Step{id:v.key(raw),trigger:trigger,local:locals,lag:lag,gate:duration,when:when,roll:repeat});
}
fn steps(raw:j.Json,first:tc.Ratio,last:tc.Ratio)->Result<List<Step>,String> {
    if !v.isArray(raw) || length(v.items(raw))>1024 {return Err("Invalid pad step list");}
    var out:Buffer<Step>=Buffer.empty();
    var error:String="";
    for row in v.items(raw) {
        if error=="" {
            let result=step(row,first,last);
            error=result.fold(fn(x)=>"",fn(e)=>e);
            for value in result.fold(fn(x)=>[x],fn(e)=>[]) {out=out.push(value);}
        }
    }
    if error!="" {return Err(error);}
    return Ok(out.freeze());
}
fn window(raw:j.Json,span:tc.Ratio)->Result<Fill,String> {
    let mode=if d.get(raw,"mode")==j.null() {"replace"} else {d.text(raw,"mode")};
    if !v.only(raw,["id","from","to","mode","steps"]) || !v.id(v.key(raw)) || !v.inSet(mode,["replace","add"]) {
        return Err("Invalid pad fill");
    }
    let first=pads.rational(d.get(raw,"from"),0f64,64f64,"fill start")?;
    let last=pads.rational(d.get(raw,"to"),0f64,64f64,"fill end")?;
    if tc.compare(first,last)>=0f64 || tc.compare(last,span)>0f64 {return Err("Fill window must be inside the pattern");}
    return Ok(Fill{id:v.key(raw),first:first,last:last,replace:mode=="replace",steps:[]});
}
fn readFills(raw:j.Json,span:tc.Ratio)->Result<List<Fill>,String> {
    if (raw!=j.null() && !v.isArray(raw)) || length(v.items(raw))>64 {return Err("Invalid pad fill list");}
    var values:Buffer<Fill>=Buffer.empty();
    var error:String="";
    for row in v.items(raw) {
        if error=="" {
            let range=window(row,span);
            error=range.fold(fn(x)=>"",fn(e)=>e);
            let header=range.fold(fn(x)=>x,fn(e)=>Fill{id:"",first:span,last:span,replace:false,steps:[]});
            if error=="" {
                let result=steps(d.get(row,"steps"),header.first,header.last);
                error=result.fold(fn(x)=>"",fn(e)=>e);
                values=values.push(Fill{..header,steps:result.fold(fn(x)=>x,fn(e)=>[])});
            }
        }
    }
    if error!="" {return Err(error);}
    return Ok(values.freeze());
}
fn header(source:j.Json,settings:j.Json)->Result<Source,String> {
    if !v.only(source,["id","length","seed","steps","fills"]) || !v.id(v.key(source)) ||
        !v.only(settings,["cycles","startBeat","seed","fills","render"]) {return Err("Invalid pad pattern or run settings");}
    let count=v.read(settings,"cycles",1f64);
    let seed=v.read(settings,"seed",if d.get(source,"seed")==j.null() {0f64} else {v.value(source,"seed")});
    if !v.integer(count,1f64,512f64) || !v.integer(seed,-2147483648f64,2147483647f64) {
        return Err("Invalid pad cycle count or seed");
    }
    let span=pads.rational(d.get(source,"length"),0f64,64f64,"pattern length")?;
    let origin=pads.rational(v.field(settings,"startBeat",j.number("0")),0f64,32768f64,"pattern start beat")?;
    if tc.compare(span,zero())<=0f64 {return Err("Pattern length must be positive");}
    return Ok(Source{id:v.key(source),seed:seed,cycles:v.natural(count),origin:origin,span:span,main:[],fills:[]});
}
fn prepare(source:j.Json,settings:j.Json)->Result<Source,String> {
    let spec=header(source,settings)?;
    let main=steps(d.get(source,"steps"),zero(),spec.span)?;
    let fills=readFills(d.get(source,"fills"),spec.span)?;
    let names=foldl(fills,main.map(fn(x)=>x.id),fn(f)=>fn(ids)=>ids.concat(f.steps.map(fn(x)=>x.id)));
    if !v.distinct(fills.map(fn(x)=>x.id)) || !v.distinct(names) {return Err("Pad IDs must be unique");}
    return Ok(Source{..spec,main:main,fills:fills});
}
fn placements(s:Source,raw:j.Json)->Result<List<u32>,String> {
    if !v.isArray(raw) || length(v.items(raw))>s.cycles {return Err("Invalid fill placement list");}
    var placed:Buffer<u32>=buffer_fill(s.cycles,0);
    var valid:Bool=true;
    for row in v.items(raw) {
        let cycle=v.index(row,"cycle");
        let fill=foldl(s.fills.map_indexed(fn(i)=>fn(f)=>choose(f.id==v.key(row),i+1,0)),v.natural(0f64),fn(i)=>fn(n)=>i+n);
        valid=valid && v.only(row,["cycle","id"]) && v.integer(v.value(row,"cycle"),0f64,f64_from_u32(s.cycles-1)) &&
            fill!=0 && placed.at_or(cycle,0)==0;
        if valid {placed=placed.set(cycle,fill);}
    }
    if !valid {return Err("Choose one known fill per pattern cycle");}
    return Ok(placed.freeze());
}

// A step's random draw hashes the JSON array [seed,pattern,cycle,step].
// IDs are restricted to ASCII letters, digits, hyphens and underscores,
// so the hash can be split immediately before the final quoted ID.
fn units(s:String)->List<f64> {
    return buffer_fill(string_byte_len(s),0).freeze().map_indexed(fn(i)=>fn(z)=>f64_from_u32(text.byte(s,i)));
}
fn token(n:u32)->String {return v.token(f64_from_u32(n));}
fn cycles(s:Source,placed:List<u32>)->List<rhythm.Cycle> {
    let start=[91f64].concat(units(v.token(s.seed))).concat([44f64,34f64]).concat(units(s.id)).concat([34f64,44f64]);
    return placed.map_indexed(fn(i)=>fn(fill)=>rhythm.Cycle{index:i,fill:fill,prefix:start.concat(units(token(i))).concat([44f64])});
}
// The rhythm kernel compares integer ranks. An upper bound in the sorted
// list of rational fill edges preserves equality at both half-open ends.
fn rank(point:tc.Ratio,edges:List<tc.Ratio>)->u32 {
    var lo:u32=0;
    var hi:u32=length(edges);
    while lo<hi limit 8 {
        let mid=quot_or(lo+hi,2,0);
        if tc.compare(point,edges.at_or(mid,point))>=0f64 {lo=mid+1;} else {hi=mid;}
    }
    return lo;
}
fn decision(row:Step,i:u32,edges:List<tc.Ratio>)->rhythm.Step {
    let repeat=row.roll;
    let when=row.when;
    return rhythm.Step{index:i,suffix:[34f64].concat(units(row.id)).concat([34f64,93f64]),
        every:when.every,phase:when.phase,chance:when.chance,fill:when.fill,
        ranks:row.local.map(fn(point)=>rank(point,edges)),velocity:v.read(row.trigger,"velocity",0.8f64),
        tune:v.read(d.get(row.trigger,"play"),"tune",0f64),v0:repeat.velocity.low,v1:repeat.velocity.high,
        t0:repeat.tune.low,t1:repeat.tune.high};
}
fn decide(s:Source,placed:List<u32>)->Result<List<rhythm.Hit>,String> {
    let empty:List<tc.Ratio>=[];
    let points=foldl(s.fills,empty,fn(f)=>fn(items)=>items.concat([f.first,f.last]));
    let edges=time.order(points).map(fn(i)=>points.at_or(i,s.span));
    let defaults=rhythm.Fill{replace:false,first:0,last:0,steps:[]};
    let ranges=s.fills.map(fn(f)=>rhythm.Fill{replace:f.replace,first:rank(f.first,edges),last:rank(f.last,edges),
        steps:f.steps.map_indexed(fn(i)=>fn(row)=>decision(row,i,[]))});
    let main=s.main.map_indexed(fn(i)=>fn(row)=>decision(row,i,edges));
    let result=rhythm.program(main,[defaults].concat(ranges),cycles(s,placed));
    if result.issue==1 {return Err("Pad program exceeds its decision budget");}
    if result.issue==2 {return Err("Pad program exceeds its event budget");}
    return Ok(result.hits);
}
fn encode(x:tc.Ratio)->Result<j.Json,String> {
    let n=time.scalar(x.n);
    let q=time.scalar(x.d);
    if !tc.safe_index(n) || !tc.safe_index(q) {return Err("Exact timecode exceeds the safe integer range");}
    return Ok(if q==1f64 {v.number(n)} else {j.object([v.num("numerator",n),v.num("denominator",q)])});
}
fn address(beat:tc.Ratio,lag:tc.Ratio)->Result<j.Json,String> {
    let value=encode(beat)?;
    let base=[d.member("beat",value)];
    if tc.compare(lag,zero())==0f64 {return Ok(j.object(base));}
    let offset=encode(lag)?;
    return Ok(j.object(base.concat([d.member("offset",offset)])));
}
fn play(step:Step,hit:rhythm.Hit)->j.Json {
    let original=d.get(step.trigger,"play");
    let tuned=if hit.tune==100000f64 {original} else {d.overlay(original,[v.num("tune",hit.tune)])};
    return if step.gate==None {tuned} else {d.overlay(tuned,[v.flag("gate",true)])};
}
fn uid(id:String,hit:rhythm.Hit)->String {
    let prefix=string_concat("p",string_concat(token(hit.cycle),"-"));
    return string_concat(prefix,string_concat(id,string_concat("-",token(hit.sub))));
}
record Emission {event:j.Json,trace:j.Json,}
fn emit(row:Step,hit:rhythm.Hit,base:tc.Ratio,fill:String)->Result<Emission,String> {
    let beat=tc.add(base,row.local.at_or(hit.sub,zero()));
    let start=address(beat,row.lag)?;
    let id=uid(row.id,hit);
    let original=j.object([v.str("id",id)].concat(d.fields(row.trigger)).concat([d.member("time",start)]));
    let ramped=if hit.velocity<0f64 {original} else {d.overlay(original,[v.num("velocity",hit.velocity)])};
    let controls=play(row,hit);
    let event=if length(d.fields(controls))==0 {ramped} else {d.overlay(ramped,[d.member("play",controls)])};
    let fields=[v.str("id",id),v.whole("cycle",hit.cycle),v.str("step",row.id),v.whole("sub",hit.sub)];
    let trace=j.object(if hit.fill==0 {fields} else {fields.concat([v.str("fill",fill)])});
    if row.gate==None {return Ok(Emission{event:event,trace:trace});}
    let until=address(tc.add(beat,row.gate.fold(fn(x)=>x,fn(u)=>zero())),row.lag)?;
    return Ok(Emission{event:d.overlay(event,[d.member("until",until)]),trace:trace});
}
record Group {id:String,steps:List<Option<Step>>,}
fn group(id:String,rows:List<Step>)->Group {
    return Group{id:id,steps:rows.map(fn(row)=>Some(row))};
}
fn hitEvent(groups:List<Group>,hit:rhythm.Hit,base:tc.Ratio)->Result<Emission,String> {
    let selected=groups.at_or(hit.fill,Group{id:"",steps:[]});
    return selected.steps.at_or(hit.step,None).fold(fn(x)=>emit(x,hit,base,selected.id),fn(u)=>Err("Invalid pad step"));
}
fn render(s:Source,hits:List<rhythm.Hit>,options:j.Json)->Result<Program,String> {
    var index:Buffer<Group>=Buffer.empty();
    index=index.push(group("",s.main));
    for f in s.fills {index=index.push(group(f.id,f.steps));}
    let groups=index.freeze();
    var events:Buffer<j.Json>=Buffer.empty();
    var report:Buffer<j.Json>=Buffer.empty();
    var cycle:u32=0;
    var base:tc.Ratio=s.origin;
    var error:String="";
    for hit in hits {
        if error=="" {
            if hit.cycle!=cycle {
                cycle=hit.cycle;
                base=tc.add(s.origin,tc.mul(s.span,time.number(f64_from_u32(cycle))));
            }
            let pair=hitEvent(groups,hit,base);
            error=pair.fold(fn(x)=>"",fn(e)=>e);
            events=events.push(pair.fold(fn(x)=>x.event,fn(e)=>j.null()));
            report=report.push(pair.fold(fn(x)=>x.trace,fn(e)=>j.null()));
        }
    }
    if error!="" {return Err(error);}
    return publish(s,events.freeze(),report.freeze(),options);
}
fn publish(s:Source,events:List<j.Json>,trace:List<j.Json>,options:j.Json)->Result<Program,String> {
    let take=pads.performance(events,options)?;
    let sorted=take.order.map(fn(i)=>trace.at_or(i,j.null()));
    let info=j.object([v.str("id",s.id),v.num("seed",s.seed),v.whole("cycles",s.cycles),v.entries("events",sorted)]);
    return Ok(Program{value:pads.document(take.events,options),events:take.events,report:info});
}
pub fn perform(source:j.Json,settings:j.Json)->Result<Program,String> {
    let s=prepare(source,settings)?;
    let placed=placements(s,v.field(settings,"fills",j.array([])))?;
    let hits=decide(s,placed)?;
    return render(s,hits,v.field(settings,"render",j.object([])));
}
pub fn programPads(source:j.Json,options:j.Json)->Result<Output,String> {
    let run=perform(source,options)?;
    return Ok(Output{value:run.value,events:run.events,options:d.get(run.value,"options"),report:run.report});
}
