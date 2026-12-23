// Adapted from pu23d, pu23f and pu23i. Host maps retain seat, scope and story identities.
export function incidents(I,K){
  const W=K.world,Q=W.query,{check,equal,record,own}=W.data,{freeze}=K.procedural.data;
  const isStoryId=value=>typeof value==='string'&&/^[a-z][a-z0-9_.-]{0,99}$/i.test(value)&&
    !['constructor','prototype','__proto__'].includes(value);
  const algorithm='weighted-ticket-v1';
  const compareId = (a,b) => a<b?-1:a>b?1:0;
  const before = (a,b) => I.difference(a.queuedAt,b.queuedAt)||compareId(a.candidate,b.candidate);
  const status = (ready,weight) => I.eligibility(!!ready,weight===0);

  function draw(seed,pool,tick,totalWeight,stream=algorithm) {
    const ceiling = I.ceiling(+totalWeight);
    for (let attempt=0;attempt<128;attempt++) {
      const text=JSON.stringify([stream,seed,pool,tick,attempt]);
      const word=I.drawWord(Array.from({length:text.length},(_,i)=>text.charCodeAt(i)));
      if(I.precedes(word,ceiling))return {attempt,word,ticket:I.ticket(word,+totalWeight)};
    }
    throw Error('Incident selection exceeded its draw budget for '+pool);
  }

  function decide(seed,pool,tick,rows) {
    let totalWeight = 0;
    const eligible = [];
    const candidates = [...rows].sort(before).map(row=>{
      if (row.status!=='eligible') return row;
      const next = {...row,tickets:{from:totalWeight,to:I.advance(totalWeight,row.weight)}};
      totalWeight = next.tickets.to;
      eligible.push(next);
      return next;
    });
    if (!eligible.length) return null;
    check(I.validWeight(totalWeight),'Invalid incident selection weight total');
    const sample = eligible.length===1?null:draw(seed,pool,tick,totalWeight);
    const chosen = sample===null?eligible[0]:eligible.find(row=>I.precedes(sample.ticket,row.tickets.to));
    return freeze({algorithm,seed,pool,tick,candidates,totalWeight,draw:sample,winner:chosen.candidate,
      reason:sample===null?'only-eligible-candidate':'seeded-weighted-draw'});
  }

  function select(seed,tick,rows,policyFor,canSelect) {
    const pools = new Map(), selections = new Map();
    for (const {candidate,queuedAt,status:state} of rows) {
      const policy = policyFor(candidate);
      if (!policy) continue;
      const {pool,weight} = policy;
      if (!pools.has(pool)) pools.set(pool,[]);
      pools.get(pool).push({candidate,queuedAt,weight,status:status(state==='ready'&&canSelect(candidate),weight)});
    }
    for (const [pool,candidates] of pools) {
      const receipt = decide(seed,pool,tick,candidates);
      if (receipt) selections.set(receipt.winner,receipt);
    }
    return selections;
  }

  function validate(state,seed,policyFor,cooldownAt,canSelect) {
    const rows = Object.values(state), draws = new Set();
    for (const row of rows) {
      if (!Object.hasOwn(row,'selection')) continue;
      const {selection,candidate,terminal} = row, policy = policyFor(candidate);
      const message = 'Invalid saved incident selection for '+candidate;
      check(row.status==='dispatched'&&policy&&record(selection)&&selection.winner===candidate&&
        selection.tick===terminal.tick&&selection.pool===policy.pool&&selection.reason===terminal.reason&&
        Array.isArray(selection.candidates),message);
      const {pool,tick} = selection, seat = pool+'/'+tick;
      check(!draws.has(seat),'Multiple saved incident selections for '+seat);
      draws.add(seat);
      // These are the pool members still pending after explicit selections at this tick.
      const members = rows.filter(item=>policyFor(item.candidate)?.pool===pool&&I.pending(+item.queuedAt,+tick,+item.expiresAt)&&
        (!item.terminal||item.terminal.tick>tick||item===row)).sort(before);
      check(selection.candidates.length===members.length,message);
      const inputs = members.map((item,index)=>{
        const saved = selection.candidates[index], {weight} = policyFor(item.candidate);
        const blocked = !canSelect(item.candidate,tick)||
          (item.report.tick===tick?item.cooldown:cooldownAt(item.candidate,tick))?.ready===false;
        const canChange = item.report.tick!==tick||item.report.ready&&item.pressure?.ready===false;
        check(record(saved)&&saved.candidate===item.candidate&&saved.queuedAt===item.queuedAt&&saved.weight===weight&&
          I.validStatus(blocked,saved.status==='blocked',!!canChange,
            saved.status===status(canChange||item.report.ready&&!blocked,weight)),message);
        return {candidate:item.candidate,queuedAt:item.queuedAt,weight,status:saved.status};
      });
      check(equal(selection,decide(seed,pool,tick,inputs)),message);
    }
  }

  function inspectSelection(state,tick,args) {
    const fields = ['pool','winner'];
    check(record(args)&&Object.keys(args).every(key=>fields.includes(key))&&
      (args.pool===undefined||isStoryId(args.pool))&&(args.winner===undefined||
        typeof args.winner==='string'&&args.winner.split('/').length===2&&args.winner.split('/').every(isStoryId)),
      'Invalid incident selection filters');
    const selections = Object.values(state??{}).flatMap(row=>{
      const receipt = row.selection;
      return receipt&&I.filterRow(args.pool===undefined||args.pool===receipt.pool,
        args.winner===undefined||args.winner===receipt.winner)?[receipt]:[];
    }).sort((a,b)=>I.difference(a.tick,b.tick)||compareId(a.pool,b.pool));
    return Q.ok({tick,selections});
  }

  const cooldownScopes=['location','character','faction','family'];
  const cooldownId=value=>typeof value==='string'&&value.length<=512&&value.split('/').every(isStoryId);
  function duration(seconds,dt){
    const count=I.duration(+seconds,+dt);
    check(I.tickBudget(count,W.runtime.maxTick),'Incident cooldown exceeds the world tick budget');
    return I.later(1,count);
  }
  const scopes = ['world',...cooldownScopes];
  const scopeKey = (scope,id) => id===undefined?scope:scope+'/'+id;

  function compile(documents,dt) {
    const entries = [];
    for (const document of documents) for (const [story,definition] of Object.entries(document.stories)) {
      const raw = definition.lifecycle?.cooldown;
      if (!raw) continue;
      const ids = Object.fromEntries(cooldownScopes.filter(scope=>raw.scopes?.[scope])
        .map(scope=>[scope,[...raw.scopes[scope]].sort()]));
      const ticks = Object.fromEntries(scopes.filter(scope=>raw.for?.[scope]!==undefined).map(scope=>
        [scope,duration(raw.for[scope],dt)]));
      entries.push([document.id+'/'+story,{scopes:ids,ticks,on:raw.on??['completed','failed']}]);
    }
    if (!entries.length) return null;
    return freeze(Object.fromEntries(entries.sort(([a],[b])=>a<b?-1:a>b?1:0)));
  }

  function windows(policy,source,change,tick) {
    if (!change || !policy.on.includes(change.to)) return [];
    const from = I.advance(change.tick,1);
    if (tick!==undefined&&I.precedes(tick,from)) return [];
    return Object.entries(policy.ticks).flatMap(([scope,ticks])=>{
      const until = I.advance(from,ticks);
      if (tick!==undefined&&tick>=until) return [];
      return (scope==='world'?[undefined]:policy.scopes[scope]).map(id=>
        ({scope,...(id!==undefined&&{id}),source,status:change.to,closedAt:change.tick,from,until}));
    });
  }

  function active(policies,lifecycle,tick) {
    const live = new Map();
    for (const [key,policy] of Object.entries(policies)) {
      for (const row of windows(policy,key,lifecycle[key]?.transitions.at(-1),tick)) {
        const slot = scopeKey(row.scope,row.id), previous = live.get(slot);
        if (!previous||I.precedes(previous.until,row.until)) live.set(slot,row);
      }
    }
    return live;
  }

  function assess(policies,live,key,tick) {
    const ids = policies[key]?.scopes;
    const blocks = [live.get('world'),...Object.entries(ids??{}).flatMap(([scope,values])=>
      values.map(id=>live.get(scopeKey(scope,id))))].filter(Boolean);
    return freeze({tick,ready:!blocks.length,blocks,...(blocks.length&&{readyAt:I.readyAt(blocks.map(row=>row.until))})});
  }

  function publish(policies,lifecycle,tick,emit) {
    for (const [source,policy] of Object.entries(policies)) {
      const change = lifecycle[source]?.transitions.at(-1);
      if (change?.tick!==tick) continue;
      const rows = windows(policy,source,change);
      if (!rows.length) continue;
      const [document,story] = source.split('/');
      emit('story-cooldown-started',{document,story,source,windows:rows});
    }
  }

  function inspectCooldowns(policies,lifecycle,tick,args) {
    check(record(args)&&Object.keys(args).every(key=>['scope','id'].includes(key))&&
      (args.scope===undefined||scopes.includes(args.scope))&&
      (args.id===undefined||cooldownId(args.id)&&args.scope!=='world'),'Invalid incident cooldown filters');
    if (!policies) return Q.missing('World has no incident cooldown policy','missing');
    const rows = [...active(policies,lifecycle,tick).entries()].sort(([a],[b])=>a<b?-1:a>b?1:0).map(([,row])=>row);
    const scheduled = Object.entries(policies).flatMap(([key,policy])=>{
      const change = lifecycle[key]?.transitions.at(-1);
      return change?.tick===tick?windows(policy,key,change):[];
    });
    const matches = row => (args.scope===undefined||row.scope===args.scope)&&(args.id===undefined||row.id===args.id);
    return Q.ok(freeze({tick,active:rows.filter(matches),scheduled:scheduled.filter(matches)}));
  }

  const axes = ['cast','location','family','situation'];
  const compare = (a,b)=>a<b?-1:a>b?1:0;

  function policy(raw,place) {
    if (raw===undefined) return undefined;
    check(record(raw)&&Object.keys(raw).length>0&&Object.entries(raw).every(([axis,count])=>
      typeof count==='number'&&I.window(axis,count)),
    place+' variety needs cast, location, family or situation windows of 1–32 dispatches');
    return Object.fromEntries(axes.filter(axis=>own(raw,axis)).map(axis=>[axis,raw[axis]]));
  }

  function prior(state,tick,limit) {
    return Object.values(state).filter(row=>row.status==='dispatched'&&
      I.prior(row.terminal.tick,tick,row.storyteller?.mode==='manual'))
      .sort((a,b)=>I.difference(b.terminal.tick,a.terminal.tick)||compare(a.candidate,b.candidate)).slice(0,limit)
      .map(row=>({candidate:row.candidate,tick:row.terminal.tick}));
  }

  function matches(axis,identity,other) {
    const value = identity?.[axis], recent = other?.[axis];
    if (!value||!recent) return false;
    return axis==='situation'?equal(value,recent):value.some(id=>recent.includes(id));
  }

  function rank(settings,model,state,eligible,tick) {
    const history = prior(state,tick,Math.max(...Object.values(settings)));
    const identity = key=>model?.identities[key];
    const considered = eligible.map(key=>state[key]).sort(before).map(({candidate})=>{
      const repeated = {}, subject = identity(candidate);
      let total = 0;
      for (const [axis,limit] of Object.entries(settings)) {
        const same = history.slice(0,limit).flatMap((row,index)=>matches(axis,subject,identity(row.candidate))?[index]:[]);
        if (same.length) repeated[axis] = same;
        total = I.advance(total,same.length);
      }
      return {candidate,repeated,score:{situation:repeated.situation?.length??0,total}};
    });
    const priority = (a,b)=>I.priority(a.situation,b.situation,a.total,b.total);
    const best = considered.reduce((min,row)=>!min||priority(row.score,min)<0?row.score:min,null);
    return freeze({tick,history,considered,preferred:considered.filter(row=>priority(row.score,best)===0).map(row=>row.candidate)});
  }

  function deferred(receipt) {
    const preferred = new Set(receipt.preferred);
    return new Set(receipt.considered.filter(row=>!preferred.has(row.candidate)).map(row=>row.candidate));
  }

  function validateVariety(settings,model,state,selectionFor,canSelect,cooldownAt) {
    const decisions = new Map(), rows = Object.values(state);
    for (const row of rows) {
      const receipt = row.variety, message = 'Invalid saved variety decision for '+row.candidate;
      if (!settings||row.storyteller?.mode!=='automatic'||row.anchor) {
        check(receipt===undefined,message);
        continue;
      }
      const {tick} = row.terminal;
      check(record(receipt)&&Array.isArray(receipt.considered)&&receipt.considered.length<=rows.length,message);
      const eligible = new Set(receipt.considered.map(entry=>entry?.candidate));
      const pending = rows.filter(item=>I.pending(+item.queuedAt,+tick,+item.expiresAt)&&
        (!item.terminal||item.terminal.tick>tick||item===row));
      const pendingIds = new Set(pending.map(item=>item.candidate));
      check([...eligible].every(key=>pendingIds.has(key)),message);
      for (const item of pending) {
        const key = item.candidate, current = item.report.tick===tick;
        const cooling = (current?item.cooldown:cooldownAt(key,tick))?.ready===false;
        const possible = canSelect(key)&&I.possible(selectionFor(key)?.weight!==0,cooling,current,!!item.report.ready);
        if (!possible||current&&item.pressure?.ready!==false) check(eligible.has(key)===possible,message);
      }
      const expected = rank(settings,model,state,[...eligible],tick);
      check(equal(receipt,expected)&&expected.preferred.includes(row.candidate),message);
      decisions.set(tick,deferred(expected));
    }
    return decisions;
  }

  function inspectVariety(model,settings,state,tick) {
    if (!model&&!settings) return Q.missing('World has no incident variety data','missing');
    const dispatches = Object.values(state??{}).filter(row=>row.variety).sort((a,b)=>I.difference(a.terminal.tick,b.terminal.tick));
    const last = dispatches.at(-1);
    return Q.ok(freeze({tick,policy:settings??null,identities:model?.identities??{},repeats:model?.repeats??[],
      ...(last&&{last:{winner:last.candidate,...last.variety}})}));
  }

  return {
    incidentSelection:{select,validate,inspect:inspectSelection,before,draw},
    incidentCooldowns:{compile,active,assess,publish,inspect:inspectCooldowns},
    incidentVariety:{policy,rank,validate:validateVariety,inspect:inspectVariety}
  };
}
