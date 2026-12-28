module Studio.StoryTriggers;

import "portsocial_story.ink" as story;
import "portsocial_facts.ink" as facts;
import "portauthor_paths.ink" as names;

// Typed input to the publication boundary in pu225-story-triggers.
// The host supplies scalar paths from the published event or completed
// query. A missing probe is distinct from one whose condition is false.
record Field {path:String,kind:String,text:String,number:f64,}
record Test {op:String,expected:Field,}
record Source {kind:String,system:String,tests:List<Test>,}
record Id {tick:u32,sequence:u32,}
record Event {id:Id,kind:String,system:String,fields:List<Field>,}
record Probe {field:String,values:List<Field>,}
record Rule {story:String,name:String,source:Source,field:String,count:u32,seconds:f64,}
record Gate {rule:Rule,window:u32,}
record Plan {gates:List<Gate>,}
record Progress {story:String,name:String,events:List<Id>,known:Bool,matching:Bool,since:u32,}
record Activation {story:String,name:String,tick:u32,}
record State {started:List<Activation>,progress:List<Progress>,}
record Evidence {kind:String,events:List<Id>,field:String,since:u32,ticks:u32,}
record Start {activation:Activation,evidence:Evidence,}
record Turn {state:State,starts:List<Start>,}

pub fn maxTick()->u32 {return 10000000;}
pub fn text(path:String,value:String)->Field {return Field{path:path,kind:"string",text:value,number:0f64};}
pub fn number(path:String,value:f64)->Field {return Field{path:path,kind:"number",text:"",number:value};}
pub fn equal(value:Field)->Test {return Test{op:"eq",expected:value};}
pub fn on(key:String,name:String,source:Source)->Rule {
    return Rule{story:key,name:name,source:source,field:"",count:1,seconds:0f64};
}
pub fn watch(key:String,name:String,field:String,tests:List<Test>,hold:f64)->Rule {
    return Rule{story:key,name:name,source:Source{kind:"",system:"",tests:tests},field:field,count:0,seconds:hold};
}
pub fn empty()->Plan {return Plan{gates:[]};}
pub fn contains(keys:List<String>,key:String)->Bool {
    var found:Bool=false;
    for value in keys {found=found || value==key;}
    return found;
}
fn byte(word:String,i:u32)->u32 {return string_byte_at(word,i).fold(fn(n)=>n,fn(unit)=>0);}
pub fn before(left:String,right:String)->Bool {
    let len=string_byte_len(left);
    let zero:u32=0;
    let i=repeat_until(len,zero,fn(j)=>j==len || byte(left,j)!=byte(right,j),fn(k)=>fn(j)=>j+1);
    return if i==len {len<string_byte_len(right)} else {byte(left,i)<byte(right,i)};
}
pub fn validName(name:String)->Bool {return names.storyName(name);}
pub fn validKey(key:String)->Bool {
    let n=string_byte_len(key);
    let slash=string_find(key,"/",0).fold(fn(i)=>i,fn(unit)=>n);
    if slash==n {return validName(key);}
    return string_slice(key,0,slash).fold(fn(v)=>validName(v),fn(unit)=>false) &&
        string_slice(key,slash+1,n).fold(fn(v)=>validName(v),fn(unit)=>false);
}
fn validLeaves(tests:List<Test>)->Bool {
    var ok:Bool=length(tests)<=128;
    for test in tests {
        let v=test.expected;
        let numeric=v.kind=="number" && is_finite(v.number);
        let scalar=numeric || v.kind=="string" || v.kind=="true" || v.kind=="false" || v.kind=="null";
        let op=test.op;
        ok=ok && (op=="exists" || ((op=="eq" || op=="ne") && scalar) ||
            (numeric && (op=="lt" || op=="lte" || op=="gt" || op=="gte")));
    }
    return ok;
}
// Combinators lower to postfix tests. Existing scalar lists remain
// implicit conjunctions and do not allocate a stack during matching.
pub fn group(op:String,parts:List<List<Test>>)->List<Test> {
    var tests:List<Test>=[];
    var ok:Bool=length(parts)>0 && length(parts)<=128 && (op=="all" || op=="any" || (op=="not" && length(parts)==1));
    for part in parts {
        ok=ok && length(part)>0;
        tests=tests.concat(part);
    }
    let count=choose(ok,length(parts),0);
    return tests.concat([Test{op:op,expected:Field{path:"",kind:"group",text:"",number:f64_from_u32(count)}}]);
}
pub fn oneOf(path:String,items:List<Field>)->List<Test> {
    if length(items)==0 {return [Test{op:"never",expected:text(path,"")}];}
    return group("any",items.map(fn(item)=>[equal(Field{..item,path:path})]));
}
fn arity(t:Test)->u32 {
    return u32_from_f64(t.expected.number).fold(fn(v)=>v,fn(unit)=>0);
}
fn validTests(tests:List<Test>)->Bool {
    if length(tests.filter(fn(t)=>t.expected.kind=="group" || t.op=="never"))==0 {return validLeaves(tests);}
    var stack:List<u32>=[];
    var ok:Bool=true;
    for t in tests {
        if t.expected.kind=="group" {
            let n=arity(t);
            ok=ok && n>0 && n<=128 && n<=length(stack) && f64_from_u32(n)==t.expected.number &&
                (t.op=="all" || t.op=="any" || (t.op=="not" && n==1));
            var depth:u32=1;
            for child in stack.take(n) {if depth<=child {depth=child+1;}}
            ok=ok && depth<=16;
            stack=[depth].concat(stack.drop(n));
        } else {
            ok=ok && (t.op=="never" || validLeaves([t]));
            stack=[1].concat(stack);
        }
    }
    return ok && length(stack)==1;
}
pub fn validSource(s:Source,systems:List<String>)->Bool {
    return facts.identifier(s.kind) && s.kind!="story-started" && s.kind!="event-action-scheduled" &&
        (s.system=="" || s.system=="world" || (facts.identifier(s.system) && contains(systems,s.system))) &&
        validTests(s.tests);
}
fn leaves(tests:List<Test>,values:List<Field>)->Bool {
    var ok:Bool=true;
    for test in tests {
        let expected=test.expected;
        var actual:Field=Field{path:"",kind:"",text:"",number:0f64};
        for value in values {if value.path==expected.path {actual=value;}}
        let numeric=actual.kind=="number" && expected.kind=="number";
        let same=actual.kind==expected.kind && (if numeric {actual.number==expected.number}
            else {actual.kind!="string" || actual.text==expected.text});
        ok=ok && story.predicate(test.op,numeric,actual.number,expected.number,same,actual.kind!="");
    }
    return ok;
}
pub fn condition(tests:List<Test>,values:List<Field>)->Bool {
    if length(tests)==0 {return true;}
    if tests.at_or(length(tests)-1,equal(text("",""))).expected.kind!="group" {
        return tests.at_or(0,equal(text("",""))).op!="never" && leaves(tests,values);
    }
    var stack:List<Bool>=[];
    for t in tests {
        if t.expected.kind=="group" {
            let n=arity(t);
            let hits=length(stack.take(n).filter(fn(hit)=>hit));
            let pass=if t.op=="not" {hits==0} else {choose(t.op=="all",hits==n,hits>0)};
            stack=[pass].concat(stack.drop(n));
        } else {stack=[t.op!="never" && leaves([t],values)].concat(stack);}
    }
    return stack==[true];
}
pub fn matches(source:Source,event:Event)->Bool {
    return story.eventMatch(source.kind==event.kind,source.system!="",source.system==event.system) &&
        condition(source.tests,event.fields);
}

// Snap values within four ulps of an integer before applying the
// inclusive event window (floor) or required continuous hold (ceil).
// KIT.world.storyTriggers.ticks
pub fn ticksWith(seconds:f64,dt:f64,rounding:fn(f64)->f64,message:String)->Result<u32,String> {
    let steps=story.steps(seconds,dt);
    let count=if steps.snapped {steps.nearest} else {rounding(steps.steps)};
    if !story.inRange(count,0f64,f64_from_u32(maxTick())) {return Err(message);}
    return Ok(u32_from_f64(count).fold(fn(n)=>n,fn(unit)=>0));
}
pub fn ticks(seconds:f64,dt:f64,up:Bool)->Result<u32,String> {
    if !is_finite(dt) || dt<=0f64 || !is_finite(seconds) || seconds<0f64 {return Err("Invalid story clock");}
    return ticksWith(seconds,dt,fn(n)=>choose(up,ceil(n),floor(n)),"Story trigger duration exceeds the world tick budget");
}
fn validRule(rule:Rule,systems:List<String>,fields:List<String>)->Bool {
    if !validKey(rule.story) || !validName(rule.name) {return false;}
    if rule.field!="" {
        return rule.count==0 && rule.field!="world/story-triggers" && contains(fields,rule.field) &&
            rule.source.kind=="" && rule.source.system=="" && validTests(rule.source.tests);
    }
    return validSource(rule.source,systems) && rule.count>=1 && rule.count<=128 &&
        ((rule.count==1 && rule.seconds==0f64) || (rule.count>1 && rule.seconds>0f64));
}
fn earlier(a:Rule,b:Rule)->Bool {
    return if a.story==b.story {before(a.name,b.name)} else {before(a.story,b.story)};
}
// KIT.world.storyTriggers.compile
pub fn compile(rules:List<Rule>,dt:f64,systems:List<String>,fields:List<String>)->Result<Plan,String> {
    if length(rules)>256 {return Err("World story trigger budget exceeds 256 rules");}
    var ordered:List<Gate>=[];
    var ok:Bool=true;
    for rule in rules {
        let size=ticks(rule.seconds,dt,rule.field!="").fold(fn(n)=>n,fn(issue)=>maxTick()+1);
        let window=choose(rule.field!="" && rule.seconds>0f64 && size==0,1,size);
        let dup=ordered.filter(fn(g)=>g.rule.name==rule.name && g.rule.story==rule.story);
        ok=ok && length(dup)==0 && size<=maxTick() && validRule(rule,systems,fields);
        let prior=ordered.filter(fn(g)=>earlier(g.rule,rule));
        ordered=prior.concat([Gate{rule:rule,window:window}]).concat(ordered.drop(length(prior)));
    }
    if !ok {return Err("Invalid story trigger");}
    return Ok(Plan{gates:ordered});
}
fn blank(rule:Rule)->Progress {
    return Progress{story:rule.story,name:rule.name,events:[],known:false,matching:false,since:0};
}
fn sample(rule:Rule,old:Progress,probes:List<Probe>,tick:u32)->Progress {
    var current:Progress=blank(rule);
    for probe in probes {
        if probe.field==rule.field {
            let yes=condition(rule.source.tests,probe.values);
            let since=if yes {choose(old.matching,old.since,tick)} else {0};
            current=Progress{..current,known:true,matching:yes,since:since};
        }
    }
    return current;
}
fn seed(rule:Rule,probes:List<Probe>)->Progress {
    if rule.field=="" {return blank(rule);}
    return sample(rule,blank(rule),probes,0);
}
pub fn initial(plan:Plan,probes:List<Probe>)->State {
    return State{started:[],progress:plan.gates.map(fn(g)=>seed(g.rule,probes))};
}
fn collect(g:Gate,old:Progress,events:List<Event>,tick:u32)->Progress {
    var ids:List<Id>=old.events.filter(fn(id)=>id.tick<=tick && tick-id.tick<=g.window);
    for e in events {
        if length(ids)<g.rule.count && matches(g.rule.source,e) {ids=ids.concat([e.id]);}
    }
    return Progress{..old,events:ids};
}
fn ready(g:Gate,old:Progress,now:Progress,tick:u32)->Bool {
    if g.rule.field=="" {return length(now.events)==g.rule.count;}
    if !now.matching {return false;}
    return if g.window>0 {tick-now.since>=g.window} else {old.known && !old.matching};
}
fn start(row:Progress,tick:u32)->Start {
    let state=row.matching;
    let evidence=Evidence{kind:choose(state,"state","event"),events:row.events,field:"",since:row.since,
        ticks:choose(state,tick-row.since,0)};
    return Start{activation:Activation{story:row.story,name:row.name,tick:tick},evidence:evidence};
}
pub fn advance(plan:Plan,old:State,events:List<Event>,tick:u32,probes:List<Probe>)->Turn {
    if tick==0 || tick>maxTick() {return Turn{state:old,starts:[]};}
    var starts:List<Start>=[];
    var begun:List<Activation>=old.started;
    var progress:List<Progress>=[];
    for g in plan.gates {
        let key=g.rule.story;
        if length(begun.filter(fn(a)=>a.story==key))==0 {
            let prior=old.progress.filter(fn(p)=>p.story==key && p.name==g.rule.name).at_or(0,blank(g.rule));
            let now=if g.rule.field=="" {collect(g,prior,events,tick)} else {sample(g.rule,prior,probes,tick)};
            if ready(g,prior,now,tick) {
                let s=start(now,tick);
                starts=starts.concat([Start{..s,evidence:Evidence{..s.evidence,field:g.rule.field}}]);
                begun=begun.concat([s.activation]);
                progress=progress.filter(fn(p)=>p.story!=key);
            } else {progress=progress.concat([now]);}
        }
    }
    return Turn{state:State{started:begun,progress:progress},starts:starts};
}
// A single event trigger needs only the set of already opened chapters.
// No empty progress windows need to be checkpointed for this case.
pub fn publication(plan:Plan,begun:List<String>,event:Event)->List<Start> {
    if event.id.tick==0 || event.id.tick>maxTick() {return [];}
    var starts:List<Start>=[];
    var seen:List<String>=begun;
    for g in plan.gates {
        let r=g.rule;
        if r.count==1 && !contains(seen,r.story) && matches(r.source,event) {
            starts=starts.concat([start(Progress{..blank(r),events:[event.id]},event.id.tick)]);
            seen=seen.concat([r.story]);
        }
    }
    return starts;
}
fn validId(id:Id,tick:u32)->Bool {
    return id.tick<=99999999 && id.sequence<=9999 && story.eventEvidence(f64_from_u32(id.tick),f64_from_u32(tick));
}
// KIT.world.storyTriggers.validEvidence
pub fn validEvidence(g:Gate,e:Evidence,tick:u32)->Bool {
    if g.rule.field!="" {
        return e.kind=="state" && e.field==g.rule.field && length(e.events)==0 &&
            story.stateEvidence(f64_from_u32(e.since),f64_from_u32(e.ticks),f64_from_u32(tick));
    }
    return e.kind=="event" && e.field=="" && e.since==0 && e.ticks==0 && length(e.events)==g.rule.count &&
        length(e.events.filter(fn(id)=>!validId(id,tick)))==0;
}
// Source receipts name a trigger within one story, not a global
// trigger id. Stories without a trigger table must omit the receipt.
record Receipt {trigger:String,evidence:Evidence,}
pub fn receipt(started:Start)->Receipt {
    return Receipt{trigger:started.activation.name,evidence:started.evidence};
}
pub fn validReceipt(plan:Plan,key:String,source:Option<Receipt>,tick:u32)->Bool {
    let rules=plan.gates.filter(fn(g)=>g.rule.story==key);
    return match source {
        None=>length(rules)==0,
        Some(row)=>length(rules.filter(fn(g)=>g.rule.name==row.trigger && validEvidence(g,row.evidence,tick)))==1,
    };
}
fn validateProgress(g:Gate,p:Progress,tick:u32)->Bool {
    if g.rule.field!="" {
        return length(p.events)==0 && (if p.matching {
            p.known && p.since<=tick && (g.window==0 || tick-p.since<g.window)
        } else {p.since==0});
    }
    var prior:Id=Id{tick:0,sequence:0};
    var ok:Bool=!p.known && !p.matching && p.since==0 && length(p.events)<g.rule.count;
    for id in p.events {
        ok=ok && validId(id,tick) && tick-id.tick<=g.window &&
            (id.tick>prior.tick || (id.tick==prior.tick && id.sequence>prior.sequence));
        prior=id;
    }
    return ok;
}
pub fn validate(plan:Plan,saved:State,tick:u32)->Bool {
    var open:List<String>=[];
    var valid:Bool=tick<=maxTick();
    for a in saved.started {
        let known=plan.gates.filter(fn(g)=>g.rule.story==a.story && g.rule.name==a.name);
        valid=valid && !contains(open,a.story) && length(known)==1 && a.tick>0 && a.tick<=tick;
        open=open.concat([a.story]);
    }
    var count:u32=0;
    for g in plan.gates {
        if !contains(open,g.rule.story) {
            let found=saved.progress.filter(fn(p)=>p.story==g.rule.story && p.name==g.rule.name);
            valid=valid && length(found)==1 && validateProgress(g,found.at_or(0,blank(g.rule)),tick);
            count=count+1;
        }
    }
    return valid && count==length(saved.progress);
}

// Embedded stories carry local IDs. Bind their gates once, before sorting,
// and keep the document metadata with the start emitted by advance.
record Story {id:String,kind:String,entry:String,rules:List<Rule>,}
record Document {id:String,stories:List<Story>,}
record Binding {key:String,document:String,story:String,storyKind:String,stage:String,}
record Registry {plan:Plan,bindings:List<Binding>,}
record RegisteredStart {info:Binding,start:Start,}
record RegisteredTurn {state:State,starts:List<RegisteredStart>,}
pub fn validObjectiveKey(key:String,name:String)->Bool {
    let size=string_byte_len(key);
    let slash=string_find(key,"/",0).fold(fn(i)=>i,fn(unit)=>size);
    return slash<size && facts.identifier(name) &&
        string_slice(key,0,slash).fold(fn(s)=>facts.identifier(s),fn(unit)=>false) &&
        string_slice(key,slash+1,size).fold(fn(s)=>facts.identifier(s),fn(unit)=>false);
}
pub fn keyOf(document:String,id:String)->String {return string_concat(string_concat(document,"/"),id);}
fn validStory(item:Story)->Bool {
    return validName(item.id) && validName(item.entry) && contains(["incident","arc","questlet"],item.kind) &&
        length(item.rules.filter(fn(r)=>r.story!="" && r.story!=item.id))==0;
}
fn assemble(bindings:List<Binding>,plan:Plan)->Option<Registry> {
    if length(plan.gates)==0 {return None;}
    return Some(Registry{plan:plan,bindings:bindings});
}
record Collection {bindings:List<Binding>,rules:List<Rule>,issue:String,}
fn appendDocument(old:Collection,doc:Document)->Collection {
    var entries:List<Binding>=old.bindings;
    var rules:List<Rule>=old.rules;
    var issue:String=old.issue;
    for item in doc.stories {
        let key=keyOf(doc.id,item.id);
        if issue=="" && (!validStory(item) || length(entries.filter(fn(b)=>b.key==key))>0) {issue="Invalid embedded story";}
        let info=Binding{key:key,document:doc.id,story:item.id,storyKind:item.kind,stage:item.entry};
        entries=entries.concat([info]);
        rules=rules.concat(item.rules.map(fn(r)=>Rule{..r,story:key}));
    }
    return Collection{bindings:entries,rules:rules,issue:issue};
}
pub fn register(documents:List<Document>,dt:f64,systems:List<String>,fields:List<String>)->Result<Option<Registry>,String> {
    if length(documents)>32 {return Err("Expected up to 32 embedded story documents");}
    var ids:List<String>=[];
    var all:Collection=Collection{bindings:[],rules:[],issue:""};
    for doc in documents {
        if all.issue=="" && contains(ids,doc.id) {all=Collection{..all,issue:string_concat("Duplicate story document ID ",doc.id)};}
        if all.issue=="" && (!validName(doc.id) || length(doc.stories)==0) {all=Collection{..all,issue:"Invalid story document"};}
        ids=ids.concat([doc.id]);
        if all.issue=="" {all=appendDocument(all,doc);}
    }
    if all.issue!="" {return Err(all.issue);}
    return compile(all.rules,dt,systems,fields).fold(fn(plan)=>Ok(assemble(all.bindings,plan)),fn(e)=>Err(e));
}
pub fn advanceRegistered(reg:Registry,old:State,events:List<Event>,tick:u32,probes:List<Probe>)->RegisteredTurn {
    let turn=advance(reg.plan,old,events,tick,probes);
    var starts:List<RegisteredStart>=[];
    for s in turn.starts {
        for info in reg.bindings {
            if info.key==s.activation.story {starts=starts.concat([RegisteredStart{info:info,start:s}]);}
        }
    }
    return RegisteredTurn{state:turn.state,starts:starts};
}
