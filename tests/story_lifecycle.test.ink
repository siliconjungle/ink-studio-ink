module Studio.StoryLifecycleTests;

import "../src/story_lifecycle.ink" as life;
import "../src/story_triggers.ink" as t;

fn source(verb:String)->t.Source {
    return t.Source{kind:"action",system:"world",tests:[t.equal(t.text("/verb",verb))]};
}
fn branch(name:String,verb:String,stage:String,outcome:String)->life.Branch {
    return life.Branch{at:"flight",name:name,stage:stage,outcome:outcome,source:source(verb)};
}
fn chapter(key:String)->life.Definition {
    return life.Definition{story:key,entry:"flight",stages:["flight"],outcomes:["home"],
        branches:[branch("z","land","","home"),branch("b","turn","flight",""),branch("a","land","","home")]};
}
fn plan()->life.Plan {
    return life.compile([chapter("z"),chapter("a")],[]).fold(fn(p)=>p,fn(issue)=>life.empty());
}
fn triggers()->t.Plan {
    let entries=[t.on("z","start",source("land")),t.on("a","start",source("jump"))];
    return t.compile(entries,1f64,[],[]).fold(fn(p)=>p,fn(issue)=>t.empty());
}
fn event(verb:String,tick:u32,sequence:u32)->t.Event {
    return t.Event{id:t.Id{tick:tick,sequence:sequence},kind:"action",system:"world",fields:[t.text("/verb",verb)]};
}
fn advance(positions:List<life.Position>,e:t.Event)->List<life.Change> {
    let opened=t.publication(triggers(),positions.map(fn(p)=>p.story),e);
    return life.advance(plan(),positions,opened,[e],e.id.tick);
}
fn test_open_new_chapter_before_prior_automatic_branch()->Bool {
    let first=advance([],event("jump",1,1));
    let landing=advance(first.map(fn(c)=>c.next),event("land",2,1));
    let entered=life.activate(chapter("z"),2);
    let closed=landing.at_or(1,entered);
    let final=advance(landing.map(fn(c)=>c.next),event("land",3,1));
    return first==[life.activate(chapter("a"),1)] && landing.take(1)==[entered] && length(landing)==2 &&
        closed.next.story=="a" && closed.next.outcome=="home" && closed.branch=="a" &&
        closed.completed.map(fn(g)=>g.name)==["a","z"] && closed.skipped==["b"] &&
        final.map(fn(c)=>c.next.story)==["z"] && final.map(fn(c)=>c.next.outcome)==["home"];
}
fn test_loop_is_one_visit_and_evidence_is_first_matching_event()->Bool {
    let current=life.activate(chapter("a"),1).next;
    let loop=advance([current],event("turn",2,1));
    let events=[event("turn",3,1),event("land",3,2),event("land",3,3)];
    let closed=life.advance(plan(),[current],[],events,3);
    let row=closed.at_or(0,life.activate(chapter("a"),1));
    return loop.map(fn(c)=>c.next)==[current] && loop.map(fn(c)=>c.branch)==["b"] && row.branch=="a" &&
        row.completed.map(fn(g)=>g.event.id.sequence)==[2,1,2] && length(row.skipped)==0;
}
fn invalid(definitions:List<life.Definition>)->Bool {
    return life.compile(definitions,[]).fold(fn(p)=>false,fn(issue)=>true);
}
fn test_validation_and_bounded_route()->Bool {
    let d=chapter("a");
    let b=branch("loop","turn","flight","");
    return invalid([d,d]) && invalid([life.Definition{..d,entry:"bad"}]) &&
        invalid([life.Definition{..d,branches:[life.Branch{..b,stage:"missing"}]}]) &&
        invalid([life.Definition{..d,branches:[b,b]}]) && invalid([life.Definition{..d,branches:[life.Branch{..b,outcome:"home"}]}]) &&
        life.route(64,70)==life.Route{visit:135,remove:1,dropped:71} && life.validRoute(64,70) &&
        !life.validRoute(63,70) && !life.validRoute(65,0);
}

fn book()->life.Book {return life.Book{chapters:plan(),gates:triggers()};}
fn play(prior:life.Journal,verb:String)->life.Journal {
    return life.publish(book(),prior,event(verb,0,0)).state;
}
fn test_event_book_compiles_only_bound_single_publications()->Bool {
    let rows=[chapter("z"),chapter("a")];
    let rules=[t.on("z","start",source("land")),t.on("a","start",source("jump"))];
    let pair=t.Rule{..t.on("a","pair",source("jump")),count:2,seconds:1f64};
    return life.compileBook(rows,rules,[])==Ok(book()) &&
        life.compileBook(rows,rules.take(1),[])==Err("Expected single-event story starts") &&
        life.compileBook(rows,rules.concat([pair]),[])==Err("Expected single-event story starts");
}
fn test_publication_visits_and_restored_terminal_receipts()->Bool {
    let start=play(life.journal(),"jump");
    let loop=play(start,"turn");
    let finish=play(loop,"land");
    let restored=life.restore(book(),finish);
    let again=play(restored.fold(fn(j)=>j,fn(e)=>life.journal()),"land");
    return start.rows.map(fn(r)=>r.visit)==[1] && loop.rows.map(fn(r)=>r.visit)==[2] &&
        loop.rows.map(fn(r)=>r.enteredAt)==[2] && finish.tick==3 && restored==Ok(finish) &&
        finish.rows.map(fn(r)=>r.current.outcome)==["home",""] && finish.rows.map(fn(r)=>r.visit)==[0,1] &&
        finish.rows.map(fn(r)=>r.history.map(fn(h)=>h.change.branch))==[["b","a"],[]] &&
        again.rows.map(fn(r)=>length(r.history))==[2,1];
}
fn changedVisit(row:life.Chapter)->life.Chapter {
    let paths=row.history.map(fn(v)=>life.Visit{..v,change:life.Change{..v.change,
        completed:v.change.completed.map(fn(g)=>life.Goal{..g,event:event("different",v.change.tick,1)})}});
    return life.Chapter{..row,history:paths};
}
fn test_restore_rechecks_event_evidence_and_keeps_independent_chapters()->Bool {
    let saved=play(play(life.journal(),"jump"),"land");
    let clean=life.Journal{..saved,rows:saved.rows.drop(1)};
    let stale=life.Journal{..saved,rows:saved.rows.map(fn(r)=>changedVisit(r))};
    let forged=life.Journal{..saved,rows:saved.rows.map(fn(r)=>if r.current.story=="a" {
        life.Chapter{..r,source:t.Start{..r.source,activation:t.Activation{..r.source.activation,name:"retired"}}}
    } else {r})};
    let dup=life.Journal{..saved,rows:saved.rows.concat(saved.rows)};
    return length(clean.rows)==1 && life.restore(book(),stale)==Ok(clean) && life.restore(book(),forged)==Ok(clean) &&
        life.restore(book(),dup)==Err("Duplicate story chapter");
}
fn test_dropped_visits_retain_route_and_terminal_number()->Bool {
    let spec=book();
    let turn=event("turn",0,0);
    var state:life.Journal=play(life.journal(),"jump");
    for i in 0..65 {
        state=life.publish(spec,state,turn).state;
    }
    let ended=life.publish(spec,state,event("land",0,0)).state;
    let first=ended.rows.take(1);
    return state.rows.map(fn(r)=>r.visit)==[66] && state.rows.map(fn(r)=>r.dropped)==[1] &&
        first.map(fn(r)=>r.dropped)==[2] && first.map(fn(r)=>length(r.history))==[64] &&
        first.map(fn(r)=>r.history.take(1).map(fn(h)=>h.number))==[[3]] &&
        first.map(fn(r)=>r.history.drop(63).map(fn(h)=>h.number))==[[66]] &&
        life.restore(spec,ended)==Ok(ended);
}
