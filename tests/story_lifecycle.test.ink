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
