module Studio.StoryAssignments;

import "story_lifecycle.ink" as life;
import "story_triggers.ink" as triggers;
import "portsocial_facts.ink" as facts;
import "portsocial_story.ink" as rules;

// The roster owns native orders. A snapshot is the result of its
// commitment-terms query. Only a passing proposal can invoke dispatch.
record Order {task:String,id:String,board:String,fields:List<triggers.Field>,}
record Term {id:String,when:List<triggers.Test>,otherwise:String,callback:String,on:String,}
record Proposal {actor:life.Actor,order:Order,activity:String,terms:List<triggers.Field>,consider:List<Term>,}
record Swap {id:String,stage:String,requires:List<String>,proposal:Proposal,}
record Definition {story:String,initial:Proposal,swaps:List<Swap>,}
record Roster {system:String,terms:Bool,issue:Bool,cancel:Bool,tasks:List<String>,}
record Systems {rosters:List<Roster>,boards:List<String>,callbacks:List<String>,}
record History {callback:String,status:String,field:String,}
record Snapshot {
    missing:String,actor:life.Actor,busy:String,orderAvailable:Bool,authorized:Bool,
    schedule:Option<Bool>,need:Option<Bool>,activity:String,phase:String,needs:List<triggers.Field>,history:List<History>,
}
record Actual {
    fields:List<triggers.Field>,history:Option<History>,applied:Option<Bool>,when:List<triggers.Test>,pending:List<String>,
}
record Check {name:String,status:String,reason:String,actual:Option<Actual>,}
record Reason {name:String,status:String,reason:String,}
record Work {task:String,phase:String,nextStep:u32,results:List<triggers.Field>,}
record Release {status:String,work:Option<Work>,}
record Dispatch {actor:life.Actor,order:Order,from:Option<life.Owner>,}
record Exchange {check:Option<Check>,order:Option<life.Owner>,release:Option<Release>,}
record Report {tick:u32,actor:life.Actor,checks:List<Check>,decision:String,order:Option<life.Owner>,release:Option<Release>,}
record Commitment {requestedAt:u32,requestReason:String,report:Report,}
record Request {proposal:String,revision:u32,requestedAt:u32,reason:String,from:life.Owner,stage:String,visit:u32,}
record Transfer {request:Request,report:Report,}
record State {flow:life.Flow,commitment:Option<Commitment>,transfers:List<Transfer>,last:Option<Transfer>,}
record ReturnOrder {story:String,order:life.Owner,}

pub fn initial(program:life.Program)->State {
    return State{flow:life.initialFlow(program),commitment:None,transfers:[],last:None};
}
fn validTerm(term:Term,systems:Systems)->Bool {
    let test=triggers.Source{kind:"term",system:"",tests:term.when};
    return triggers.validName(term.id) && length(term.when)>0 && triggers.validSource(test,[]) &&
        triggers.contains(["defer","refuse"],term.otherwise) && (term.callback=="" ||
            (triggers.contains(systems.callbacks,term.callback) && triggers.contains(["","matched","missed"],term.on)));
}
pub fn checkProposal(spec:Proposal,systems:Systems)->String {
    let actor=spec.actor;
    let found=systems.rosters.filter(fn(r)=>r.system==actor.system && rules.roster(r.terms,r.issue,r.cancel));
    if length(found)!=1 {return string_concat("Unknown story commitment roster ",actor.system);}
    if !facts.identifier(actor.system) || !facts.identifier(actor.agent) || !facts.identifier(spec.order.task) ||
        (spec.activity!="" && !facts.identifier(spec.activity)) || length(found.filter(fn(r)=>triggers.contains(r.tasks,spec.order.task)))!=1 {
        return "Invalid story commitment order";
    }
    if spec.order.board!="" && !triggers.contains(systems.boards,spec.order.board) {return "Unknown story commitment reservation board";}
    if length(spec.consider)>16 {return "Too many consideration rules";}
    var keys:List<String>=[];
    var ok:Bool=true;
    for term in spec.consider {
        ok=ok && validTerm(term,systems) && !triggers.contains(keys,term.id);
        keys=keys.concat([term.id]);
    }
    return choose(ok,"","Invalid consideration rule or callback");
}
fn ordered(spec:Proposal)->Proposal {
    var terms:List<Term>=[];
    for t in spec.consider {
        let prior=terms.filter(fn(row)=>triggers.before(row.id,t.id));
        terms=prior.concat([t]).concat(terms.drop(length(prior)));
    }
    return Proposal{..spec,consider:terms};
}
fn validSwap(program:life.Program,s:Swap,systems:Systems)->Bool {
    if !triggers.validName(s.id) || checkProposal(s.proposal,systems)!="" {return false;}
    if s.stage=="" {return length(s.requires)==0;}
    let step=life.policyFor(program,s.stage).stage;
    let ids=step.objectives.map(fn(o)=>o.id);
    return step.id!="" && length(s.requires.filter(fn(id)=>!triggers.contains(ids,id)))==0;
}
pub fn compile(program:life.Program,spec:Proposal,swaps:List<Swap>,systems:Systems)->Result<Definition,String> {
    let error=checkProposal(spec,systems);
    if error!="" {return Err(error);}
    var ok:Bool=length(swaps)<=16;
    var keys:List<String>=[];
    for s in swaps {
        ok=ok && !triggers.contains(keys,s.id) && validSwap(program,s,systems);
        keys=keys.concat([s.id]);
    }
    if !ok {return Err("Invalid story handoff proposal");}
    let offers=swaps.map(fn(s)=>Swap{..s,proposal:ordered(s.proposal)});
    return Ok(Definition{story:program.script.story,initial:ordered(spec),swaps:offers});
}
pub fn actual(fields:List<triggers.Field>)->Actual {
    return Actual{fields:fields,history:None,applied:None,when:[],pending:[]};
}
pub fn pass(name:String,value:Option<Actual>)->Check {
    return Check{name:name,status:"pass",reason:"",actual:value};
}
pub fn blocked(name:String,status:String,reason:String,value:Option<Actual>)->Check {
    return Check{name:name,status:status,reason:reason,actual:value};
}
pub fn reasons(report:Report)->List<Reason> {
    return report.checks.filter(fn(c)=>c.status!="pass").map(fn(c)=>Reason{name:c.name,status:c.status,reason:c.reason});
}
fn actorFields(actor:life.Actor)->List<triggers.Field> {
    return [triggers.text("/actor/system",actor.system),triggers.text("/actor/agent",actor.agent),
        triggers.number("/actor/generation",f64_from_u32(actor.generation))];
}
fn context(spec:Proposal,s:Snapshot)->List<triggers.Field> {
    let needs=s.needs.map(fn(v)=>triggers.Field{..v,path:string_concat("/needs",v.path)});
    let terms=spec.terms.map(fn(v)=>triggers.Field{..v,path:string_concat("/terms",v.path)});
    return actorFields(s.actor).concat(needs).concat(terms).concat([triggers.text("/activity",s.activity),triggers.text("/phase",s.phase)]);
}
fn consider(t:Term,s:Snapshot,fields:List<triggers.Field>)->Check {
    let label=string_concat("term/",t.id);
    var value:Actual=actual([]);
    if t.callback!="" {
        let history=s.history.filter(fn(h)=>h.callback==t.callback).at_or(0,History{callback:t.callback,status:"unavailable",field:""});
        value=Actual{..value,history:Some(history)};
        if history.status=="unavailable" {return blocked(label,"defer","callback-unavailable",Some(value));}
        let applies=history.status==choose(t.on=="","matched",t.on);
        value=Actual{..value,applied:Some(applies)};
        if !applies {return pass(label,Some(value));}
    }
    let observed=fields.filter(fn(v)=>length(t.when.filter(fn(test)=>test.expected.path==v.path))>0);
    let evidence:Option<Actual>=Some(Actual{..value,fields:observed,when:t.when});
    if triggers.condition(t.when,fields) {return pass(label,evidence);}
    return blocked(label,t.otherwise,"terms-unmet",evidence);
}
fn activityChecks(spec:Proposal,s:Snapshot)->List<Check> {
    if spec.activity=="" {return [];}
    let value:Option<Actual>=Some(actual([triggers.text("",spec.activity)]));
    if !s.authorized {return [blocked("activity","refuse","activity-not-authorized",value)];}
    var checks:List<Check>=[pass("activity",value)];
    if s.schedule!=None {
        let open=s.schedule.fold(fn(v)=>v,fn(unit)=>false);
        let proof:Option<Actual>=Some(actual([triggers.Field{..triggers.text("/open",""),kind:choose(open,"true","false")}]));
        checks=checks.concat([choose(open,pass("schedule",proof),blocked("schedule","defer","outside-schedule",proof))]);
    }
    if s.need!=None {
        let proof:Option<Actual>=Some(actual(s.needs));
        checks=checks.concat([choose(s.need.fold(fn(v)=>v,fn(unit)=>false),pass("needs",proof),blocked("needs","defer","need-condition",proof))]);
    }
    return checks;
}
fn evaluate(spec:Proposal,s:Snapshot)->List<Check> {
    if s.missing=="" && (s.actor.system!=spec.actor.system || s.actor.agent!=spec.actor.agent || s.actor.generation==0) {
        return [blocked("actor","defer","actor-unavailable",None)];
    }
    if s.missing!="" {return [blocked("actor","defer","actor-unavailable",Some(actual([triggers.text("",s.missing)])))];}
    let identity:Option<Actual>=Some(actual(actorFields(s.actor)));
    if spec.actor.generation!=0 && spec.actor.generation!=s.actor.generation {return [blocked("actor","refuse","actor-replaced",identity)];}
    let value:Option<Actual>=Some(actual([triggers.text("/activity",s.activity),triggers.text("/phase",s.phase)]));
    var checks:List<Check>=[pass("actor",identity),choose(s.busy=="",pass("availability",None),blocked("availability","defer",s.busy,value))];
    if !s.orderAvailable {
        let task:Option<Actual>=Some(actual([triggers.text("/task",spec.order.task),triggers.text("/id",spec.order.id)]));
        checks=checks.concat([blocked("order","refuse","order-unavailable",task)]);
    }
    let fields=context(spec,s);
    return checks.concat(activityChecks(spec,s)).concat(spec.consider.map(fn(t)=>consider(t,s,fields)));
}
fn report(tick:u32,actor:life.Actor,checks:List<Check>)->Report {
    return Report{tick:tick,actor:actor,checks:checks,decision:rules.decision(checks.map(fn(c)=>c.status)),order:None,release:None};
}
fn exchange(result:Report,x:Exchange)->Report {
    let checks=result.checks.concat(x.check.fold(fn(c)=>[c],fn(unit)=>[]));
    let decided=report(result.tick,result.actor,checks);
    return Report{..decided,order:x.order,release:if x.order==None {None} else {x.release}};
}
fn evaluateOrder(spec:Proposal,tick:u32,s:Snapshot,from:Option<life.Owner>)->Report {
    let checks=evaluate(spec,s);
    let actor=choose(length(checks)==1,spec.actor,s.actor);
    let result=report(tick,actor,checks);
    if result.decision!="accepted" {return result;}
    if from.fold(fn(owner)=>owner.actor==actor,fn(unit)=>false) {
        return report(tick,actor,checks.concat([blocked("actor-change","refuse","actor-already-assigned",None)]));
    }
    return result;
}
pub fn attempt(spec:Proposal,tick:u32,s:Snapshot,from:Option<life.Owner>,dispatch:fn(Dispatch)->Exchange)->Report {
    let result=evaluateOrder(spec,tick,s,from);
    if result.decision!="accepted" {return result;}
    return exchange(result,dispatch(Dispatch{actor:result.actor,order:spec.order,from:from}));
}

pub fn revision(row:State)->u32 {return length(row.transfers);}
pub fn assignment(row:State)->Option<life.Owner> {
    if length(row.transfers)==0 {return row.commitment.fold(fn(c)=>c.report.order,fn(unit)=>None);}
    let orders=row.transfers.map(fn(t)=>t.report.order);
    return orders.at_or(length(orders)-1,None);
}
pub fn pending(row:State)->Bool {return row.last.fold(fn(t)=>rules.pending(t.report.decision),fn(unit)=>false);}
pub fn credits(row:State)->List<life.Attribution> {
    let first=row.commitment.fold(fn(c)=>c.report.order,fn(unit)=>None);
    var entries:List<life.Attribution>=first.fold(fn(o)=>[life.Attribution{after:0,owner:o}],fn(unit)=>[]);
    for t in row.transfers {
        entries=entries.concat(t.report.order.fold(fn(o)=>[life.Attribution{after:t.report.tick,owner:o}],fn(unit)=>[]));
    }
    return entries;
}
pub fn creditAt(row:State,tick:u32)->Option<life.Owner> {return life.creditedAt(credits(row),tick);}
pub fn request(row:State,spec:Swap,rev:u32,tick:u32,reason:String)->Result<Request,String> {
    let current=row.flow.current;
    let from=assignment(row);
    let error=rules.requestGate(rev!=revision(row),from!=None,pending(row),f64_from_u32(revision(row)),spec.stage!="" && spec.stage!=current.stage);
    if error!="" {return Err(error);}
    return from.fold(fn(o)=>Ok(Request{proposal:spec.id,revision:rev,requestedAt:tick,reason:reason,
        from:o,stage:current.stage,visit:current.visit}),fn(unit)=>Err("assignment-unavailable"));
}
pub fn update(row:State,transfer:Transfer)->State {
    if transfer.report.decision!="accepted" {return State{..row,last:Some(transfer)};}
    return State{..row,last:Some(transfer),transfers:row.transfers.concat([transfer])};
}
fn interrupted(q:Request,tick:u32,check:Check)->Transfer {
    return Transfer{request:q,report:report(tick,q.from.actor,[check])};
}
pub fn cancel(q:Request,tick:u32,reason:String)->Transfer {
    let t=interrupted(q,tick,blocked("request","refuse",reason,None));
    return Transfer{..t,report:Report{..t.report,decision:"cancelled"}};
}
fn waiting(row:State,spec:Swap)->List<String> {
    let completed=row.flow.current.results.filter(fn(r)=>r.result=="completed").map(fn(r)=>r.objective);
    return spec.requires.filter(fn(id)=>!triggers.contains(completed,id));
}
fn gate(row:State,q:Request,spec:Swap,tick:u32,s:Snapshot)->Option<Transfer> {
    let current=row.flow.current;
    if q.stage!=current.stage || q.visit!=current.visit {return Some(cancel(q,tick,"stage-changed"));}
    if life.lastTransition(row.flow).status=="suspended" {
        return Some(interrupted(q,tick,blocked("story","defer","story-suspended",None)));
    }
    let ids=waiting(row,spec);
    if length(ids)>0 {
        let evidence:Option<Actual>=Some(Actual{..actual([]),pending:ids});
        return Some(interrupted(q,tick,blocked("objectives","defer","objectives-pending",evidence)));
    }
    let actor=spec.proposal.actor;
    let generation=choose(actor.generation==0 && s.missing=="",s.actor.generation,actor.generation);
    if life.Actor{..actor,generation:generation}==q.from.actor {
        return Some(interrupted(q,tick,blocked("actor-change","refuse","actor-already-assigned",None)));
    }
    return None;
}
pub fn handoff(row:State,q:Request,spec:Swap,tick:u32,s:Snapshot,dispatch:fn(Dispatch)->Exchange)->Transfer {
    let denied=gate(row,q,spec,tick,s);
    return match denied {
        Some(t)=>t,
        None=>Transfer{request:q,report:attempt(spec.proposal,tick,s,Some(q.from),dispatch)},
    };
}
fn terminal(status:String)->Bool {return triggers.contains(["completed","failed","withdrawn","expired"],status);}
pub fn releases(states:List<State>,tick:u32)->List<ReturnOrder> {
    var result:List<ReturnOrder>=[];
    for row in states {
        let end=life.lastTransition(row.flow);
        if end.since+1==tick && terminal(end.status) {
            let item=assignment(row).fold(fn(o)=>[ReturnOrder{story:row.flow.story,order:o}],fn(unit)=>[]);
            let prior=result.filter(fn(v)=>triggers.before(v.story,row.flow.story));
            result=prior.concat(item).concat(result.drop(length(prior)));
        }
    }
    return result;
}
record Inspection {proposal:Proposal,decision:Option<Commitment>,assignment:Option<life.Owner>,}
record Assignments {proposals:List<Swap>,revision:u32,assignment:Option<life.Owner>,transfers:List<Transfer>,last:Option<Transfer>,}
pub fn inspect(def:Definition,row:State)->Result<Inspection,String> {
    if def.story!=row.flow.story {return Err("unknown story commitment");}
    let owner:Option<life.Owner>=if revision(row)>0 {assignment(row)} else {None};
    return Ok(Inspection{proposal:def.initial,decision:row.commitment,assignment:owner});
}
pub fn assignments(def:Definition,row:State)->Result<Assignments,String> {
    if def.story!=row.flow.story || length(def.swaps)==0 {return Err("unknown story handoff");}
    return Ok(Assignments{proposals:def.swaps,revision:revision(row),assignment:assignment(row),transfers:row.transfers,last:row.last});
}

fn validHistory(t:Term,c:Check,value:Actual,h:History)->Bool {
    if h.callback!=t.callback {return false;}
    if h.status=="unavailable" {return c.status=="defer" && c.reason=="callback-unavailable" && value.applied==None;}
    if h.status!="matched" && h.status!="missed" {return false;}
    let applies=h.status==choose(t.on=="","matched",t.on);
    if value.applied!=Some(applies) {return false;}
    if !applies {return c.status=="pass";}
    return value.when==t.when && rules.term(c.status,c.reason,t.otherwise);
}
fn validCallback(t:Term,c:Check)->Bool {
    return c.actual.fold(fn(v)=>v.history.fold(fn(h)=>validHistory(t,c,v,h),fn(unit)=>false),fn(unit)=>false);
}
pub fn validCallbacks(terms:List<Term>,checks:List<Check>)->Bool {
    let reached=length(checks.filter(fn(c)=>c.name=="availability"))>0;
    var ok:Bool=true;
    for t in terms {
        if t.callback!="" {
            let matched=checks.filter(fn(c)=>c.name==string_concat("term/",t.id));
            if reached || length(matched)>0 {
                ok=ok && length(matched)==1 && length(matched.filter(fn(c)=>validCallback(t,c)))==1;
            }
        }
    }
    return ok;
}
fn validChecks(spec:Proposal,r:Report)->Bool {
    let rows=r.checks.map(fn(c)=>rules.Check{fields:true,status:c.status,absent:c.reason=="",text:true});
    return length(rows)>0 && length(rows)<=24 && rules.validChecks(rows) && validCallbacks(spec.consider,r.checks);
}
fn matches(spec:Proposal,a:life.Actor)->Bool {
    return a.system==spec.actor.system && a.agent==spec.actor.agent && (spec.actor.generation==0 || a.generation==spec.actor.generation);
}
fn ownerProof(r:Report,order:life.Owner)->Bool {
    return order.actor==r.actor && order.actor.generation>0 && order.sequence>0 &&
        facts.identifier(order.actor.system) && facts.identifier(order.actor.agent);
}
fn activation(row:life.Flow)->u32 {
    var prior:String="";
    var tick:u32=0;
    for e in row.transitions {
        if prior=="available" && e.status=="active" {tick=e.since;}
        prior=e.status;
    }
    return tick;
}
fn validCommitment(spec:Proposal,row:life.Flow,tick:u32,c:Commitment)->Bool {
    let r=c.report;
    let end=life.lastTransition(row);
    let active=activation(row);
    if c.requestedAt==0 || c.requestedAt>r.tick || r.tick>choose(terminal(end.status),end.since,tick) ||
        (row.trimmed==0 && c.requestedAt<row.transitions.at_or(0,end).since) || !life.validReason(c.requestReason) ||
        !matches(spec,r.actor) || !validChecks(spec,r) || r.decision!=rules.decision(r.checks.map(fn(v)=>v.status)) {return false;}
    if r.decision=="accepted" {
        return r.order.fold(fn(o)=>ownerProof(r,o),fn(unit)=>false) && choose(active!=0,active==r.tick,row.trimmed>0);
    }
    if r.order!=None || active!=0 || row.trimmed>0 || !triggers.contains(["available","withdrawn","expired"],end.status) {return false;}
    return r.decision=="deferred" || (end.status=="withdrawn" && end.since==r.tick && end.reason=="actor-refused");
}
pub fn valid(spec:Proposal,row:State,tick:u32)->Bool {
    let end=life.lastTransition(row.flow);
    return row.commitment.fold(fn(c)=>validCommitment(spec,row.flow,tick,c),fn(unit)=>activation(row.flow)==0 &&
        row.flow.trimmed==0 && end.status!="active" && end.status!="suspended");
}
fn validRelease(release:Release)->Bool {
    return triggers.contains(["cancelled","settled","unavailable"],release.status) &&
        release.work.fold(fn(w)=>facts.identifier(w.task),fn(unit)=>true);
}
fn validTransfer(spec:Swap,t:Transfer)->Bool {
    let r=t.report;
    if !validChecks(spec.proposal,r) {return false;}
    let decision=rules.decision(r.checks.map(fn(v)=>v.status));
    if r.decision=="accepted" {
        return decision=="accepted" && matches(spec.proposal,r.actor) && r.actor!=t.request.from.actor &&
            r.order.fold(fn(o)=>ownerProof(r,o),fn(unit)=>false) && r.release.fold(fn(v)=>validRelease(v),fn(unit)=>false);
    }
    return r.order==None && r.release==None && rules.handoffDecision(r.decision,decision);
}
record Chain {index:u32,prior:u32,owner:Option<life.Owner>,deadline:u32,}
fn link(def:Definition,chain:Chain,t:Transfer)->Bool {
    let q=t.request;
    let spec=def.swaps.filter(fn(s)=>s.id==q.proposal);
    return q.revision==chain.index && chain.owner==Some(q.from) && q.requestedAt>0 && q.requestedAt>=chain.prior &&
        t.report.tick>=q.requestedAt && t.report.tick<=chain.deadline && life.validReason(q.reason) &&
        ((q.stage=="" && q.visit==0) || (q.stage!="" && q.visit>0)) && length(spec.filter(fn(s)=>validTransfer(s,t)))==1;
}
fn lastValid(def:Definition,row:State,chain:Chain,t:Transfer,closed:Bool)->Bool {
    if t.report.decision=="accepted" {
        return chain.index>0 && row.transfers.drop(chain.index-1)==[t];
    }
    return link(def,chain,t) && !(closed && t.report.decision=="deferred");
}
pub fn validHandoffs(def:Definition,row:State,tick:u32)->Bool {
    if row.last==None {return revision(row)==0;}
    let end=life.lastTransition(row.flow);
    let closed=terminal(end.status);
    let first=row.commitment.fold(fn(c)=>c.report.order,fn(unit)=>None);
    if first==None || revision(row)>32 {return false;}
    var chain:Chain=Chain{index:0,owner:first,prior:row.commitment.fold(fn(c)=>c.report.tick,fn(unit)=>0),
        deadline:choose(closed,end.since,tick)};
    var ok:Bool=true;
    for t in row.transfers {
        ok=ok && t.report.decision=="accepted" && t.report.tick>chain.prior && link(def,chain,t);
        chain=Chain{..chain,index:chain.index+1,prior:t.report.tick,owner:t.report.order};
    }
    return ok && row.last.fold(fn(t)=>lastValid(def,row,chain,t,closed),fn(unit)=>false);
}
pub fn validState(p:life.Program,def:Definition,row:State,tick:u32)->Bool {
    if row.flow.story!=def.story || p.script.story!=def.story || !valid(def.initial,row,tick) || !validHandoffs(def,row,tick) {return false;}
    if assignment(row)==None {return row.flow.current.visit==0 && length(row.flow.history)==0;}
    return life.validateStages(p,row.flow,tick,activation(row.flow),credits(row));
}

// A single assignment is resolved alongside a single lifecycle program.
// The caller supplies the matching roster sample and an atomic exchange
// which issues the next order and releases its predecessor together.
record Input {
    tick:u32,starts:List<triggers.Start>,events:List<triggers.Event>,probes:List<triggers.Probe>,
    commands:List<life.Command>,proposal:String,revision:u32,reason:String,cancel:Bool,sample:Snapshot,
}
record Turn {state:State,notices:List<life.Notice>,}
fn emit(turn:Turn,kind:String,reason:String,id:String)->Turn {
    let item=life.Notice{kind:kind,reason:reason,id:id,pending:[]};
    return Turn{..turn,notices:turn.notices.concat([item])};
}
fn response(turn:Turn,tick:u32)->life.Response {
    return life.Response{state:turn.state.flow,notices:turn.notices,credit:creditAt(turn.state,tick)};
}
fn apply(turn:Turn,r:life.Response)->Turn {
    return Turn{state:State{..turn.state,flow:r.state},notices:r.notices};
}
fn shouldNotify(prior:Report,current:Report)->Bool {
    return prior.decision!=current.decision || reasons(prior)!=reasons(current);
}
fn commit(p:life.Program,turn:Turn,c:Commitment)->Turn {
    let r=c.report;
    let notify=turn.state.commitment.fold(fn(old)=>shouldNotify(old.report,r),fn(unit)=>true);
    var next:Turn=Turn{..turn,state:State{..turn.state,commitment:Some(c)}};
    if notify {next=emit(next,"story-commitment-decision",r.decision,r.actor.agent);}
    if r.decision=="deferred" {return next;}
    let accepted=r.decision=="accepted";
    let cmd=life.Command{action:"story-transition",stage:"",visit:0,id:"",value:choose(accepted,"active","withdrawn"),
        reason:choose(accepted,c.requestReason,"actor-refused")};
    return apply(next,life.runCommand(p,response(next,r.tick),cmd,r.tick));
}
fn note(turn:Turn,t:Transfer)->Turn {
    let previous=turn.state.last;
    let notify=t.report.decision!="deferred" || previous.fold(fn(old)=>shouldNotify(old.report,t.report),fn(unit)=>true);
    let next=Turn{..turn,state:update(turn.state,t)};
    if !notify {return next;}
    let changed=emit(next,"story-handoff-decision",t.report.decision,t.request.proposal);
    if t.report.decision=="accepted" {return emit(changed,"story-handoff-accepted",t.request.reason,t.request.proposal);}
    return changed;
}
fn reject(turn:Turn,input:Input,reason:String)->Turn {
    return emit(turn,"story-handoff-rejected",reason,input.proposal);
}
record PendingTurn {turn:Turn,request:Option<Request>,commitment:Option<Commitment>,send:Option<Dispatch>,transfer:Option<Transfer>,}
fn idle(turn:Turn)->PendingTurn {return PendingTurn{turn:turn,request:None,commitment:None,send:None,transfer:None};}
fn lookup(def:Definition,id:String)->Swap {
    return def.swaps.filter(fn(s)=>s.id==id).at_or(0,Swap{id:"",proposal:def.initial,stage:"",requires:[]});
}
fn queued(turn:Turn)->PendingTurn {
    let prior=idle(turn);
    if !pending(turn.state) {return prior;}
    return PendingTurn{..prior,request:turn.state.last.fold(fn(item)=>Some(item.request),fn(unit)=>None)};
}
fn handle(def:Definition,turn:Turn,input:Input)->PendingTurn {
    let row=turn.state;
    let status=life.lastTransition(row.flow).status;
    if input.proposal=="" && !input.cancel {return queued(turn);}
    if input.revision!=revision(row) {return queued(reject(turn,input,"stale-assignment-revision"));}
    if status!="active" && !(input.cancel && status=="suspended") {return queued(reject(turn,input,"story-not-active"));}
    if input.cancel {
        if !pending(row) {return idle(reject(turn,input,"handoff-not-pending"));}
        return idle(row.last.fold(fn(t)=>note(turn,cancel(t.request,input.tick,input.reason)),fn(unit)=>turn));
    }
    let result=request(row,lookup(def,input.proposal),input.revision,input.tick,input.reason);
    return result.fold(fn(q)=>PendingTurn{..idle(turn),request:Some(q)},fn(e)=>queued(reject(turn,input,e)));
}
fn prepareTransfer(def:Definition,turn:Turn,q:Request,input:Input)->PendingTurn {
    let spec=lookup(def,q.proposal);
    let denied=gate(turn.state,q,spec,input.tick,input.sample);
    if denied!=None {return PendingTurn{..idle(turn),transfer:denied};}
    let r=evaluateOrder(spec.proposal,input.tick,input.sample,Some(q.from));
    let transfer=Transfer{request:q,report:r};
    let send:Option<Dispatch>=if r.decision=="accepted" {Some(Dispatch{actor:r.actor,order:spec.proposal.order,from:Some(q.from)})} else {None};
    return PendingTurn{..idle(turn),transfer:Some(transfer),send:send};
}
fn prepareCommitment(p:life.Program,def:Definition,turn:Turn,input:Input)->PendingTurn {
    let launch=input.commands.filter(fn(c)=>ask(c));
    let prior=turn.state.commitment;
    if prior==None && p.script.manual && length(launch)==0 {return idle(turn);}
    let since=prior.fold(fn(c)=>c.requestedAt,fn(unit)=>input.tick);
    let reason=prior.fold(fn(c)=>c.requestReason,fn(unit)=>launch.map(fn(c)=>c.reason).at_or(0,"automatic-activation"));
    let r=evaluateOrder(def.initial,input.tick,input.sample,None);
    let c=Commitment{report:r,requestedAt:since,requestReason:reason};
    let send:Option<Dispatch>=if r.decision=="accepted" {Some(Dispatch{actor:r.actor,order:def.initial.order,from:None})} else {None};
    return PendingTurn{..idle(turn),commitment:Some(c),send:send};
}
fn closedRequest(turn:Turn,tick:u32)->Turn {
    if !pending(turn.state) || !terminal(life.lastTransition(turn.state.flow).status) {return turn;}
    // pu226 publishes cancellation inside transition(), before the
    // terminal notification. Keep notices from earlier commands in order.
    var prior:List<life.Notice>=[];
    var seen:Bool=false;
    for item in turn.notices {
        seen=seen || (item.kind=="story-transition" && terminal(item.id));
        if !seen {prior=prior.concat([item]);}
    }
    let prefix=Turn{..turn,notices:prior};
    let changed=turn.state.last.fold(fn(t)=>note(prefix,cancel(t.request,tick,"story-closed")),fn(unit)=>prefix);
    return Turn{..changed,notices:changed.notices.concat(turn.notices.drop(length(prior)))};
}
fn ask(c:life.Command)->Bool {return c.action=="story-start" || (c.action=="story-transition" && c.value=="active");}
fn begin(p:life.Program,row:State,input:Input)->Result<Turn,String> {
    let status=life.lastTransition(row.flow).status;
    let offered=status=="" || status=="available";
    let commands=input.commands.filter(fn(c)=>!offered || !ask(c));
    let script=life.Script{..p.script,manual:true};
    let program=life.Program{..p,script:script};
    let launches=input.commands.filter(fn(c)=>c.action=="story-start");
    let base=life.Response{state:row.flow,credit:creditAt(row,input.tick),notices:[]};
    let before=if status=="" && length(launches)>0 {life.offer(program,base,input.starts,launches,input.tick)} else {base};
    let old=life.beforeFallback(program,before.state,input.starts,input.events,commands,input.probes,input.tick,before.credit);
    return old.fold(fn(r)=>Ok(Turn{state:State{..row,flow:r.state},notices:before.notices.concat(r.notices)}),fn(e)=>Err(e));
}
fn prepare(p:life.Program,def:Definition,row:State,input:Input)->Result<PendingTurn,String> {
    if p.script.story!=def.story || row.flow.story!=def.story {return Err("Unknown assignment story");}
    if input.proposal!="" && length(def.swaps.filter(fn(s)=>s.id==input.proposal))!=1 {return Err("Unknown handoff proposal");}
    if (input.proposal!="" || input.cancel) && !life.validReason(input.reason) {return Err("Story handoff needs a reason");}
    let launch=input.commands.filter(fn(c)=>ask(c));
    if length(launch.filter(fn(c)=>life.checkAction(p,c)!=""))>0 {return Err("Invalid commitment request");}
    let result=begin(p,row,input);
    let error=result.fold(fn(v)=>"",fn(e)=>e);
    if error!="" {return Err(error);}
    let started=result.fold(fn(v)=>v,fn(e)=>Turn{state:row,notices:[]});
    let next=handle(def,closedRequest(started,input.tick),input);
    if life.lastTransition(next.turn.state.flow).status=="available" {return Ok(prepareCommitment(p,def,next.turn,input));}
    return Ok(next.request.fold(fn(q)=>prepareTransfer(def,next.turn,q,input),fn(unit)=>next));
}
fn finish(p:life.Program,plan:PendingTurn,tick:u32,x:Option<Exchange>)->Turn {
    let step=plan.commitment.fold(fn(c)=>commit(p,plan.turn,Commitment{..c,report:x.fold(fn(v)=>exchange(c.report,v),fn(unit)=>c.report)}),fn(unit)=>plan.turn);
    let end=plan.transfer.fold(fn(t)=>note(step,Transfer{..t,report:x.fold(fn(v)=>exchange(t.report,v),fn(unit)=>t.report)}),fn(unit)=>step);
    let final=apply(end,life.fallback(p,response(end,tick),tick));
    return closedRequest(final,tick);
}
pub fn advance(p:life.Program,def:Definition,row:State,input:Input,dispatch:fn(Dispatch)->Exchange)->Result<Turn,String> {
    return match prepare(p,def,row,input) {
        Err(issue)=>Err(issue),
        Ok(plan)=>Ok(finish(p,plan,input.tick,plan.send.fold(fn(d)=>Some(dispatch(d)),fn(unit)=>None))),
    };
}
