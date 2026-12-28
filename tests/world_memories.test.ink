module Studio.WorldMemoryTests;

import "../src/world_memories.ink" as m;

fn keeper()->m.Holder {return m.actor("keeper");}
fn traveller()->m.Holder {return m.actor("crew/A");}
fn store()->m.Policy {
    let visit=m.fading("visit",4f64,[m.effect("trust",3f64),m.effect("fear",-3f64)]);
    let saved=m.durable("rescue",[m.effect("trust",7f64)]);
    let chat=m.fading("chat",3f64,[]);
    return m.compile([visit,saved,chat],2,1).fold(fn(p)=>p,
        fn(issue)=>m.Policy{types:[],axes:[],limit:0,durableLimit:0});
}
fn action(kind:String)->m.Action {return m.action(kind,keeper(),traveller());}
fn write(p:m.Policy,ledger:m.Ledger,kind:String,at:f64,seq:u32)->m.Ledger {
    return m.remember(p,ledger,action(kind),m.event(at,seq)).state;
}
fn invalid(spec:m.Spec)->Bool {return m.compile([spec],1,1).fold(fn(p)=>false,fn(issue)=>true);}
fn test_limits_unique_axes_and_identifiers()->Bool {
    let a=m.effect("a",1f64);
    let spec=m.fading("entry",1f64,[a]);
    return store().axes==["fear","trust"] && invalid(m.fading("visit",0f64,[a])) &&
        invalid(m.durable("visit",[a,a])) && invalid(m.durable("constructor",[a])) &&
        invalid(m.fading("visit",2f64,[m.effect("clock",0f64)])) &&
        invalid(m.fading("visit",2f64,[m.effect("clock",101f64)])) &&
        m.compile([spec],0,1).fold(fn(v)=>false,fn(issue)=>true) &&
        m.compile([spec,spec],1,1).fold(fn(v)=>false,fn(issue)=>true) &&
        m.compile([spec],1,4097).fold(fn(v)=>false,fn(issue)=>true);
}
fn test_directed_decay_keeps_zero_contributors_until_expiry()->Bool {
    let p=store();
    let first=write(p,m.initial(),"visit",1f64,1);
    let both=write(p,first,"visit",1f64,2);
    let last=m.relationship(both,p,4f64,keeper(),traveller());
    let wrong=m.relationship(both,p,1f64,traveller(),keeper());
    let expired=m.begin(both,5f64);
    return m.relationship(both,p,3f64,keeper(),traveller()).fold(fn(r)=>
        r.scores==[m.effect("fear",-2f64),m.effect("trust",2f64)],fn(issue)=>false) &&
        last.fold(fn(r)=>length(r.contributors)==2 && r.status=="known" && m.score(r.scores,"trust")==0f64,fn(issue)=>false) &&
        wrong.fold(fn(r)=>r.status=="unknown" && length(r.contributors)==0,fn(issue)=>false) &&
        expired.expired==2f64 && expired.nextExpiry==0f64 && length(expired.fading)==0 &&
        m.relationship(expired,p,5f64,keeper(),traveller()).fold(fn(r)=>r.status=="unknown",fn(issue)=>false);
}
fn test_retained_partitions_and_numeric_event_order()->Bool {
    let p=store();
    let a=write(p,m.initial(),"visit",3f64,1);
    let b=write(p,a,"rescue",3f64,2);
    let c=write(p,b,"chat",3f64,10);
    let inspection=m.inspect(c,p,4f64,m.all());
    let filtered=m.inspect(c,p,4f64,m.Filter{..m.all(),kind:"visit",limit:0});
    let next=write(p,c,"visit",4f64,1);
    let failed=m.remember(p,next,action("rescue"),m.event(4f64,2));
    let durable=m.begin(next,200f64);
    return inspection.fold(fn(q)=>q.records.map(fn(v)=>v.memory.id.sequence)==[1,2,10] &&
        q.records.map(fn(v)=>v.strength)==[75f64,100f64,67f64],fn(issue)=>false) &&
        filtered.fold(fn(q)=>q.matched==1 && length(q.records)==0,fn(issue)=>false) &&
        next.evicted==1f64 && next.nextExpiry==6f64 && failed.rejected=="durable-capacity" && failed.state==next &&
        durable.expired==2f64 && durable.durable==b.durable && m.validate(p,durable,200f64,[]) &&
        m.relationship(durable,p,200f64,keeper(),traveller()).fold(fn(r)=>m.score(r.scores,"trust")==7f64,fn(issue)=>false);
}
fn test_source_rejection_and_replay_only_dedupes_same_directed_pair()->Bool {
    let p=store();
    let command=m.Action{..action("visit"),source:m.event(1f64,1)};
    let rejected=m.remember(p,m.initial(),command,m.event(1f64,1));
    let first=m.remember(p,rejected.state,command,m.event(1f64,2));
    let duplicate=m.remember(p,first.state,command,m.event(2f64,1));
    let other=m.Action{..command,about:m.actor("crew/B")};
    let second=m.remember(p,duplicate.state,other,m.event(2f64,2));
    let later=m.remember(p,second.state,command,m.event(5f64,1));
    return rejected.rejected=="source-not-earlier" && !rejected.added && first.added &&
        duplicate.state==first.state && !duplicate.added && duplicate.rejected=="" && second.added &&
        later.added && later.state.expired==1f64 && m.validate(p,later.state,5f64,later.state.fading);
}
fn test_save_validation_corroborates_current_tick_and_expiry()->Bool {
    let p=store();
    let a=write(p,m.initial(),"visit",10f64,1);
    let b=write(p,a,"rescue",10f64,2);
    let records=b.fading.concat(b.durable);
    return !m.validate(p,b,10f64,b.durable) && m.validate(p,b,10f64,records) &&
        m.validate(p,b,11f64,[]) && !m.validate(p,b,14f64,[]) &&
        !m.validate(p,m.Ledger{..b,nextExpiry:15f64},11f64,[]) &&
        !m.validate(p,m.Ledger{..b,expired:-1f64},11f64,[]) &&
        !m.validate(p,m.Ledger{..b,fading:a.fading.concat(a.fading)},11f64,[]) &&
        !m.validate(p,m.Ledger{..b,durable:a.fading},11f64,[]);
}
fn test_checked_observation_data_and_subject_requirements()->Bool {
    let schema=[m.Field{name:"count",shape:"integer"},m.Field{name:"person",shape:"id"},m.Field{name:"at",shape:"point"}];
    let observation=m.Spec{..m.fading("news",600f64,[]),schema:schema};
    let typed=m.compile([observation],1,1).fold(fn(p)=>p,fn(issue)=>store());
    let point=m.Datum{name:"at",value:m.Value.Point([1f64,2f64,3f64])};
    let subject=m.Datum{name:"person",value:m.Value.Text("crew/B")};
    let count=m.Datum{name:"count",value:m.Value.Numeric(2f64)};
    let command=m.Action{..action("news"),about:m.nobody(),data:[point,subject,count]};
    let faction=m.Holder{kind:"faction",id:"guild/first"};
    return m.checkAction(typed,command) && m.checkAction(typed,m.Action{..command,holder:faction}) &&
        !m.checkAction(typed,m.Action{..command,holder:m.actor("guild//first")}) &&
        !m.checkAction(typed,m.Action{..command,data:[point,count,count]}) &&
        !m.checkAction(typed,m.Action{..command,data:[point,subject,m.Datum{..count,value:m.Value.Numeric(2.5f64)}]}) &&
        !m.checkAction(store(),m.Action{..action("visit"),about:m.nobody()}) &&
        m.inspect(m.initial(),typed,0f64,m.Filter{..m.all(),limit:8193}).fold(fn(q)=>false,fn(issue)=>true);
}

fn rescueType()->m.TypeInput {
    let schema=[m.Field{name:"point",shape:"point"},m.Field{name:"ok",shape:"boolean"}];
    return m.TypeInput{..m.defaults("rescue"),schema:schema,effects:[m.effect("trust",3f64)]};
}
fn rescuePolicy()->m.Policy {
    return m.compileWorld(Some(m.definition([rescueType()]))).fold(
        fn(row)=>row.fold(fn(p)=>p,fn(unit)=>store()),fn(issue)=>store());
}
fn test_optional_policy_defaults_and_decay_presence()->Bool {
    let permanent=m.TypeInput{..rescueType(),durable:true,decayTicks:Some(0f64)};
    let bad=m.TypeInput{..rescueType(),decayTicks:Some(0f64)};
    let p=rescuePolicy();
    return m.compileWorld(None)==Ok(None) && p.limit==512 && p.durableLimit==128 &&
        p.types.map(fn(row)=>row.decayTicks)==[600f64] &&
        m.compileWorld(Some(m.definition([permanent]))).fold(fn(x)=>false,fn(e)=>true) &&
        m.compileWorld(Some(m.definition([bad]))).fold(fn(x)=>false,fn(e)=>true);
}
fn test_missing_memory_queries_still_check_inputs()->Bool {
    return m.inspectWorld(None,0f64,m.all())==Ok(m.InspectionReply{status:"missing",reason:"World memories are not enabled",value:None}) &&
        m.relationshipWorld(None,0f64,keeper(),traveller())==Ok(m.RelationshipReply{status:"missing",reason:"World memories are not enabled",value:None}) &&
        m.inspectWorld(None,0f64,m.Filter{..m.all(),limit:8193})==Err("Invalid world memory filter") &&
        m.relationshipWorld(None,0f64,m.nobody(),traveller())==Err("Relationship needs a holder and counterpart");
}
fn rescue(x:f64)->m.Action {
    let pt=m.Datum{name:"point",value:m.Value.Point([x,2f64,3f64])};
    let flag=m.Datum{name:"ok",value:m.Value.Flag(true)};
    return m.Action{..action("rescue"),about:m.Holder{kind:"faction",id:"crew/A"},data:[pt,flag]};
}
fn recorded(a:m.Action)->m.Memory {
    return m.Memory{id:m.event(9f64,1),action:a,durable:false,expires:609f64};
}
fn rescued()->m.Store {
    let p=rescuePolicy();
    let next=m.remember(p,m.initial(),rescue(1f64),m.event(9f64,1));
    return m.Store{policy:p,ledger:next.state};
}
fn test_checkpoint_keys_are_unordered_but_points_and_current_receipts_are_exact()->Bool {
    let db=rescued();
    let a=rescue(1f64);
    let swapped=recorded(m.Action{..a,data:a.data.drop(1).concat(a.data.take(1))});
    let changed=recorded(rescue(2f64));
    return db.ledger.fading==[recorded(a)] && m.validate(db.policy,db.ledger,9f64,[swapped]) &&
        !m.validate(db.policy,db.ledger,9f64,[changed]) && !m.validate(db.policy,db.ledger,9f64,[swapped,changed]) &&
        m.validate(db.policy,db.ledger,9f64,[changed,swapped]);
}
fn test_world_queries_decay_and_expiry()->Bool {
    let db=rescued();
    let about=rescue(1f64).about;
    let report=m.inspectWorld(Some(db),309f64,m.all());
    let pair=m.relationshipWorld(Some(db),309f64,keeper(),about);
    let expired=m.Store{..db,ledger:m.begin(db.ledger,609f64)};
    return report.fold(fn(r)=>r.status=="ok" && r.value.fold(fn(v)=>v.records.map(fn(q)=>q.strength)==[50f64],fn(unit)=>false),fn(e)=>false) &&
        pair.fold(fn(r)=>r.value.fold(fn(v)=>v.status=="known" && v.scores==[m.effect("trust",1f64)],fn(unit)=>false),fn(e)=>false) &&
        m.relationshipWorld(Some(expired),609f64,keeper(),about).fold(fn(r)=>r.value.fold(fn(v)=>v.status=="unknown" &&
            v.scores==[m.effect("trust",0f64)],fn(unit)=>false),fn(e)=>false);
}
