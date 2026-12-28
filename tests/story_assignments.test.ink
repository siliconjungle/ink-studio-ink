module Studio.StoryAssignmentsTests;
import "../src/story_assignments.ink" as a;
import "../src/story_lifecycle.ink" as life;
import "../src/story_triggers.ink" as t;

fn actor(id:String)->life.Actor {return life.Actor{system:"crew",agent:id,generation:2};}
fn owner(id:String,n:u32)->life.Owner {return life.Owner{actor:actor(id),sequence:n};}
fn wage()->a.Term {
    let paid=t.Test{op:"gte",expected:t.number("/terms/pay",2f64)};
    return a.Term{id:"wage",when:[paid],otherwise:"refuse",callback:"",on:""};
}
fn pilot(id:String)->a.Proposal {
    let order=a.Order{task:"pilot",board:"",id:"dawn",fields:[]};
    return a.Proposal{actor:actor(id),activity:"flight",order:order,terms:[t.number("/pay",2f64)],consider:[wage()]};
}
fn roster()->a.Systems {
    let crew=a.Roster{system:"crew",terms:true,issue:true,cancel:true,tasks:["pilot"]};
    return a.Systems{rosters:[crew],callbacks:["ready"],boards:["runway"]};
}
fn ready(id:String)->a.Snapshot {
    return a.Snapshot{actor:actor(id),missing:"",orderAvailable:true,busy:"",authorized:true,schedule:Some(true),
        need:Some(true),activity:"",phase:"free",needs:[],history:[]};
}
fn issue(d:a.Dispatch)->a.Exchange {
    let serial:u32=choose(d.from==None,1,2);
    let work:Option<a.Release>=if d.from==None {None} else {Some(a.Release{status:"cancelled",work:None})};
    return a.Exchange{check:None,order:Some(life.Owner{actor:d.actor,sequence:serial}),release:work};
}
fn test_commitment_checks_order_and_refusal_precedence()->Bool {
    let busy=a.Snapshot{..ready("ann"),busy:"busy",schedule:Some(false)};
    let later=a.attempt(pilot("ann"),1,busy,None,fn(d)=>issue(d));
    let accepted=a.attempt(pilot("ann"),2,ready("ann"),None,fn(d)=>issue(d));
    let refused=a.attempt(pilot("ann"),2,a.Snapshot{..busy,orderAvailable:false},None,fn(d)=>issue(d));
    return later.decision=="deferred" && later.order==None && a.reasons(later).map(fn(v)=>v.reason)==["busy","outside-schedule"] &&
        accepted.checks.map(fn(c)=>c.name)==["actor","availability","activity","schedule","needs","term/wage"] &&
        accepted.decision=="accepted" && accepted.order==Some(owner("ann",1)) && refused.decision=="refused" && refused.order==None;
}

fn program()->life.Program {
    let landing=life.Objective{id:"land",title:"Land",options:[],optional:false,evidence:None,watch:None};
    let finish=life.Exit{id:"finish",stage:"",outcome:"home",automatic:false,requires:[],failed:[],choices:[]};
    let step=life.Stage{id:"flight",mode:"player",seconds:0f64,exits:[finish],objectives:[landing,life.Objective{..landing,id:"dock"}]};
    let script=life.Script{story:"book/k",entry:"flight",steps:[step],endings:[life.Ending{id:"home",status:"completed"}],manual:false};
    return life.compileScript(script,0.1f64,[],None).fold(fn(p)=>p,fn(e)=>life.Program{script:script,policies:[],gates:t.empty()});
}
fn swap()->a.Swap {return a.Swap{id:"swap",stage:"flight",requires:["land"],proposal:pilot("bo")};}
fn definition()->a.Definition {
    return a.compile(program(),pilot("ann"),[swap()],roster()).fold(fn(d)=>d,fn(e)=>a.Definition{story:"",initial:pilot("ann"),swaps:[]});
}
fn input(tick:u32)->a.Input {
    return a.Input{tick:tick,starts:[],events:[],probes:[],commands:[],proposal:"",revision:0,reason:"overtime",cancel:false,
        sample:ready(choose(tick<3,"ann","bo"))};
}
fn mark(id:String)->life.Command {
    return life.Command{action:"story-objective",stage:"flight",visit:1,id:id,value:"completed",reason:"pilot"};
}
fn step(row:a.State,v:a.Input)->a.Turn {
    return a.advance(program(),definition(),row,v,fn(d)=>issue(d)).fold(fn(r)=>r,fn(e)=>a.Turn{state:row,notices:[]});
}
fn active()->a.State {
    let busy=a.Snapshot{..ready("ann"),busy:"busy",schedule:Some(false)};
    let wait=step(a.initial(program()),a.Input{..input(1),sample:busy});
    return step(wait.state,input(2)).state;
}
fn queued()->a.State {return step(active(),a.Input{..input(3),proposal:"swap"}).state;}
fn transferred()->a.State {return step(queued(),a.Input{..input(4),commands:[mark("land")]}).state;}
fn test_deferred_handoff_is_credited_only_after_exchange_tick()->Bool {
    let row=queued();
    let changed=step(row,a.Input{..input(4),commands:[mark("land")]});
    let next=changed.state;
    let done=step(next,a.Input{..input(5),commands:[mark("dock")]}).state;
    return a.pending(row) && a.revision(row)==0 && a.validState(program(),definition(),row,3) &&
        row.last.fold(fn(item)=>a.reasons(item.report).map(fn(c)=>c.reason)==["objectives-pending"],fn(unit)=>false) &&
        changed.notices.map(fn(n)=>n.kind)==["story-objective-resolved","story-handoff-decision","story-handoff-accepted"] &&
        !a.pending(next) && a.revision(next)==1 && a.assignment(next)==Some(owner("bo",2)) &&
        a.creditAt(next,4)==Some(owner("ann",1)) && a.creditAt(next,5)==Some(owner("bo",2)) &&
        done.flow.current.results.map(fn(r)=>r.credit)==[Some(owner("ann",1)),Some(owner("bo",2))] &&
        a.validState(program(),definition(),done,5);
}

fn test_inspection_and_next_tick_release_of_current_owner()->Bool {
    let p=program();
    let row=transferred();
    let done=step(row,a.Input{..input(5),commands:[mark("dock")]}).state;
    let branch=life.Command{..mark("finish"),action:"story-choose",value:""};
    let final=step(done,a.Input{..input(6),commands:[branch]}).state;
    let def=definition();
    let assignment=a.assignments(def,row);
    let view=a.inspect(def,row);
    return a.validState(p,def,final,6) &&
        assignment.fold(fn(v)=>v.revision==1 && v.last==row.last && v.transfers==row.transfers && v.assignment==Some(owner("bo",2)),fn(e)=>false) &&
        view.fold(fn(v)=>v.decision==row.commitment && v.assignment==Some(owner("bo",2)),fn(e)=>false) &&
        a.releases([final],6)==[] && a.releases([final],7)==[a.ReturnOrder{story:"book/k",order:owner("bo",2)}] && a.releases([final],8)==[];
}
fn test_request_revision_pending_cancellation_and_actor_identity()->Bool {
    let row=queued();
    let stale=step(row,a.Input{..input(4),revision:1,proposal:"swap"});
    let again=step(row,a.Input{..input(4),proposal:"swap"});
    let stop=step(row,a.Input{..input(4),cancel:true,reason:"stay"});
    let stopped=stop.state.last.fold(fn(v)=>v.report.decision=="cancelled" && v.request.reason=="overtime" &&
        a.reasons(v.report).map(fn(reason)=>reason.reason)==["stay"],fn(unit)=>false);
    let wrong=a.Swap{..swap(),stage:"tower"};
    return stale.notices.map(fn(n)=>n.reason)==["stale-assignment-revision"] &&
        again.notices.map(fn(n)=>n.reason)==["handoff-already-pending"] &&
        stopped && a.validState(program(),definition(),stop.state,4) && !a.pending(stop.state) &&
        a.request(stop.state,wrong,0,5,"swap")==Err("handoff-wrong-stage") &&
        a.request(a.initial(program()),swap(),0,1,"swap")==Err("assignment-unavailable");
}
fn test_transfer_chain_rejects_wrong_owner_release_or_reassigned_past_work()->Bool {
    let row=transferred();
    let wrongOwner=row.transfers.map(fn(v)=>a.Transfer{..v,request:a.Request{..v.request,from:owner("bo",2)}});
    let wrongRelease=row.transfers.map(fn(v)=>a.Transfer{..v,report:a.Report{..v.report,release:None}});
    let forged=row.flow.current.results.map(fn(r)=>life.Resolution{..r,credit:Some(owner("bo",2))});
    let current=life.Current{..row.flow.current,results:forged};
    let corrupt=a.State{..row,flow:life.Flow{..row.flow,current:current}};
    let wrongDecision=row.commitment.fold(fn(c)=>a.Commitment{..c,report:a.Report{..c.report,decision:"refused"}},
        fn(unit)=>a.Commitment{requestedAt:0,requestReason:"",report:a.attempt(pilot("ann"),1,ready("ann"),None,fn(d)=>issue(d))});
    return !a.validHandoffs(definition(),a.State{..row,transfers:wrongOwner},4) &&
        !a.validHandoffs(definition(),a.State{..row,transfers:wrongRelease},4) &&
        !a.validState(program(),definition(),corrupt,4) &&
        !a.valid(pilot("ann"),a.State{..row,commitment:Some(wrongDecision)},4);
}
fn test_callback_unavailable_skipped_and_matched_proofs()->Bool {
    let term=a.Term{..wage(),callback:"ready"};
    let spec=a.Proposal{..pilot("ann"),consider:[term],terms:[t.number("/pay",0f64)]};
    let past=a.History{callback:"ready",status:"missed",field:"world/memories"};
    let unknown=a.attempt(spec,1,ready("ann"),None,fn(d)=>issue(d));
    let skipped=a.attempt(spec,2,a.Snapshot{..ready("ann"),history:[past]},None,fn(d)=>issue(d));
    let applied=a.attempt(spec,3,a.Snapshot{..ready("ann"),history:[a.History{..past,status:"matched"}]},None,fn(d)=>issue(d));
    return a.validCallbacks([term],unknown.checks) && unknown.decision=="deferred" &&
        a.reasons(unknown).map(fn(r)=>r.reason)==["callback-unavailable"] &&
        a.validCallbacks([term],skipped.checks) && skipped.decision=="accepted" &&
        a.validCallbacks([term],applied.checks) && applied.decision=="refused" &&
        !a.validCallbacks([a.Term{..term,on:"missed"}],skipped.checks) &&
        !a.validCallbacks([term],skipped.checks.take(2));
}
fn test_roster_board_callback_and_stage_link_validation()->Bool {
    let wrongBoard=a.Proposal{..pilot("ann"),order:a.Order{..pilot("ann").order,board:"other"}};
    let unknown=a.Proposal{..pilot("ann"),consider:[a.Term{..wage(),callback:"other"}]};
    let wrongStep=a.Swap{..swap(),requires:["absent"]};
    return a.checkProposal(pilot("ann"),roster())=="" &&
        a.checkProposal(wrongBoard,roster())=="Unknown story commitment reservation board" &&
        a.checkProposal(unknown,roster())=="Invalid consideration rule or callback" &&
        a.checkProposal(pilot("ann"),a.Systems{..roster(),rosters:[]})=="Unknown story commitment roster crew" &&
        a.compile(program(),pilot("ann"),[wrongStep],roster())==Err("Invalid story handoff proposal");
}

fn test_activation_waits_for_roster_and_preserves_original_request()->Bool {
    let busy=a.Snapshot{..ready("ann"),busy:"busy",schedule:Some(false)};
    let wait=step(a.initial(program()),a.Input{..input(1),sample:busy});
    let retry=step(wait.state,a.Input{..input(2),sample:busy});
    let started=step(wait.state,input(2));
    let launch=life.Command{..mark(""),stage:"",action:"story-start",reason:"depart",value:"",visit:0};
    let explicit=step(a.initial(program()),a.Input{..input(1),commands:[launch]});
    return wait.notices.map(fn(n)=>n.kind)==["story-transition","story-commitment-decision"] &&
        retry.notices==[] && a.validState(program(),definition(),retry.state,2) &&
        started.notices.map(fn(n)=>n.kind)==["story-commitment-decision","story-transition","story-started","story-stage-entered"] &&
        started.state.commitment.fold(fn(c)=>c.requestedAt==1 && c.report.tick==2,fn(unit)=>false) &&
        explicit.state.flow.transitions.map(fn(v)=>v.reason)==["explicit-start","depart"];
}
fn test_handoff_rejects_same_actor_and_cancels_on_changed_visit()->Bool {
    let row=active();
    let alt=a.Swap{..swap(),requires:[],proposal:pilot("ann")};
    let req=a.request(row,alt,0,3,"swap");
    let invalid=a.Request{proposal:"",revision:1,requestedAt:0,reason:"",from:owner("ann",1),stage:"",visit:0};
    let q=req.fold(fn(v)=>v,fn(e)=>invalid);
    let refused=a.handoff(row,q,alt,3,ready("ann"),fn(d)=>issue(d));
    let stale=a.handoff(row,a.Request{..q,visit:2},alt,4,ready("ann"),fn(d)=>issue(d));
    return refused.report.decision=="refused" && a.reasons(refused.report).map(fn(r)=>r.reason)==["actor-already-assigned"] &&
        stale.report.decision=="cancelled" && a.reasons(stale.report).map(fn(r)=>r.reason)==["stage-changed"] &&
        a.revision(a.update(row,refused))==0;
}
fn test_dispatch_refusal_and_replaced_actor_do_not_activate()->Bool {
    let replaced=a.Snapshot{..ready("ann"),actor:life.Actor{..actor("ann"),generation:3}};
    let row=step(a.initial(program()),a.Input{..input(1),sample:replaced}).state;
    let value:Option<a.Actual>=Some(a.actual([t.text("/state","occupied")]));
    let blocked=a.blocked("order","refuse","reserved",value);
    let failed=a.Exchange{check:Some(blocked),order:None,release:None};
    let denied=a.attempt(pilot("ann"),1,ready("ann"),None,fn(d)=>failed);
    return a.pass("order",value).actual==value && a.validState(program(),definition(),row,1) &&
        life.lastTransition(row.flow).reason=="actor-refused" && life.lastTransition(row.flow).status=="withdrawn" &&
        denied.order==None && denied.decision=="refused" && a.reasons(denied)==[a.Reason{name:"order",status:"refuse",reason:"reserved"}];
}

fn test_close_cancels_pending_exchange_before_terminal_notice()->Bool {
    let fail=life.Command{..mark(""),action:"story-transition",stage:"",visit:0,value:"failed"};
    let end=step(queued(),a.Input{..input(4),commands:[fail]});
    return end.notices.map(fn(n)=>n.kind)==["story-handoff-decision","story-transition"] &&
        end.state.last.fold(fn(item)=>a.reasons(item.report).map(fn(v)=>v.reason)==["story-closed"],fn(unit)=>false) &&
        a.validState(program(),definition(),end.state,4) && a.releases([end.state],5)==[a.ReturnOrder{story:"book/k",order:owner("ann",1)}];
}
fn test_handoff_limit_and_first_guard_are_independent_of_proposal_stage()->Bool {
    let row=transferred();
    var filled:List<a.Transfer>=[];
    for i in 0..32 {filled=filled.concat(row.transfers);}
    let full=a.State{..row,transfers:filled};
    let elsewhere=a.Swap{..swap(),stage:"tower"};
    return a.request(full,elsewhere,31,35,"shift")==Err("stale-assignment-revision") &&
        a.request(full,elsewhere,32,35,"shift")==Err("handoff-limit") &&
        !a.validHandoffs(definition(),full,35);
}
