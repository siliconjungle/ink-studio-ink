module Studio.StoryDecisionTests;

import "../src/story_lifecycle.ink" as life;
import "../src/story_triggers.ink" as t;

// Same book/k questlet as the pinned pu225/226/227/238 comparison.
// With 100 ms ticks, a 150 ms intervention gives the pilot two ticks.
fn source(kind:String)->t.Source {return t.Source{kind:kind,system:"world",tests:[]};}
fn event(kind:String,tick:u32)->t.Event {
    return t.Event{id:t.Id{tick:tick,sequence:1},kind:kind,system:"world",fields:[]};
}
fn registry()->Option<t.Registry> {
    let story=t.Story{id:"k",kind:"questlet",entry:"flight",rules:[t.on("k","start",source("jump"))]};
    return t.register([t.Document{id:"book",stories:[story]}],0.1f64,[],[]).fold(fn(r)=>r,fn(issue)=>None);
}
fn landing()->life.Objective {
    return life.Objective{watch:None,id:"land",title:"Landing",optional:false,options:[],evidence:Some(source("land"))};
}
fn choice()->life.Objective {
    let options=[life.OptionLabel{id:"west",title:"West"},life.OptionLabel{id:"east",title:"East"}];
    return life.Objective{watch:None,id:"path",title:"Choose",optional:true,options:options,evidence:None};
}
fn drift()->life.Exit {
    return life.Exit{failed:[],id:"drift",automatic:true,choices:[],requires:[],stage:"",outcome:"away"};
}
fn home()->life.Exit {
    return life.Exit{..drift(),id:"return",automatic:false,outcome:"home",choices:[life.Choice{objective:"path",option:"west"}]};
}
fn flight()->life.Stage {
    return life.Stage{id:"flight",mode:"intervene",seconds:0.15f64,objectives:[landing(),choice()],exits:[home(),drift()]};
}
fn script(step:life.Stage)->life.Script {
    let endings=[life.Ending{id:"home",status:"completed"},life.Ending{id:"away",status:"failed"}];
    return life.Script{story:"book/k",entry:"flight",manual:false,steps:[step],endings:endings};
}
fn program(d:life.Script)->life.Program {
    return life.compileScript(d,0.1f64,[],registry()).fold(fn(p)=>p,fn(e)=>life.Program{script:d,policies:[],gates:t.empty()});
}
fn chooseHome()->life.Command {
    return life.Command{action:"story-choose",stage:"flight",visit:1,id:"return",value:"",reason:"pilot"};
}
fn west()->life.Command {return life.Command{..chooseHome(),action:"story-select",id:"path",value:"west"};}
fn move(p:life.Program,row:life.Flow,tick:u32,commands:List<life.Command>)->life.Response {
    let item=event(choose(tick==1,"jump",choose(tick==3,"land","wait")),tick);
    let starts=t.advance(p.gates,t.initial(p.gates,[]),[item],tick,[]).starts;
    return life.advanceScript(p,row,starts,[item],commands,tick).fold(fn(r)=>r,fn(e)=>life.Response{credit:None,state:life.initialFlow(p),notices:[]});
}
fn opening(p:life.Program)->life.Response {
    let start=move(p,life.initialFlow(p),1,[]);
    let before=move(p,start.state,2,[chooseHome()]);
    return move(p,before.state,3,[]);
}
fn reasons(r:life.Response)->List<String> {return r.notices.map(fn(item)=>item.reason);}
fn kinds(r:life.Response)->List<String> {return r.notices.map(fn(item)=>item.kind);}
fn test_registered_activation_and_objective_lookup()->Bool {
    let p=program(script(flight()));
    let before=life.initialFlow(p);
    let start=move(p,before,1,[]);
    let pending=life.ObjectiveInfo{progress:None,story:"book/k",stage:"flight",visit:1,objective:"land",tick:1,enteredAt:1,
        title:"Landing",required:true,status:"pending",kind:"",result:None};
    let active=life.Summary{story:"book/k",status:"active",since:1,reason:"automatic-activation",outcome:"",row:start.state};
    return life.inspect(before)==None && life.inspect(start.state)==Some(active) &&
        kinds(start)==["story-transition","story-transition","story-started","story-stage-entered"] &&
        reasons(start)==["trigger-matched","automatic-activation","","automatic-activation"] &&
        life.objective(p,start.state,"land",1)==Ok(life.Query{status:"ok",reason:"",value:Some(pending)}) &&
        life.objective(p,start.state,"wrong",1)==Ok(life.Query{status:"missing",reason:"objective is absent from the active stage",value:None}) &&
        life.objective(p,start.state,"bad/id",1)==Err("Story objective needs a document/story and objective ID") &&
        reasons(move(p,start.state,2,[chooseHome()]))==["intervention-window-pending"];
}
fn openDecision(d:life.Decision)->Bool {
    return d.status=="open" && d.selectable && d.remainingTicks==2 && d.window.openedAt==3 && d.choices==[choice()] &&
        d.branches.map(fn(b)=>b.exit.id)==["drift","return"] && d.branches.map(fn(b)=>b.selectable)==[true,false] &&
        d.branches.map(fn(b)=>b.pending)==[[],["path"]];
}
fn test_confirmed_event_opens_intervention_before_player_choices()->Bool {
    let p=program(script(flight()));
    let opened=opening(p);
    let item=life.Resolution{credit:None,sample:None,objective:"land",result:"completed",reason:"evidence-confirmed",tick:3,option:"",event:Some(event("land",3))};
    let completed=life.ObjectiveInfo{progress:None,story:"book/k",stage:"flight",visit:1,objective:"land",tick:3,enteredAt:1,
        title:"Landing",required:true,status:"completed",kind:"",result:Some(item)};
    return kinds(opened)==["story-objective-resolved","story-decision-opened"] &&
        life.decision(p,opened.state).fold(fn(d)=>openDecision(d),fn(unit)=>false) &&
        life.objective(p,opened.state,"land",3)==Ok(life.Query{status:"ok",reason:"",value:Some(completed)}) &&
        move(p,opened.state,4,[chooseHome()]).notices.map(fn(n)=>n.pending)==[["path"]];
}
fn test_player_selection_ends_story_and_preserves_choice_receipt()->Bool {
    let p=program(script(flight()));
    let picked=move(p,opening(p).state,4,[west(),chooseHome()]);
    let summary=life.Summary{story:"book/k",status:"completed",since:4,reason:"pilot",outcome:"home",row:picked.state};
    let selected=life.Resolution{credit:None,sample:None,objective:"path",result:"completed",tick:4,reason:"pilot",option:"west",event:None};
    return kinds(picked)==["story-objective-resolved","story-branch-chosen","story-transition"] &&
        life.inspect(picked.state)==Some(summary) && picked.state.history.map(fn(h)=>h.by)==["player"] &&
        picked.state.history.map(fn(h)=>h.current.results.drop(1))==[[selected]] &&
        life.objective(p,picked.state,"land",4)==Ok(life.Query{status:"missing",reason:"story has no active stage",value:None}) &&
        reasons(move(p,picked.state,5,[chooseHome()]))==["story-not-active"];
}
fn test_elapsed_window_rejects_last_command_then_fails_story()->Bool {
    let p=program(script(flight()));
    let idle=move(p,opening(p).state,4,[]);
    let elapsed=move(p,idle.state,5,[chooseHome()]);
    let summary=life.Summary{story:"book/k",status:"failed",since:5,reason:"intervention-window-elapsed",outcome:"away",row:elapsed.state};
    return idle.notices==[] && life.decision(p,idle.state).fold(fn(d)=>d.remainingTicks==1,fn(unit)=>false) &&
        kinds(elapsed)==["story-decision-elapsed","story-progress-rejected","story-branch-chosen","story-transition"] &&
        reasons(elapsed)==["","intervention-window-closed","intervention-window-elapsed","intervention-window-elapsed"] &&
        life.inspect(elapsed.state)==Some(summary) && elapsed.state.history.map(fn(h)=>h.by)==["fallback"] &&
        elapsed.state.history.map(fn(h)=>h.current.window.closedAt)==[5] && elapsed.state.history.map(fn(h)=>h.skipped)==[["path"]];
}
fn invalid(step:life.Stage)->Bool {
    return life.compileScript(script(step),0.1f64,[],registry()).fold(fn(p)=>false,fn(issue)=>true);
}
fn test_invalid_policies_options_and_handwritten_evidence_are_rejected()->Bool {
    let p=program(script(flight()));
    let forged=life.Command{..west(),action:"story-objective",id:"land",value:"completed"};
    let invalidChoice=life.Choice{objective:"path",option:"north"};
    return invalid(life.Stage{..flight(),seconds:0f64}) && invalid(life.Stage{..flight(),exits:[home()]}) &&
        invalid(life.Stage{..flight(),exits:[drift(),life.Exit{..home(),choices:[invalidChoice]}]}) &&
        invalid(life.Stage{..flight(),objectives:[landing(),life.Objective{..choice(),optional:false}]}) &&
        life.checkAction(p,forged)=="Story objective requires world evidence to complete: land" &&
        life.checkAction(p,life.Command{..forged,id:"path"})=="Use story-select to complete a choice objective" &&
        life.checkAction(p,life.Command{..west(),value:"north"})=="Story choice requires a known option on a choose objective" &&
        life.checkAction(p,life.Command{..west(),reason:"   "})=="Story progress needs enabled stage progression and a reason";
}

fn transition(status:String)->life.Command {
    return life.Command{..chooseHome(),action:"story-transition",id:"",value:status,stage:"",visit:0,reason:"pause"};
}
fn test_suspended_window_consumes_only_active_ticks()->Bool {
    let p=program(script(flight()));
    let start=move(p,life.initialFlow(p),1,[]).state;
    let waiting=move(p,start,2,[]).state;
    let paused=move(p,waiting,3,[transition("suspended")]).state;
    let refused=move(p,paused,4,[chooseHome()]);
    let active=move(p,refused.state,5,[transition("active")]).state;
    let idle=move(p,active,6,[]).state;
    let final=move(p,idle,7,[]);
    return life.decision(p,paused).fold(fn(d)=>d.status=="suspended" && !d.selectable,fn(unit)=>false) &&
        reasons(refused)==["story-not-active"] && active.current.window==life.Window{openedAt:3,elapsedTicks:0,closedAt:0} &&
        idle.current.window.elapsedTicks==1 && final.state.history.map(fn(h)=>h.current.window.closedAt)==[7] &&
        kinds(final)==["story-decision-elapsed","story-branch-chosen","story-transition"];
}
fn guard()->life.Script {
    let condition=t.Test{op:"gte",expected:t.number("/tick",1f64)};
    let watch=life.Watch{kind:"protect",field:"world/transfers",seconds:0.15f64,tests:[condition]};
    let safe=life.Objective{watch:Some(watch),id:"safe",title:"Stay safe",optional:false,options:[],evidence:None};
    let violation=life.Exit{..drift(),id:"a",failed:["safe"]};
    let success=life.Exit{..drift(),id:"b",outcome:"home"};
    return script(life.Stage{id:"flight",mode:"autonomous",seconds:0f64,objectives:[safe],exits:[success,violation]});
}
fn protection()->life.Program {
    return life.compileWithQueries(guard(),0.1f64,[],registry(),["world/transfers"]).fold(fn(p)=>p,fn(e)=>program(script(flight())));
}
fn observe(p:life.Program,row:life.Flow,tick:u32,value:f64)->life.Flow {
    let sample=t.Probe{field:"world/transfers",values:[t.number("/tick",value)]};
    let probes:List<t.Probe>=if value<0f64 {[]} else {[sample]};
    return life.advanceWithQueries(p,row,[],[],[],probes,tick).fold(fn(r)=>r.state,fn(e)=>life.initialFlow(p));
}
fn test_missing_probe_clears_progress_and_hold_restarts_at_four()->Bool {
    let p=protection();
    let start=move(p,life.initialFlow(p),1,[]).state;
    let tracking=observe(p,start,2,2f64);
    let gap=observe(p,tracking,3,-1f64);
    let restart=observe(p,gap,4,4f64);
    let holding=observe(p,restart,5,5f64);
    let final=observe(p,holding,6,6f64);
    let interval=life.Interval{objective:"safe",since:4,tick:5};
    let pending=life.ObjectiveInfo{story:"book/k",stage:"flight",visit:1,objective:"safe",tick:5,enteredAt:1,
        title:"Stay safe",required:true,status:"pending",kind:"protect",result:None,progress:Some(interval)};
    return tracking.current.progress==[life.Interval{objective:"safe",since:2,tick:2}] && gap.current.progress==[] &&
        life.objective(p,holding,"safe",5)==Ok(life.Query{status:"ok",reason:"",value:Some(pending)}) &&
        final.history.map(fn(h)=>h.branch)==["b"] && final.history.map(fn(h)=>h.current.progress)==[[]] &&
        final.history.map(fn(h)=>h.current.results.map(fn(v)=>v.sample.fold(fn(s)=>s.interval,fn(unit)=>None)))==
            [[Some(life.Interval{objective:"safe",since:4,tick:6})]] &&
        life.inspect(final).fold(fn(r)=>r.status=="completed" && r.since==6 && r.outcome=="home",fn(unit)=>false);
}
fn test_violated_protection_uses_failed_branch_and_sample_without_interval()->Bool {
    let p=protection();
    let start=move(p,life.initialFlow(p),1,[]).state;
    let gap=observe(p,observe(p,start,2,2f64),3,-1f64);
    let failed=observe(p,gap,4,0f64);
    let value=t.Probe{field:"world/transfers",values:[t.number("/tick",0f64)]};
    let violation=life.Resolution{credit:None,sample:Some(life.Sample{probe:value,interval:None}),objective:"safe",result:"failed",
        tick:4,reason:"condition-violated",option:"",event:None};
    return life.compileScript(guard(),0.1f64,[],registry()).fold(fn(v)=>false,fn(e)=>true) &&
        failed.history.map(fn(h)=>h.branch)==["a"] && failed.history.map(fn(h)=>h.current.results)==[[violation]] &&
        life.inspect(failed).fold(fn(r)=>r.status=="failed" && r.since==4 && r.outcome=="away",fn(unit)=>false);
}

fn manualProgram()->life.Program {
    let loop=life.Exit{..drift(),id:"loop",automatic:false,outcome:"",stage:"flight"};
    let finish=life.Exit{..home(),id:"home",choices:[]};
    let land=life.Objective{..landing(),evidence:None};
    let step=life.Stage{..flight(),mode:"player",seconds:0f64,objectives:[land],exits:[finish,loop]};
    return program(life.Script{..script(step),manual:true});
}
fn test_manual_offer_required_objective_and_stale_loop_visit()->Bool {
    let p=manualProgram();
    let offer=move(p,life.initialFlow(p),1,[]);
    let launch=life.Command{..transition(""),action:"story-start",reason:"depart"};
    let start=move(p,offer.state,2,[launch]);
    let mark=life.Command{..west(),action:"story-objective",id:"land",value:"completed"};
    let skip=life.Command{..mark,value:"skipped"};
    let attempt=move(p,start.state,3,[skip,life.Command{..chooseHome(),id:"home"}]);
    let loop=life.Command{..chooseHome(),id:"loop"};
    let result=move(p,attempt.state,4,[mark,mark,loop,mark]);
    return life.inspect(offer.state).fold(fn(v)=>v.status=="available" && v.since==1,fn(unit)=>false) &&
        reasons(start)==["depart","","depart"] && reasons(attempt)==["objective-required","objectives-pending"] &&
        reasons(result)==["pilot","objective-already-resolved","pilot","pilot","stale-stage-visit"] &&
        result.state.current.visit==2 && result.state.current.results==[] && result.state.current.enteredAt==4 &&
        life.inspect(result.state).fold(fn(v)=>v.status=="active" && v.since==2 && v.reason=="depart",fn(unit)=>false);
}

fn valid(p:life.Program,row:life.Flow,tick:u32)->Bool {
    return life.validateStages(p,row,tick,1,[]);
}
fn test_visit_validation_rechecks_policy_proof_target_and_omissions()->Bool {
    let p=program(script(flight()));
    let idle=move(p,opening(p).state,4,[]);
    let row=move(p,idle.state,5,[]).state;
    let forgedProof=row.history.map(fn(v)=>life.Closure{..v,proof:life.proof("intervene","player")});
    let forgedTarget=row.history.map(fn(v)=>life.Closure{..v,target:life.targetOf(home())});
    let forgedSkipped=row.history.map(fn(v)=>life.Closure{..v,skipped:[]});
    return life.proof("","player")==None && valid(p,idle.state,4) && valid(p,row,5) &&
        !valid(p,life.Flow{..row,history:forgedProof},5) && !valid(p,life.Flow{..row,history:forgedTarget},5) &&
        !valid(p,life.Flow{..row,history:forgedSkipped},5);
}
fn test_stage_validation_rechecks_intervals_and_nested_event_samples()->Bool {
    let p=program(script(flight()));
    let row=opening(p).state;
    let forged=row.current.results.map(fn(r)=>life.Resolution{..r,event:Some(event("jump",3))});
    let invalidCurrent=life.Current{..row.current,results:forged};
    let q=protection();
    let tracking=observe(q,move(q,life.initialFlow(q),1,[]).state,2,2f64);
    let continued=observe(q,tracking,3,3f64);
    let complete=observe(q,continued,4,4f64);
    let wrong=life.Current{..tracking.current,progress:[life.Interval{objective:"safe",since:1,tick:2}]};
    return valid(p,row,3) && !valid(p,life.Flow{..row,current:invalidCurrent},3) &&
        valid(q,tracking,2) && valid(q,complete,4) && !valid(q,life.Flow{..tracking,current:wrong},2) &&
        life.clearProgress(tracking.current).progress==[];
}
fn test_window_description_and_rejection_of_stale_proofs()->Bool {
    let p=program(script(flight()));
    let policy=life.policyFor(p,"flight");
    let current=opening(p).state.current;
    let info=life.describeWindow(policy,current.window);
    let tooLate=life.Current{..current,window:life.Window{openedAt:3,elapsedTicks:2,closedAt:4}};
    let closed=life.Window{openedAt:3,elapsedTicks:2,closedAt:5};
    return info.windowTicks==2 && info.remainingTicks==2 && life.blocker(policy,current)=="" &&
        life.advanceDecision(policy,closed,6,true)==None && life.enter("flight",1,1).visit==1 &&
        !life.validDecision(policy,tooLate,5,true,life.proof("intervene","fallback"),"intervention-window-elapsed") &&
        !life.validDecision(policy,current,3,false,life.proof("intervene","player"),"");
}

fn test_decision_policy_compilation_and_closed_visit_report()->Bool {
    let p=program(script(flight()));
    let policies=[life.DecisionPolicy{stage:"flight",mode:"intervene",seconds:0.15f64,windowTicks:2}];
    let idle=move(p,opening(p).state,4,[]);
    let ended=move(p,idle.state,5,[chooseHome()]).state;
    let report=life.inspectDecisions([p],[ended],"book/k");
    let huge=life.Stage{..flight(),seconds:1000001f64};
    let absent=life.Stage{..flight(),id:"lobby",mode:"",seconds:0f64};
    return life.compileDecisions([absent,flight()],0.1f64)==Ok(policies) &&
        life.compileDecisions([huge],0.1f64)==Err("Story intervention duration exceeds the world tick budget") &&
        life.inspectDecisions([p],[],"book/z")==Err("Unknown story decision book/z") &&
        report.fold(fn(rows)=>rows.map(fn(v)=>v.policies)==[policies] && rows.map(fn(v)=>v.lifecycle)==["failed"] &&
            rows.map(fn(v)=>v.current)==[None] && rows.map(fn(v)=>v.last.fold(fn(c)=>c.by,fn(unit)=>""))==["fallback"],fn(e)=>false);
}
