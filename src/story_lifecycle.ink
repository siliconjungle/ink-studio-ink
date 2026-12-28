module Studio.StoryLifecycle;

import "story_triggers.ink" as triggers;
import "portsocial_story.ink" as stages;

// Autonomous questlets from pu226-story-lifecycle and pu227-story-stages.
// Each branch has its own optional, event-backed objective and requires
// that objective. Multiple objectives can resolve in the same batch.
record Branch {at:String,name:String,source:triggers.Source,stage:String,outcome:String,}
record Definition {story:String,entry:String,stages:List<String>,outcomes:List<String>,branches:List<Branch>,}
record Plan {stories:List<Definition>,}
record Position {story:String,at:String,outcome:String,}
record Goal {name:String,event:triggers.Event,}
record Change {
    prior:Position,next:Position,tick:u32,reason:String,branch:String,completed:List<Goal>,skipped:List<String>,
}
record Route {visit:u32,remove:u32,dropped:u32,}

pub fn empty()->Plan {return Plan{stories:[]};}
pub fn initial(key:String)->Position {return Position{story:key,at:"",outcome:""};}
fn unique(keys:List<String>)->Bool {
    var seen:List<String>=[];
    var ok:Bool=length(keys)>0;
    for key in keys {
        ok=ok && triggers.validName(key) && !triggers.contains(seen,key);
        seen=seen.concat([key]);
    }
    return ok;
}
fn validBranch(d:Definition,b:Branch,systems:List<String>)->Bool {
    if !triggers.validName(b.name) || !triggers.validSource(b.source,systems) {return false;}
    if b.outcome=="" {return triggers.contains(d.stages,b.stage);}
    return b.stage=="" && triggers.contains(d.outcomes,b.outcome);
}
fn ordered(d:Definition,systems:List<String>)->List<Branch> {
    var result:List<Branch>=[];
    var ok:Bool=true;
    for stage in d.stages {
        var choices:List<Branch>=[];
        for b in d.branches {
            if b.at==stage {
                ok=ok && validBranch(d,b,systems) && length(choices.filter(fn(row)=>row.name==b.name))==0;
                let prior=choices.filter(fn(row)=>triggers.before(row.name,b.name));
                choices=prior.concat([b]).concat(choices.drop(length(prior)));
            }
        }
        ok=ok && length(choices)>0;
        result=result.concat(choices);
    }
    if !ok || length(result)!=length(d.branches) {return [];}
    return result;
}
// KIT.world.storyLifecycle.compile
pub fn compile(definitions:List<Definition>,systems:List<String>)->Result<Plan,String> {
    if length(definitions)>256 {return Err("World story lifecycle budget exceeds 256 definitions");}
    var entries:List<Definition>=[];
    var ok:Bool=true;
    var count:u32=0;
    for d in definitions {
        count=count+length(d.branches);
        ok=ok && count<=256 && triggers.validKey(d.story) && length(entries.filter(fn(v)=>v.story==d.story))==0 &&
            unique(d.stages) && unique(d.outcomes) && triggers.contains(d.stages,d.entry);
        if ok {
            let rows=ordered(d,systems);
            ok=length(rows)>0;
            let prior=entries.filter(fn(v)=>triggers.before(v.story,d.story));
            entries=prior.concat([Definition{..d,branches:rows}]).concat(entries.drop(length(prior)));
        }
    }
    if count>256 {return Err("World story objective evidence budget exceeds 256 rules");}
    if !ok {return Err("Invalid autonomous story graph");}
    return Ok(Plan{stories:entries});
}
pub fn position(current:List<Position>,key:String)->Position {
    var found:Position=initial(key);
    for row in current {if row.story==key {found=row;}}
    return found;
}
pub fn retained(plan:Plan,current:Position)->Bool {
    var ok:Bool=false;
    for d in plan.stories {
        if d.story==current.story {
            for b in d.branches {
                ok=ok || (b.at==current.at && (current.outcome=="" || b.outcome==current.outcome));
            }
        }
    }
    return ok;
}
pub fn activate(d:Definition,tick:u32)->Change {
    let next=Position{story:d.story,at:d.entry,outcome:""};
    return Change{prior:initial(d.story),next:next,tick:tick,reason:"automatic-activation",branch:"",completed:[],skipped:[]};
}
fn eventObjective(b:Branch,events:List<triggers.Event>)->List<Goal> {
    var found:List<Goal>=[];
    for e in events {
        if length(found)==0 && triggers.matches(b.source,e) {found=[Goal{name:b.name,event:e}];}
    }
    return found;
}
// Capture every resolved objective and every omission, even when an
// earlier eligible branch wins. Each rule keeps its first matching event.
pub fn chooseBranch(d:Definition,current:Position,events:List<triggers.Event>,tick:u32)->List<Change> {
    if current.outcome!="" || current.at=="" || d.story!=current.story {return [];}
    var selected:String="";
    var next:Position=current;
    var completed:List<Goal>=[];
    var skipped:List<String>=[];
    for b in d.branches {
        if b.at==current.at {
            let found=eventObjective(b,events);
            if length(found)==0 {skipped=skipped.concat([b.name]);}
            else {
                completed=completed.concat(found);
                if selected=="" {
                    selected=b.name;
                    next=Position{..current,at:choose(b.stage=="",current.at,b.stage),outcome:b.outcome};
                }
            }
        }
    }
    if selected=="" {return [];}
    return [Change{prior:current,next:next,tick:tick,reason:"automatic-branch-ready",branch:selected,
        completed:completed,skipped:skipped}];
}
// Activation is a distinct pass. A publication can resume an existing
// chapter or enter a new one, but a new stage cannot use its own cause.
pub fn advance(plan:Plan,current:List<Position>,starts:List<triggers.Start>,events:List<triggers.Event>,tick:u32)->List<Change> {
    if tick==0 || tick>triggers.maxTick() {return [];}
    var opened:List<Change>=[];
    var moved:List<Change>=[];
    for d in plan.stories {
        let prior=position(current,d.story);
        if prior.at=="" {
            let found=starts.filter(fn(s)=>s.activation.story==d.story && s.activation.tick==tick);
            if length(found)>0 {opened=opened.concat([activate(d,tick)]);}
        } else {moved=moved.concat(chooseBranch(d,prior,events,tick));}
    }
    return opened.concat(moved);
}
pub fn route(size:u32,dropped:u32)->Route {
    let r=stages.advanceRoute(f64_from_u32(size+dropped),f64_from_u32(dropped),f64_from_u32(size+1),64f64);
    return Route{visit:u32_from_f64(r.visit).fold(fn(n)=>n,fn(unit)=>0),
        remove:u32_from_f64(r.overflow).fold(fn(n)=>n,fn(unit)=>0),
        dropped:u32_from_f64(r.dropped).fold(fn(n)=>n,fn(unit)=>0)};
}
pub fn validRoute(size:u32,dropped:u32)->Bool {
    return size<=64 && (dropped==0 || size==64);
}

// Slate Crossing's storylets publish one world event per story tick.
// Keep closed visits separate from lifecycle activation. Returning to
// the same named stage still starts a fresh visit with no old evidence.
record Book {chapters:Plan,gates:triggers.Plan,}
record Visit {number:u32,enteredAt:u32,change:Change,}
record Chapter {
    source:triggers.Start,current:Position,enteredAt:u32,visit:u32,history:List<Visit>,dropped:u32,
}
record Journal {tick:u32,rows:List<Chapter>,}
record Publication {state:Journal,changes:List<Change>,}
pub fn journal()->Journal {return Journal{tick:0,rows:[]};}
fn bind(chapters:Plan,gates:triggers.Plan)->Result<Book,String> {
    let keys=chapters.stories.map(fn(d)=>d.story);
    var ok:Bool=true;
    for g in gates.gates {
        ok=ok && g.rule.count==1 && g.rule.field=="" && triggers.contains(keys,g.rule.story);
    }
    for key in keys {
        ok=ok && length(gates.gates.filter(fn(g)=>g.rule.story==key))>0;
    }
    if !ok {return Err("Expected single-event story starts");}
    return Ok(Book{chapters:chapters,gates:gates});
}
pub fn compileBook(definitions:List<Definition>,rules:List<triggers.Rule>,systems:List<String>)->Result<Book,String> {
    return compile(definitions,systems).fold(fn(plan)=>triggers.compile(rules,1f64,systems,[]).fold(
        fn(gates)=>bind(plan,gates),fn(e)=>Err(e)),fn(e)=>Err(e));
}
fn closeVisit(row:Chapter,c:Change)->Chapter {
    let roll=route(length(row.history),row.dropped);
    let closed=Visit{number:row.visit,enteredAt:row.enteredAt,change:c};
    let ended=c.next.outcome!="";
    return Chapter{..row,current:c.next,enteredAt:choose(ended,0,c.tick),visit:choose(ended,0,roll.visit+1),
        history:row.history.drop(roll.remove).concat([closed]),dropped:roll.dropped};
}
fn applyChanges(rows:List<Chapter>,starts:List<triggers.Start>,changes:List<Change>)->List<Chapter> {
    var result:List<Chapter>=rows;
    for c in changes {
        if c.prior.at=="" {
            for s in starts {
                if s.activation.story==c.next.story {
                    let entry=Chapter{source:s,current:c.next,enteredAt:c.tick,visit:1,history:[],dropped:0};
                    result=result.concat([entry]);
                }
            }
        } else {
            result=result.map(fn(row)=>if row.current.story==c.next.story {closeVisit(row,c)} else {row});
        }
    }
    return result;
}
pub fn publish(book:Book,prior:Journal,event:triggers.Event)->Publication {
    if prior.tick>=triggers.maxTick() {return Publication{state:prior,changes:[]};}
    let tick=prior.tick+1;
    let item=triggers.Event{..event,id:triggers.Id{tick:tick,sequence:1}};
    let positions=prior.rows.map(fn(row)=>row.current);
    let starts=triggers.publication(book.gates,positions.map(fn(p)=>p.story),item);
    let changes=advance(book.chapters,positions,starts,[item],tick);
    let rows=applyChanges(prior.rows,starts,changes);
    return Publication{state:Journal{tick:tick,rows:rows},changes:changes};
}
fn validVisit(d:Definition,v:Visit,tick:u32)->Bool {
    let c=v.change;
    if c.tick>tick || c.tick<=v.enteredAt || length(c.completed)==0 {return false;}
    let events=c.completed.map(fn(goal)=>goal.event);
    let matching=events.filter(fn(e)=>e.id.tick==c.tick && e.id.sequence==1);
    // Recheck the original nested predicates, target, omissions and
    // winning branch from that single publication, not just its name.
    return length(matching)==length(events) && chooseBranch(d,c.prior,events.take(1),c.tick)==[c];
}
fn validChapter(d:Definition,gates:triggers.Plan,row:Chapter,tick:u32)->Bool {
    let a=row.source.activation;
    if a.story!=d.story || a.tick==0 || a.tick>tick || row.dropped>tick ||
        !validRoute(length(row.history),row.dropped) || !triggers.validReceipt(gates,d.story,Some(triggers.receipt(row.source)),a.tick) ||
        row.source.evidence.events!=[triggers.Id{tick:a.tick,sequence:1}] {return false;}
    var expected:Position=activate(d,a.tick).next;
    var entered:u32=a.tick;
    var index:u32=row.dropped;
    var ok:Bool=true;
    for v in row.history {
        if row.dropped>0 && index==row.dropped {
            ok=ok && v.enteredAt>=a.tick+row.dropped;
            entered=v.enteredAt;
            expected=v.change.prior;
        }
        index=index+1;
        ok=ok && v.number==index && v.enteredAt==entered && v.change.prior==expected && validVisit(d,v,tick);
        expected=v.change.next;
        entered=v.change.tick;
    }
    let ended=expected.outcome!="";
    return ok && row.current==expected && row.visit==choose(ended,0,index+1) && row.enteredAt==choose(ended,0,entered);
}
// Storylet restore can accept an edited edition. Preserve only chapters
// whose retained path and source still belong to that definition.
pub fn restore(book:Book,saved:Journal)->Result<Journal,String> {
    if saved.tick>triggers.maxTick() || length(saved.rows)>256 {return Err("Malformed story checkpoint");}
    var keep:Buffer<Chapter>=Buffer.empty();
    var keys:List<String>=[];
    var duplicate:Bool=false;
    for row in saved.rows {
        let key=row.current.story;
        duplicate=duplicate || triggers.contains(keys,key);
        keys=keys.concat([key]);
        for d in book.chapters.stories {
            if d.story==key && validChapter(d,book.gates,row,saved.tick) {keep=keep.push(row);}
        }
    }
    if duplicate {return Err("Duplicate story chapter");}
    return Ok(Journal{tick:saved.tick,rows:keep.freeze()});
}

// Interactive progression shares registered world starts, event matching
// and route retention with the compact automatic storylet path above.
record OptionLabel {id:String,title:String,}
record Watch {kind:String,field:String,tests:List<triggers.Test>,seconds:f64,}
record Interval {objective:String,since:u32,tick:u32,}
record Sample {probe:triggers.Probe,interval:Option<Interval>,}
record Objective {watch:Option<Watch>,id:String,title:String,optional:Bool,options:List<OptionLabel>,evidence:Option<triggers.Source>,}
record Choice {objective:String,option:String,}
record Exit {failed:List<String>,id:String,stage:String,outcome:String,automatic:Bool,requires:List<String>,choices:List<Choice>,}
record Stage {id:String,mode:String,seconds:f64,objectives:List<Objective>,exits:List<Exit>,}
record Ending {id:String,status:String,}
record Script {story:String,entry:String,manual:Bool,steps:List<Stage>,endings:List<Ending>,}
record Policy {queries:triggers.Plan,stage:Stage,windowTicks:u32,}
record Program {script:Script,policies:List<Policy>,gates:triggers.Plan,}
record Actor {system:String,agent:String,generation:u32,}
record Owner {actor:Actor,sequence:u32,}
record Resolution {credit:Option<Owner>,sample:Option<Sample>,objective:String,result:String,tick:u32,reason:String,option:String,event:Option<triggers.Event>,}
record Window {openedAt:u32,elapsedTicks:u32,closedAt:u32,}
record Current {progress:List<Interval>,stage:String,visit:u32,enteredAt:u32,results:List<Resolution>,window:Window,}
record Proof {mode:String,by:String,}
record Target {stage:String,outcome:String,}
record Closure {proof:Option<Proof>,target:Target,current:Current,branch:String,leftAt:u32,reason:String,by:String,skipped:List<String>,}
record Transition {status:String,since:u32,reason:String,outcome:String,}
record Flow {
    story:String,source:Option<triggers.Start>,transitions:List<Transition>,trimmed:u32,current:Current,history:List<Closure>,dropped:u32,
}
record Command {action:String,stage:String,visit:u32,id:String,value:String,reason:String,}
record Notice {kind:String,reason:String,id:String,pending:List<String>,}
record Response {credit:Option<Owner>,state:Flow,notices:List<Notice>,}
record Summary {story:String,status:String,since:u32,reason:String,outcome:String,row:Flow,}
record ObjectiveInfo {
    progress:Option<Interval>,    story:String,stage:String,visit:u32,objective:String,tick:u32,enteredAt:u32,title:String,required:Bool,
    status:String,kind:String,result:Option<Resolution>,
}
record Query {status:String,reason:String,value:Option<ObjectiveInfo>,}
record BranchInfo {exit:Exit,pending:List<String>,eligible:Bool,selectable:Bool,}
record Decision {
    stage:String,visit:u32,mode:String,status:String,branches:List<BranchInfo>,choices:List<Objective>,
    selectable:Bool,window:Window,remainingTicks:u32,
}
fn validWatch(w:Watch)->Bool {
    if w.field=="" || length(w.tests)==0 {return false;}
    if w.kind=="" {return w.seconds==0f64;}
    return triggers.contains(["maintain","protect","survive"],w.kind) && w.seconds>0f64;
}
fn canFail(o:Objective)->Bool {
    return o.watch.fold(fn(w)=>w.kind=="protect" || w.kind=="survive",fn(unit)=>false);
}
fn validObjective(o:Objective,systems:List<String>)->Bool {
    if !triggers.validName(o.id) || o.title=="" || length(o.options)>64 {return false;}
    if o.watch!=None {
        return length(o.options)==0 && o.evidence==None && o.watch.fold(fn(w)=>validWatch(w),fn(unit)=>false);
    }
    if length(o.options)>0 {
        return o.evidence==None && unique(o.options.map(fn(v)=>v.id)) && length(o.options.filter(fn(v)=>v.title==""))==0;
    }
    return o.evidence.fold(fn(s)=>triggers.validSource(s,systems),fn(unit)=>true);
}
fn distinct(ids:List<String>)->Bool {return length(ids)==0 || unique(ids);}
fn validRequirements(stage:Stage,b:Exit)->Bool {
    let ids=stage.objectives.map(fn(o)=>o.id);
    let failing=stage.objectives.filter(fn(o)=>canFail(o)).map(fn(o)=>o.id);
    if !distinct(b.failed) || length(b.failed.filter(fn(id)=>!triggers.contains(failing,id) || triggers.contains(b.requires,id)))>0 {return false;}
    if !distinct(b.requires) || !distinct(b.choices.map(fn(c)=>c.objective)) {return false;}
    if length(b.requires.filter(fn(id)=>!triggers.contains(ids,id)))>0 || (b.automatic && length(b.choices)>0) {return false;}
    var ok:Bool=true;
    for c in b.choices {
        let matchIds=stage.objectives.filter(fn(o)=>o.id==c.objective);
        ok=ok && length(matchIds.filter(fn(o)=>triggers.contains(o.options.map(fn(label)=>label.id),c.option)))==1;
    }
    for o in stage.objectives {
        if b.automatic && (!o.optional || triggers.contains(b.requires,o.id)) && o.evidence==None && o.watch==None {ok=false;}
    }
    return ok;
}
fn validExit(script:Script,step:Stage,b:Exit)->Bool {
    if b.automatic && step.mode!="intervene" && step.mode!="autonomous" {return false;}
    if !b.automatic && step.mode=="autonomous" {return false;}
    if !validRequirements(step,b) {return false;}
    return if b.stage=="" {length(script.endings.filter(fn(e)=>e.id==b.outcome))==1}
        else {b.outcome=="" && length(script.steps.filter(fn(s)=>s.id==b.stage))==1};
}
fn orderStage(step:Stage)->Stage {
    var exits:List<Exit>=[];
    for b in step.exits {
        let prior=exits.filter(fn(item)=>triggers.before(item.id,b.id));
        exits=prior.concat([b]).concat(exits.drop(length(prior)));
    }
    var goals:List<Objective>=[];
    for o in step.objectives {
        let prior=goals.filter(fn(item)=>triggers.before(item.id,o.id));
        goals=prior.concat([o]).concat(goals.drop(length(prior)));
    }
    return Stage{..step,exits:exits,objectives:goals};
}
fn validStep(script:Script,step:Stage,systems:List<String>)->Bool {
    if !triggers.contains(["","player","autonomous","intervene"],step.mode) {return false;}
    if step.mode=="intervene" {
        if step.seconds<=0f64 || length(step.exits.filter(fn(b)=>b.automatic))==0 {return false;}
    } else {if step.seconds!=0f64 {return false;}}
    return length(step.objectives)<=64 && distinct(step.objectives.map(fn(o)=>o.id)) &&
        unique(step.exits.map(fn(b)=>b.id)) && length(step.objectives.filter(fn(o)=>!validObjective(o,systems)))==0 &&
        length(step.exits.filter(fn(b)=>!validExit(script,step,b)))==0;
}
fn qualified(key:String)->Bool {
    return triggers.validKey(key) && string_find(key,"/",0).fold(fn(i)=>true,fn(unit)=>false);
}
fn queryPlan(step:Stage,dt:f64,fields:List<String>)->Result<triggers.Plan,String> {
    var rules:List<triggers.Rule>=[];
    for o in step.objectives {
        let rule=o.watch.fold(fn(w)=>[triggers.watch(step.id,o.id,w.field,w.tests,w.seconds)],fn(unit)=>[]);
        rules=rules.concat(rule);
    }
    return triggers.compile(rules,dt,[],fields);
}
record DecisionPolicy {stage:String,mode:String,seconds:f64,windowTicks:u32,}
fn duration(step:Stage,dt:f64)->u32 {
    if step.mode!="intervene" {return 0;}
    let ticks=triggers.ticks(step.seconds,dt,true).fold(fn(v)=>v,fn(issue)=>triggers.maxTick()+1);
    return choose(ticks==0,1,ticks);
}
pub fn compileDecisions(steps:List<Stage>,dt:f64)->Result<List<DecisionPolicy>,String> {
    var out:List<DecisionPolicy>=[];
    var ok:Bool=true;
    for step in steps {
        if step.mode!="" {
            let ticks=duration(step,dt);
            ok=ok && ticks<=triggers.maxTick();
            out=out.concat([DecisionPolicy{stage:step.id,mode:step.mode,seconds:step.seconds,windowTicks:ticks}]);
        }
    }
    if !ok {return Err("Story intervention duration exceeds the world tick budget");}
    return Ok(out);
}
pub fn compileScript(script:Script,dt:f64,systems:List<String>,registry:Option<triggers.Registry>)->Result<Program,String> {
    return compileWithQueries(script,dt,systems,registry,[]);
}
pub fn compileWithQueries(script:Script,dt:f64,systems:List<String>,registry:Option<triggers.Registry>,fields:List<String>)->Result<Program,String> {
    let ids=script.steps.map(fn(step)=>step.id);
    if !qualified(script.story) || !unique(ids) || !triggers.contains(ids,script.entry) ||
        !unique(script.endings.map(fn(e)=>e.id)) || length(script.endings.filter(fn(e)=>e.status!="completed" && e.status!="failed"))>0 {
        return Err("Invalid story stages or outcomes");
    }
    let bound=registry.fold(fn(r)=>length(r.bindings.filter(fn(b)=>b.key==script.story && b.stage==script.entry))==1,fn(unit)=>true);
    if !bound {return Err("Story entry differs from trigger registration");}
    var policies:List<Policy>=[];
    var invalid:Bool=false;
    var over:Bool=false;
    var count:u32=0;
    for step in script.steps {
        let n=duration(step,dt);
        over=over || n>triggers.maxTick();
        count=count+length(step.objectives.filter(fn(o)=>o.evidence!=None || length(o.options)>0 || o.watch!=None));
        let queries=queryPlan(step,dt,fields);
        invalid=invalid || queries.fold(fn(q)=>false,fn(issue)=>true);
        invalid=invalid || !validStep(script,step,systems);
        policies=policies.concat([Policy{queries:queries.fold(fn(q)=>q,fn(issue)=>triggers.empty()),stage:orderStage(step),windowTicks:n}]);
    }
    if invalid {return Err("Invalid story decision or objective");}
    if count>256 {return Err("World story objective evidence budget exceeds 256 rules");}
    if over {return Err("Story intervention duration exceeds the world tick budget");}
    let gates=registry.fold(fn(r)=>r.plan,fn(unit)=>triggers.empty());
    return Ok(Program{script:script,policies:policies,gates:gates});
}
pub fn enter(id:String,visit:u32,tick:u32)->Current {
    return Current{progress:[],stage:id,visit:visit,enteredAt:tick,results:[],window:Window{openedAt:0,elapsedTicks:0,closedAt:0}};
}
pub fn initialFlow(program:Program)->Flow {
    return Flow{story:program.script.story,source:None,transitions:[],trimmed:0,current:enter("",0,0),history:[],dropped:0};
}
pub fn policyFor(program:Program,id:String)->Policy {
    let none=Stage{id:"",mode:"",seconds:0f64,objectives:[],exits:[]};
    return program.policies.filter(fn(p)=>p.stage.id==id).at_or(0,Policy{queries:triggers.empty(),stage:none,windowTicks:0});
}
pub fn lastTransition(row:Flow)->Transition {
    return row.transitions.at_or(choose(length(row.transitions)==0,1,length(row.transitions))-1,
        Transition{status:"",since:0,reason:"",outcome:""});
}
// KIT.world.storyLifecycle.inspect. None represents an unopened story.
pub fn inspect(row:Flow)->Option<Summary> {
    if length(row.transitions)==0 {return None;}
    let end=lastTransition(row);
    return Some(Summary{story:row.story,status:end.status,since:end.since,reason:end.reason,outcome:end.outcome,row:row});
}
fn resolved(current:Current,id:String)->Option<Resolution> {
    var result:Option<Resolution>=None;
    for item in current.results {if item.objective==id {result=Some(item);}}
    return result;
}
fn describeGoal(row:Flow,goal:Objective,tick:u32)->ObjectiveInfo {
    let current=row.current;
    let change=resolved(current,goal.id);
    let status=change.fold(fn(r)=>r.result,fn(unit)=>"pending");
    let ongoing=current.progress.filter(fn(v)=>v.objective==goal.id);
    let kind=goal.watch.fold(fn(w)=>w.kind,fn(unit)=>choose(length(goal.options)>0,"choose",""));
    var progress:Option<Interval>=None;
    for v in ongoing {progress=Some(v);}
    return ObjectiveInfo{progress:progress,story:row.story,stage:current.stage,visit:current.visit,objective:goal.id,tick:tick,
        enteredAt:current.enteredAt,title:goal.title,required:!goal.optional,status:status,
        kind:kind,result:change};
}
// KIT.world.storyLifecycle.objective
pub fn objective(program:Program,row:Flow,id:String,tick:u32)->Result<Query,String> {
    if !triggers.validObjectiveKey(row.story,id) {return Err("Story objective needs a document/story and objective ID");}
    if lastTransition(row).status!="active" || row.current.stage=="" {
        return Ok(Query{status:"missing",reason:"story has no active stage",value:None});
    }
    let step=policyFor(program,row.current.stage).stage;
    var value:Option<ObjectiveInfo>=None;
    for goal in step.objectives {
        if row.story==program.script.story && goal.id==id {value=Some(describeGoal(row,goal,tick));}
    }
    if value==None {return Ok(Query{status:"missing",reason:"objective is absent from the active stage",value:None});}
    return Ok(Query{status:"ok",reason:"",value:value});
}

pub fn blocker(policy:Policy,current:Current)->String {
    return stages.playerBlocker(policy.stage.mode,current.window.openedAt!=0,current.window.closedAt!=0);
}
pub fn proof(mode:String,by:String)->Option<Proof> {
    if mode=="" {return None;}
    return Some(Proof{mode:mode,by:by});
}
pub fn targetOf(branch:Exit)->Target {return Target{stage:branch.stage,outcome:branch.outcome};}
pub fn clearProgress(current:Current)->Current {
    if length(current.progress)==0 {return current;}
    return Current{..current,progress:[]};
}
fn pendingGoals(step:Stage,b:Exit,current:Current)->List<String> {
    var pending:List<String>=[];
    for o in step.objectives {
        let result=resolved(current,o.id);
        let failed=triggers.contains(b.failed,o.id);
        let required=failed || !o.optional || triggers.contains(b.requires,o.id);
        let completed=result.fold(fn(r)=>r.result==choose(failed,"failed","completed"),fn(unit)=>false);
        let selected=result.fold(fn(r)=>r.option,fn(unit)=>"");
        let wrong=b.choices.filter(fn(c)=>c.objective==o.id && c.option!=selected);
        if (required && !completed) || length(wrong)>0 {pending=pending.concat([o.id]);}
    }
    return pending;
}
pub fn branchInfo(step:Stage,b:Exit,current:Current,enabled:Bool)->BranchInfo {
    let waiting=pendingGoals(step,b,current);
    return BranchInfo{exit:b,pending:waiting,eligible:length(waiting)==0,selectable:enabled && length(waiting)==0};
}
fn windowStatus(status:String,policy:Policy,current:Current)->String {
    if status=="suspended" {return status;}
    if status!="active" {return "closed";}
    if policy.stage.mode!="intervene" {return policy.stage.mode;}
    if current.window.openedAt==0 {return "waiting";}
    return choose(current.window.closedAt==0,"open","elapsed");
}
pub fn decision(program:Program,row:Flow)->Option<Decision> {
    let current=row.current;
    let policy=policyFor(program,current.stage);
    let step=policy.stage;
    if step.mode=="" {return None;}
    let status=lastTransition(row).status;
    let enabled=status=="active" && blocker(policy,current)=="";
    let choices=step.objectives.filter(fn(o)=>length(o.options)>0 && resolved(current,o.id)==None);
    let branches=step.exits.map(fn(b)=>branchInfo(step,b,current,enabled));
    return Some(Decision{stage:current.stage,visit:current.visit,mode:step.mode,status:windowStatus(status,policy,current),
        branches:branches,choices:choices,selectable:enabled,window:current.window,remainingTicks:describeWindow(policy,current.window).remainingTicks});
}
record DecisionReport {story:String,lifecycle:String,policies:List<DecisionPolicy>,last:Option<Closure>,current:Option<Decision>,}
fn decisionReport(p:Program,row:Flow)->DecisionReport {
    let policies=p.policies.filter(fn(v)=>v.stage.mode!="").map(fn(v)=>DecisionPolicy{stage:v.stage.id,
        mode:v.stage.mode,seconds:v.stage.seconds,windowTicks:v.windowTicks});
    var last:Option<Closure>=None;
    for closed in row.history {if closed.proof!=None {last=Some(closed);}}
    return DecisionReport{story:row.story,lifecycle:lastTransition(row).status,policies:policies,last:last,current:decision(p,row)};
}
pub fn inspectDecisions(programs:List<Program>,rows:List<Flow>,story:String)->Result<List<DecisionReport>,String> {
    var reports:List<DecisionReport>=[];
    for p in programs {
        if (story=="" || p.script.story==story) && length(p.policies.filter(fn(v)=>v.stage.mode!=""))>0 {
            let row=rows.filter(fn(v)=>v.story==p.script.story).at_or(0,initialFlow(p));
            reports=reports.concat([decisionReport(p,row)]);
        }
    }
    if story!="" && length(reports)==0 {return Err(string_concat("Unknown story decision ",story));}
    return Ok(reports);
}
fn automatic(policy:Policy,current:Current)->List<Exit> {
    return policy.stage.exits.filter(fn(b)=>b.automatic && length(pendingGoals(policy.stage,b,current))==0).take(1);
}
fn notice(kind:String,reason:String,id:String)->Notice {return Notice{kind:kind,reason:reason,id:id,pending:[]};}
fn emitted(r:Response,item:Notice)->Response {return Response{..r,notices:r.notices.concat([item])};}
fn transition(r:Response,to:String,reason:String,outcome:String,tick:u32)->Response {
    let next=Transition{status:to,since:tick,reason:reason,outcome:outcome};
    let overflow:u32=choose(length(r.state.transitions)==64,1,0);
    let current=if to=="suspended" {clearProgress(r.state.current)} else {r.state.current};
    let row=Flow{..r.state,current:current,transitions:r.state.transitions.drop(overflow).concat([next]),trimmed:r.state.trimmed+overflow};
    return emitted(Response{..r,state:row},notice("story-transition",reason,to));
}
fn activateFlow(program:Program,r:Response,tick:u32,reason:String)->Response {
    let next=enter(program.script.entry,1,tick);
    let row=Flow{..r.state,current:next};
    let active=transition(Response{..r,state:row},"active",reason,"",tick);
    let started=emitted(active,notice("story-started","",row.story));
    return emitted(started,notice("story-stage-entered",reason,next.stage));
}
pub fn offer(program:Program,r:Response,starts:List<triggers.Start>,commands:List<Command>,tick:u32)->Response {
    let key=r.state.story;
    let explicit=commands.filter(fn(c)=>c.action=="story-start");
    var source:Option<triggers.Start>=None;
    var reason:String="authored-offer";
    for s in starts {
        if s.activation.story==key && s.activation.tick==tick && triggers.validReceipt(program.gates,key,Some(triggers.receipt(s)),tick) {
            source=Some(s);
            reason="trigger-matched";
        }
    }
    if length(explicit)>0 {source=None;reason="explicit-start";}
    else {if source==None && !triggers.validReceipt(program.gates,key,None,tick) {return r;}}
    let offered=transition(Response{..r,state:Flow{..r.state,source:source}},"available",reason,"",tick);
    if program.script.manual || length(explicit)>0 {return offered;}
    return activateFlow(program,offered,tick,"automatic-activation");
}
fn resolveGoal(r:Response,item:Resolution)->Response {
    let current=r.state.current;
    let credited=if item.result=="completed" {Resolution{..item,credit:r.credit}} else {item};
    let updated=Current{..current,progress:current.progress.filter(fn(v)=>v.objective!=item.objective),results:current.results.concat([credited])};
    let row=Flow{..r.state,current:updated};
    return emitted(Response{..r,state:row},notice("story-objective-resolved",item.reason,item.objective));
}
fn track(r:Response,interval:Interval)->Response {
    let current=r.state.current;
    let remaining=current.progress.filter(fn(v)=>v.objective!=interval.objective);
    let progress=if interval.tick>0 {remaining.concat([interval])} else {remaining};
    return Response{..r,state:Flow{..r.state,current:Current{..current,progress:progress}}};
}
fn observe(r:Response,o:Objective,gate:triggers.Gate,probes:List<triggers.Probe>,tick:u32)->Response {
    let absent=Interval{objective:o.id,since:0,tick:0};
    let samples=probes.filter(fn(v)=>v.field==gate.rule.field);
    if length(samples)==0 {return track(r,absent);}
    let probe=samples.at_or(0,triggers.Probe{field:"",values:[]});
    let pass=triggers.condition(gate.rule.source.tests,probe.values);
    if !pass && !canFail(o) {return track(r,absent);}
    let prior=r.state.current.progress.filter(fn(v)=>v.objective==o.id && v.tick+1==tick);
    let since=prior.map(fn(v)=>v.since).at_or(0,tick);
    let interval=Interval{objective:o.id,since:since,tick:tick};
    if pass && tick-since<gate.window {return track(r,interval);}
    let sample=Sample{probe:probe,interval:if pass && gate.window>0 {Some(interval)} else {None}};
    let item=Resolution{credit:None,sample:Some(sample),objective:o.id,result:choose(pass,"completed","failed"),tick:tick,
        reason:choose(pass,"evidence-confirmed","condition-violated"),option:"",event:None};
    return resolveGoal(r,item);
}
pub fn confirmEvents(policy:Policy,r:Response,events:List<triggers.Event>,probes:List<triggers.Probe>,tick:u32)->Response {
    var next:Response=r;
    for o in policy.stage.objectives {
        if resolved(r.state.current,o.id)==None {
            for gate in policy.queries.gates {
                if gate.rule.name==o.id {next=observe(next,o,gate,probes,tick);}
            }
            let found=events.filter(fn(e)=>e.id.tick==tick && o.evidence.fold(fn(s)=>triggers.matches(s,e),fn(unit)=>false));
            for event in found.take(1) {
                let item=Resolution{credit:None,sample:None,objective:o.id,result:"completed",tick:tick,reason:"evidence-confirmed",option:"",event:Some(event)};
                next=resolveGoal(next,item);
            }
        }
    }
    return next;
}
record WindowChange {window:Window,event:String,}
record WindowInfo {window:Window,windowTicks:u32,remainingTicks:u32,}
pub fn describeWindow(policy:Policy,window:Window)->WindowInfo {
    return WindowInfo{window:window,windowTicks:policy.windowTicks,remainingTicks:policy.windowTicks-window.elapsedTicks};
}
pub fn advanceDecision(policy:Policy,window:Window,tick:u32,ready:Bool)->Option<WindowChange> {
    if window.closedAt!=0 || (window.openedAt==0 && !ready) {return None;}
    let opening=window.openedAt==0;
    let elapsed=choose(opening,0,window.elapsedTicks+1);
    let closed=!opening && elapsed==policy.windowTicks;
    let w=Window{openedAt:choose(opening,tick,window.openedAt),elapsedTicks:elapsed,closedAt:choose(closed,tick,0)};
    let event=choose(opening,"story-decision-opened",choose(closed,"story-decision-elapsed",""));
    return Some(WindowChange{window:w,event:event});
}
fn noteWindow(r:Response,item:WindowChange)->Response {
    let current=r.state.current;
    let row=Flow{..r.state,current:Current{..current,window:item.window}};
    let next=Response{..r,state:row};
    if item.event=="" {return next;}
    return emitted(next,notice(item.event,"",current.stage));
}
fn advanceWindow(policy:Policy,r:Response,tick:u32)->Response {
    let current=r.state.current;
    if policy.stage.mode!="intervene" || current.enteredAt==tick {return r;}
    let ready=current.window.openedAt==0 && length(automatic(policy,current))>0;
    return advanceDecision(policy,current.window,tick,ready).fold(fn(item)=>noteWindow(r,item),fn(unit)=>r);
}
fn closeBranch(policy:Policy,r:Response,b:Exit,reason:String,by:String,tick:u32)->Response {
    let row=r.state;
    let current=row.current;
    let missing=policy.stage.objectives.filter(fn(o)=>resolved(current,o.id)==None);
    let closure=Closure{proof:proof(policy.stage.mode,by),target:targetOf(b),current:clearProgress(current),branch:b.id,leftAt:tick,reason:reason,by:by,skipped:missing.map(fn(o)=>o.id)};
    let limits=route(length(row.history),row.dropped);
    let next=if b.stage=="" {enter("",0,0)} else {enter(b.stage,current.visit+1,tick)};
    let updated=Flow{..row,current:next,history:row.history.drop(limits.remove).concat([closure]),dropped:limits.dropped};
    return emitted(Response{..r,state:updated},notice("story-branch-chosen",reason,b.id));
}
fn leave(program:Program,r:Response,b:Exit,reason:String,by:String,tick:u32)->Response {
    let policy=policyFor(program,r.state.current.stage);
    let next=closeBranch(policy,r,b,reason,by,tick);
    if b.stage!="" {return emitted(next,notice("story-stage-entered",reason,b.stage));}
    let endings=program.script.endings.filter(fn(e)=>e.id==b.outcome);
    let status=endings.map(fn(e)=>e.status).at_or(0,"completed");
    return transition(next,status,reason,b.outcome,tick);
}
pub fn fallback(program:Program,r:Response,tick:u32)->Response {
    let current=r.state.current;
    if lastTransition(r.state).status!="active" || current.enteredAt==tick {return r;}
    let policy=policyFor(program,current.stage);
    let timed=policy.stage.mode=="intervene";
    if timed && current.window.closedAt==0 {return r;}
    var next:Response=r;
    for b in automatic(policy,current) {
        next=leave(program,r,b,choose(timed,"intervention-window-elapsed","automatic-branch-ready"),choose(timed,"fallback","autonomous"),tick);
    }
    return next;
}

fn charAt(value:String,i:u32)->u32 {return string_byte_at(value,i).fold(fn(n)=>n,fn(unit)=>0);}
fn space(value:String,i:u32,c:u32)->Bool {
    if c<128 {return c==32 || (c>=9 && c<=13);}
    let b=charAt(value,i+1);
    let d=charAt(value,i+2);
    if c==226 {
        return (b==128 && ((d>=128 && d<=138) || d==168 || d==169 || d==175)) || (b==129 && d==159);
    }
    return (c==194 && b==160) || (c==225 && b==154 && d==128) || (c==227 && b==128 && d==128) || (c==239 && b==187 && d==191);
}
pub fn validReason(reason:String)->Bool {
    let bytes=string_byte_len(reason);
    if bytes==0 || bytes>768 {return false;}
    var size:u32=0;
    var visible:Bool=false;
    var i:u32=0;
    while i<bytes limit 768 {
        let c=charAt(reason,i);
        if c<128 || c>=192 {
            size=size+choose(c>=240,2,1);
            visible=visible || !space(reason,i,c);
        }
        i=i+1;
    }
    return visible && size<=256;
}
fn checkGoal(o:Objective,c:Command)->String {
    if c.action=="story-select" {
        if !triggers.contains(o.options.map(fn(label)=>label.id),c.value) {return "Story choice requires a known option on a choose objective";}
        return "";
    }
    if c.action!="story-objective" || (c.value!="completed" && c.value!="skipped") {return "Story objective needs a completed or skipped result";}
    if c.value=="completed" && length(o.options)>0 {return "Use story-select to complete a choice objective";}
    if c.value=="completed" && (o.evidence!=None || o.watch!=None) {return string_concat("Story objective requires world evidence to complete: ",o.id);}
    return "";
}
pub fn checkAction(program:Program,c:Command)->String {
    if c.action=="story-start" {return choose(validReason(c.reason),"","Story start needs a reason");}
    if c.action=="story-transition" {
        if !validReason(c.reason) || !triggers.contains(["active","suspended","failed","withdrawn","expired"],c.value) {
            return "Story transition needs a destination, reason, and any valid outcome ID";
        }
        return "";
    }
    if !validReason(c.reason) {return "Story progress needs enabled stage progression and a reason";}
    let step=policyFor(program,c.stage).stage;
    if step.id=="" || c.visit==0 {return "Story progress needs a known stage and positive visit number";}
    if c.action=="story-choose" {
        if !triggers.contains(step.exits.map(fn(b)=>b.id),c.id) {return string_concat("Unknown branch for story stage ",c.stage);}
        return "";
    }
    let matches=step.objectives.filter(fn(o)=>o.id==c.id);
    return matches.map(fn(o)=>checkGoal(o,c)).at_or(0,"Story progress needs a known objective");
}
fn reject(r:Response,c:Command,reason:String)->Response {
    return emitted(r,notice("story-progress-rejected",reason,c.id));
}
fn playerGoal(policy:Policy,r:Response,c:Command,tick:u32)->Response {
    if resolved(r.state.current,c.id)!=None {return reject(r,c,"objective-already-resolved");}
    let selected=c.action=="story-select";
    if !selected && c.value=="skipped" && length(policy.stage.objectives.filter(fn(o)=>o.id==c.id && o.optional))==0 {
        return reject(r,c,"objective-required");
    }
    let item=Resolution{credit:None,sample:None,objective:c.id,result:choose(selected,"completed",c.value),tick:tick,
        reason:c.reason,option:choose(selected,c.value,""),event:None};
    return resolveGoal(r,item);
}
fn playerBranch(program:Program,step:Stage,r:Response,c:Command,tick:u32)->Response {
    var next:Response=r;
    for b in step.exits {
        if b.id==c.id {
            let pending=pendingGoals(step,b,r.state.current);
            if length(pending)>0 {
                let refused=notice("story-progress-rejected","objectives-pending",c.id);
                next=emitted(r,Notice{..refused,pending:pending});
            } else {next=leave(program,r,b,c.reason,"player",tick);}
        }
    }
    return next;
}
fn requestTransition(program:Program,r:Response,c:Command,tick:u32)->Response {
    let status=lastTransition(r.state).status;
    if c.action=="story-start" {
        if status=="active" {return r;}
        if status=="available" {return activateFlow(program,r,tick,c.reason);}
        return emitted(r,notice("story-start-rejected","story-not-available",""));
    }
    if status=="available" && c.value=="active" {return activateFlow(program,r,tick,c.reason);}
    let allowed=if status=="available" {triggers.contains(["withdrawn","expired"],c.value)}
        else {(status=="suspended" || status=="active") && c.value!=status};
    if !allowed {return emitted(r,notice("story-transition-rejected","transition-not-allowed",c.value));}
    return transition(r,c.value,c.reason,"",tick);
}
pub fn runCommand(program:Program,r:Response,c:Command,tick:u32)->Response {
    if c.action=="story-start" || c.action=="story-transition" {return requestTransition(program,r,c,tick);}
    if lastTransition(r.state).status!="active" {return reject(r,c,"story-not-active");}
    let current=r.state.current;
    if current.stage!=c.stage || current.visit!=c.visit {return reject(r,c,"stale-stage-visit");}
    let policy=policyFor(program,current.stage);
    let blocked=blocker(policy,current);
    if c.action!="story-objective" && blocked!="" {return reject(r,c,blocked);}
    if c.action=="story-choose" {return playerBranch(program,policy.stage,r,c,tick);}
    return playerGoal(policy,r,c,tick);
}
fn prepare(program:Program,r:Response,starts:List<triggers.Start>,events:List<triggers.Event>,commands:List<Command>,probes:List<triggers.Probe>,tick:u32)->Response {
    let status=lastTransition(r.state).status;
    if status=="" {return offer(program,r,starts,commands,tick);}
    if status!="active" {return r;}
    let policy=policyFor(program,r.state.current.stage);
    let confirmed=confirmEvents(policy,r,events,probes,tick);
    return advanceWindow(policy,confirmed,tick);
}
// Match pu226 order. Only a previously active visit sees world evidence.
// Commands on the closing tick see a closed window before fallback runs.
pub fn advanceScript(program:Program,row:Flow,starts:List<triggers.Start>,events:List<triggers.Event>,commands:List<Command>,tick:u32)->Result<Response,String> {
    return advanceWithQueries(program,row,starts,events,commands,[],tick);
}
pub fn advanceWithQueries(program:Program,row:Flow,starts:List<triggers.Start>,events:List<triggers.Event>,commands:List<Command>,probes:List<triggers.Probe>,tick:u32)->Result<Response,String> {
    return beforeFallback(program,row,starts,events,commands,probes,tick,None).fold(fn(r)=>Ok(fallback(program,r,tick)),fn(e)=>Err(e));
}
// Assignment exchange is ordered after player commands and before auto exits.
pub fn beforeFallback(program:Program,row:Flow,starts:List<triggers.Start>,events:List<triggers.Event>,commands:List<Command>,probes:List<triggers.Probe>,tick:u32,credit:Option<Owner>)->Result<Response,String> {
    if tick==0 || tick>triggers.maxTick() || row.story!=program.script.story {return Err("Invalid story tick or key");}
    let errors=commands.map(fn(c)=>checkAction(program,c)).filter(fn(issue)=>issue!="");
    if length(errors)>0 {return Err(errors.at_or(0,""));}
    let initialResponse=Response{credit:credit,state:row,notices:[]};
    var next:Response=prepare(program,initialResponse,starts,events,commands,probes,tick);
    for c in commands {next=runCommand(program,next,c,tick);}
    return Ok(next);
}

// Recheck the saved intervention and its proof against the authored mode.
// Suspended ticks may separate openedAt + elapsedTicks from closedAt.
pub fn validDecision(policy:Policy,current:Current,tick:u32,closed:Bool,saved:Option<Proof>,reason:String)->Bool {
    let w=current.window;
    let mode=policy.stage.mode;
    if w.openedAt==0 {
        if w.elapsedTicks!=0 || w.closedAt!=0 {return false;}
    } else {
        if mode!="intervene" || w.openedAt<=current.enteredAt || w.openedAt>tick ||
            w.elapsedTicks>policy.windowTicks || w.elapsedTicks>tick-w.openedAt {return false;}
        if w.elapsedTicks==policy.windowTicks {
            if w.closedAt<w.openedAt+w.elapsedTicks || w.closedAt>tick {return false;}
        } else {if w.closedAt!=0 {return false;}}
    }
    if !closed || mode=="" {return saved==None;}
    let by=stages.decisionBy(mode,w.closedAt!=0);
    return (mode!="intervene" || w.openedAt!=0) && saved==proof(mode,by) &&
        (by=="player" || reason==choose(by=="fallback","intervention-window-elapsed","automatic-branch-ready"));
}
fn validSample(g:triggers.Gate,s:Sample,r:Resolution,entered:u32)->Bool {
    let passed=r.result=="completed";
    if s.probe.field!=g.rule.field || triggers.condition(g.rule.source.tests,s.probe.values)!=passed {return false;}
    if g.window==0 || !passed {return s.interval==None;}
    return s.interval.fold(fn(v)=>v.objective==r.objective && v.since>entered && v.since<=r.tick &&
        v.tick==r.tick && r.tick-v.since==g.window,fn(unit)=>false);
}
fn validEvent(source:triggers.Source,e:triggers.Event,tick:u32)->Bool {
    return e.id.tick==tick && e.id.sequence<=9999 && triggers.matches(source,e);
}
fn validResult(policy:Policy,o:Objective,r:Resolution,entered:u32)->Bool {
    if !validReason(r.reason) || r.tick<entered {return false;}
    let plain=r.event==None && r.sample==None && r.option=="";
    if r.result=="skipped" {return plain && o.optional;}
    if r.result!="completed" && !(r.result=="failed" && canFail(o)) {return false;}
    if length(o.options)>0 {
        return r.event==None && r.sample==None && triggers.contains(o.options.map(fn(label)=>label.id),r.option);
    }
    if o.evidence==None && o.watch==None {return plain;}
    if r.tick==entered || r.option!="" || r.reason!=choose(r.result=="failed","condition-violated","evidence-confirmed") {return false;}
    if o.evidence!=None {
        return r.sample==None && o.evidence.fold(fn(source)=>r.event.fold(fn(e)=>validEvent(source,e,r.tick),fn(unit)=>false),fn(unit)=>false);
    }
    let gates=policy.queries.gates.filter(fn(g)=>g.rule.name==o.id);
    return r.event==None && length(gates.filter(fn(g)=>r.sample.fold(fn(s)=>validSample(g,s,r,entered),fn(unit)=>false)))==1;
}
record Attribution {after:u32,owner:Owner,}
pub fn creditedAt(history:List<Attribution>,tick:u32)->Option<Owner> {
    var found:Option<Owner>=None;
    for h in history {if h.after<tick {found=Some(h.owner);}}
    return found;
}
fn validGoals(policy:Policy,c:Current,tick:u32,creditAt:List<Attribution>)->Bool {
    if !distinct(c.results.map(fn(r)=>r.objective)) || !distinct(c.progress.map(fn(v)=>v.objective)) {return false;}
    var ok:Bool=true;
    for r in c.results {
        let spec=policy.stage.objectives.filter(fn(o)=>o.id==r.objective);
        let credit:Option<Owner>=if r.result=="completed" {creditedAt(creditAt,r.tick)} else {None};
        ok=ok && r.tick<=tick && r.credit==credit && length(spec.filter(fn(o)=>validResult(policy,o,r,c.enteredAt)))==1;
    }
    for v in c.progress {
        ok=ok && resolved(c,v.objective)==None && v.since>c.enteredAt && v.since<=v.tick && v.tick<=tick &&
            length(policy.queries.gates.filter(fn(g)=>g.rule.name==v.objective && v.tick-v.since<g.window))==1;
    }
    return ok;
}
fn validExitProof(policy:Policy,v:Closure)->Bool {
    let c=v.current;
    if length(c.progress)>0 || !validReason(v.reason) || !validDecision(policy,c,v.leftAt,true,v.proof,v.reason) {return false;}
    let missing=policy.stage.objectives.filter(fn(o)=>resolved(c,o.id)==None);
    let eligible=policy.stage.exits.filter(fn(b)=>b.id==v.branch && targetOf(b)==v.target &&
        (v.by=="player" || b.automatic) && length(pendingGoals(policy.stage,b,c))==0);
    return length(eligible)==1 && v.skipped==missing.map(fn(o)=>o.id) && v.proof==proof(policy.stage.mode,v.by);
}
fn validEnding(program:Program,row:Flow)->Bool {
    let end=lastTransition(row);
    let statuses=program.script.endings.filter(fn(e)=>e.id==end.outcome && e.status==end.status);
    let retainedCount=length(row.history);
    if retainedCount==0 || length(statuses)!=1 {return false;}
    let final=row.history.drop(retainedCount-1);
    return row.current==enter("",0,0) && length(final.filter(fn(v)=>v.target.outcome==end.outcome &&
        v.leftAt==end.since && v.reason==end.reason))==1;
}
record Cursor {expected:String,after:u32,index:u32,ended:Bool,ok:Bool,}
fn follow(program:Program,prior:Cursor,v:Closure,tick:u32,creditAt:List<Attribution>)->Cursor {
    let c=v.current;
    let policy=policyFor(program,c.stage);
    let ok=prior.ok && !prior.ended && c.enteredAt>0 && c.enteredAt<=v.leftAt && v.leftAt<=tick && c.visit==prior.index+1 &&
        (prior.expected=="" || c.stage==prior.expected) && (prior.after==0 || c.enteredAt==prior.after) &&
        validExitProof(policy,v) && validGoals(policy,c,v.leftAt,creditAt);
    return Cursor{expected:v.target.stage,after:v.leftAt,index:prior.index+1,ended:v.target.outcome!="",ok:ok};
}
// The surrounding lifecycle validates transitions. This checks the flow
// from first activation (zero if trimmed), including detached visit history.
pub fn validateStages(program:Program,row:Flow,tick:u32,activation:u32,creditAt:List<Attribution>)->Bool {
    if row.story!=program.script.story || !validRoute(length(row.history),row.dropped) || row.dropped>4294967230 {return false;}
    var cursor:Cursor=Cursor{expected:choose(row.dropped==0,program.script.entry,""),
        after:choose(row.dropped==0,activation,0),index:row.dropped,ended:false,ok:true};
    for v in row.history {cursor=follow(program,cursor,v,tick,creditAt);}
    if !cursor.ok {return false;}
    if cursor.ended {return validEnding(program,row);}
    let current=row.current;
    let active=policyFor(program,current.stage);
    return active.stage.id!="" && current.visit==cursor.index+1 && lastTransition(row).status!="completed" && current.enteredAt>0 &&
        current.enteredAt<=tick && (cursor.after==0 || cursor.after==current.enteredAt) && (cursor.expected=="" || cursor.expected==current.stage) &&
        validDecision(active,current,tick,false,None,"") && validGoals(active,current,tick,creditAt);
}
