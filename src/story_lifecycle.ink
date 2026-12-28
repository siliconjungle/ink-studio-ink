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
fn objective(b:Branch,events:List<triggers.Event>)->List<Goal> {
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
            let found=objective(b,events);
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
