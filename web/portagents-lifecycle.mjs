// Publication and query boundary for pu23b/c/e/i/j. Use dense dimension
// numbers inside Ink, retaining authored names and hold identity in the ABI.
export function lifecycle(I,K){
  const W=K.world,Q=W.query,{equal}=W.data,{freeze}=K.procedural.data;
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const own=(obj,key)=>obj!=null&&Object.hasOwn(obj,key);
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const isStoryId=value=>typeof value==='string'&&/^[a-z][a-z0-9_.-]{0,99}$/i.test(value)&&
    !['constructor','prototype','__proto__'].includes(value);
  const bounded=(n,max)=>typeof n==='number'&&I.validCount(n,max);
  const countOK=n=>bounded(n,256);
  const pressureUnits=n=>bounded(n,1000000);

  function compile(raw,policies) {
    if (raw===undefined&&!Object.values(policies).some(policy=>Object.keys(policy.pressure??{}).length)) return null;
    const config = raw===undefined?{}:raw;
    check(record(config)&&Object.keys(config).every(key=>['commitments','limits'].includes(key)),
      'Invalid incident pressure configuration');
    const {commitments=null,limits={}} = config;
    check((config.commitments===undefined||countOK(commitments))&&record(limits)&&Object.keys(limits).length<=64&&
      Object.entries(limits).every(([id,limit])=>isStoryId(id)&&pressureUnits(limit)),
      'Incident pressure needs a commitment limit from 0 to 256 and up to 64 integer pressure limits');
    const demands = Object.fromEntries(Object.keys(policies).sort().map(key=>[key,policies[key].pressure??{}]));
    const dimensions = [...new Set([...Object.keys(limits),...Object.values(demands).flatMap(Object.keys)])].sort();
    return freeze({commitments,limits,dimensions,demands});
  }

  const limit=(policy,id)=>own(policy.limits,id)?policy.limits[id]:-1;
  function summary({used,limit,remaining,limited}){
    return {used,limit:limited?limit:null,remaining:limited?remaining:null};
  }
  function report(policy,key,tick,count,used){
    const names=Object.keys(policy.demands[key]).sort();
    const result=I.report([{used:count,limit:policy.commitments??-1,requested:1},
      ...names.map(id=>({used:used[id],limit:limit(policy,id),requested:policy.demands[key][id]}))]);
    const request=row=>({...summary(row),requested:row.requested});
    const dimensions=Object.fromEntries(names.map((id,i)=>[id,request(result.rows[i+1])]));
    const blockers=result.blocked.map(i=>i?{kind:'pressure',id:names[i-1]}:{kind:'commitments'});
    return {tick,ready:result.ready,commitments:request(result.rows[0]),dimensions,blockers};
  }
  function ledger(policy,lifecycle){
    const names=policy.dimensions,slots=new Map(names.map((name,i)=>[name,i]));
    const holds=new Map(),demands=[];
    let values;
    function hold(candidate,status){
      check(!holds.has(candidate),'Duplicate incident pressure commitment '+candidate);
      const pressure=policy.demands[candidate];
      holds.set(candidate,{candidate,status,pressure});
      for(const [name,units] of Object.entries(pressure))demands.push({slot:slots.get(name),units});
      values=undefined;
    }
    for(const key of Object.keys(policy.demands)){
      const status=lifecycle?.[key]?.transitions.at(-1).to;
      if(I.live(status??''))hold(key,status);
    }
    const usage=()=>values??=I.usage(names.length,demands);
    function totals(){
      const used=usage();
      return I.report([{used:holds.size,limit:policy.commitments??-1,requested:0},
        ...names.map((name,i)=>({used:used[i],limit:limit(policy,name),requested:0}))]);
    }
    return {totals,session:{
      assess:(key,tick)=>{
        const used=usage();
        return report(policy,key,tick,holds.size,Object.fromEntries(names.map((name,i)=>[name,used[i]])));
      },
      reserve:key=>hold(key,'available'),
      snapshot:()=>{
        const {rows}=totals();
        return {commitments:summary(rows[0]),dimensions:Object.fromEntries(names.map((id,i)=>[id,summary(rows[i+1])])),
          holds:[...holds.values()]};
      }
    }};
  }
  function begin(policy,lifecycle){return ledger(policy,lifecycle).session;}

  function validReport(policy,key,saved,tick) {
    if (!policy) return saved===undefined;
    if (!record(saved)||!countOK(saved.commitments?.used)||!record(saved.dimensions)||
        (policy.commitments!==null&&saved.commitments.used>policy.commitments)) return false;
    const usage = Object.fromEntries(Object.keys(policy.demands[key]).map(id=>[id,
      own(saved.dimensions,id)?saved.dimensions[id]?.used:undefined]));
    return Object.entries(usage).every(([id,value])=>bounded(value,own(policy.limits,id)?policy.limits[id]:256000000))&&
      equal(saved,report(policy,key,tick,saved.commitments.used,usage));
  }

  function validate(policy,lifecycle) {
    check(ledger(policy,lifecycle).totals().within,
      'Saved incident pressure commitments exceed the world budget');
  }

  function inspectPressure(policy,lifecycle,tick) {
    return policy?Q.ok(freeze({tick,...begin(policy,lifecycle).snapshot()})):Q.missing('World has no incident pressure budget','missing');
  }

  function compiler(world,systems) {
    let registry;
    return (raw,deadline,key)=>{
      if (!raw) return undefined;
      let window;
      if (raw.window) {
        const {opensAt,closesBefore,valid}=I.window(+raw.window.from,+raw.window.until,+world.dt,W.runtime.maxTick);
        check(valid,'Anchor window exceeds the world tick budget for '+key);
        check(opensAt<closesBefore,'Anchor window contains no world tick for '+key);
        window = {opensAt,closesBefore};
      }
      check(I.beforeDeadline(window?.opensAt??1,deadline??Infinity),'Story deadline leaves no time for authored anchor '+key);
      if (raw.state) {
        const weather = world.visual?.weatherTracks||world.visual?.environmentPreset;
        registry ??= Q.create({world,...(weather&&{weatherTrackState:{}})},systems);
        check(registry.field(raw.state.field),'Unknown anchor query field '+raw.state.field+' in '+key);
      }
      return { ...(window&&{window}),...(raw.state&&{state:raw.state}) };
    };
  }

  function gate(policy,tick,query) {
    const {window,state} = policy;
    const args=[tick,window?.opensAt??-Infinity,window?.closesBefore??Infinity,!!state];
    const result=I.gate(...args,false);
    if(result.reason!=='anchor-condition-unmet')return result;
    const evidence=W.storyEvidence.observe({state},tick,undefined,query).change?.receipt;
    return evidence?{...I.gate(...args,true),evidence}:result;
  }

  function valid(policy,saved,tick) {
    if (!policy) return saved===undefined;
    if (!record(saved)) return false;
    if (!policy.state||policy.window&&(tick<policy.window.opensAt||tick>=policy.window.closesBefore))
      return equal(saved,gate(policy,tick));
    if (saved.ready===false) return equal(saved,{tick,ready:false,reason:'anchor-condition-unmet'});
    return W.storyEvidence.valid({state:policy.state},saved.evidence,tick,0,false)&&
      equal(saved,{tick,ready:true,reason:'anchor-condition-matched',evidence:saved.evidence});
  }

  function reservation(anchors,state,tick,nextBeat) {
    if (!anchors) return null;
    const entries=Object.entries(anchors);
    const index=I.reservation(entries.map(([key,policy])=>{
      const row=state?.[key];
      return {opens:policy.window?.opensAt??NaN,conditional:!!policy.state,queued:!!row,
        terminal:!!row?.terminal,expires:row?.expiresAt??NaN,scheduled:policy.queueAt!==undefined};
    }),tick,+nextBeat);
    if(index===entries.length)return null;
    const [candidate,policy]=entries[index];
    return {candidate,opensAt:policy.window.opensAt};
  }

  function inspectAnchors(anchors,state,tick,storyteller) {
    if (!anchors) return Q.missing('World has no authored incident anchors','missing');
    const rows = Object.entries(anchors).map(([candidate,policy])=>{
      const row=state?.[candidate];
      const status=I.placement(row?.status??'',!!row,tick,policy.window?.closesBefore??Infinity,policy.worldDeadlineTick??Infinity);
      const blockers=I.blockers(row?.anchor?.ready===false,row?.anchor?.reason??'',row?.report?.ready!==false,
        row?.pressure?.ready!==false,row?.cooldown?.ready!==false);
      return {candidate,policy,status,...(row&&{queuedAt:row.queuedAt,expiresAt:row.expiresAt,gate:row.anchor}),
        ...(row?.terminal&&{terminal:row.terminal}),blockers};
    });
    const next = storyteller?W.storyteller.nextAt(storyteller,W.storyteller.lastAutomatic(state)):null;
    const reserved = storyteller&&(next===null||tick>=next)?
      reservation(anchors,state,tick,W.storyteller.nextAt(storyteller,tick)):null;
    return Q.ok(freeze({tick,reserved,anchors:rows}));
  }

  const format='ink-studio/incident-catalog',id=isStoryId;
  const categories=Object.freeze(['setback','opportunity','visitor','discovery','environmental-change','recovery']);
  const intensityOK=n=>bounded(n,5);
  const statuses = ['registered','waiting','pending','started','available','active','suspended','completed','failed','withdrawn','expired'];

  function withStatus(entry,{lifecycle,triggers,candidates}) {
    const row = lifecycle?.[entry.id], start = triggers?.[entry.id]?.start;
    const change = row?.transitions.at(-1), candidate = candidates?.[entry.id];
    const status=change?.to??I.catalogStatus(!!candidate,candidate?.status==='expired',!!start,
      !!entry.lifecycle,!candidate&&!start&&!entry.lifecycle&&!!Object.keys(entry.triggers).length);
    return {...entry,status,...(start&&{start}),...(change&&{transition:change}),
      ...(candidate&&{candidate:{status:candidate.status,queuedAt:candidate.queuedAt,expiresAt:candidate.expiresAt}})};
  }

  function find(entries,filters={},snapshot) {
    check(record(filters)&&Object.keys(filters).every(key=>['incident','category','tags','minIntensity','maxIntensity','text','status'].includes(key)),
      'Invalid incident catalog filters');
    const {incident,category,tags=[],minIntensity,maxIntensity,text,status} = filters;
    check(incident===undefined||typeof incident==='string'&&incident.split('/').length===2&&incident.split('/').every(id),
      'Incident filter needs a document/story ID');
    check(category===undefined||categories.includes(category)||category==='unclassified','Unknown incident category '+category);
    check(Array.isArray(tags)&&tags.length<=16&&Array.from(tags).every(id)&&new Set(tags).size===tags.length,
      'Incident tag filter needs up to 16 unique tag IDs');
    check((minIntensity===undefined||intensityOK(minIntensity))&&(maxIntensity===undefined||intensityOK(maxIntensity))&&
      (minIntensity===undefined||maxIntensity===undefined||minIntensity<=maxIntensity),'Invalid incident intensity range');
    check(text===undefined||typeof text==='string'&&text.trim()&&text.length<=128,'Invalid incident text filter');
    check(status===undefined||snapshot&&statuses.includes(status),'Invalid incident status filter');
    const needle = text?.trim().toLowerCase();
    const catalog = entries??[], incidents = [], counts = {};
    for (const entry of catalog) {
      const label = entry.category??'unclassified';
      if(!I.matches(incident===undefined||entry.id===incident,category===undefined||label===category,
        tags.map(tag=>entry.tags.includes(tag)),minIntensity!==undefined||maxIntensity!==undefined,
        entry.intensity??-1,minIntensity??0,maxIntensity??5))continue;
      if (needle&&![entry.id,entry.title,entry.summary,label,...entry.tags].some(value=>value?.toLowerCase().includes(needle))) continue;
      const row = snapshot?withStatus(entry,snapshot):entry;
      if (status!==undefined&&row.status!==status) continue;
      incidents.push(row);
      counts[label] = I.increment(counts[label]??0);
    }
    return freeze({format,version:1,categories,total:catalog.length,counts,incidents});
  }

  function deferred(receipt){
    const names=[...new Set([...receipt.preferred,...receipt.considered.map(row=>row.candidate)])];
    const slots=new Map(names.map((name,i)=>[name,i]));
    const indices=I.deferred(receipt.considered.map(row=>slots.get(row.candidate)),
      Array.from(receipt.preferred,name=>slots.get(name)),names.length);
    return new Set(indices.map(i=>names[i]));
  }
  function candidates(policies,state,tick,args){
    check(record(args)&&Object.keys(args).every(key=>key==='incident'),'Invalid incident candidate filter');
    if(args.incident!==undefined&&!own(policies,args.incident))return Q.missing('Unknown queued incident','missing');
    const rows=Object.values(state??{}).sort(W.incidentSelection.before)
      .filter(row=>args.incident===undefined||args.incident===row.candidate);
    const {ready,blocked,closed}=I.partition(rows.map(row=>row.status??''));
    const read=i=>rows[i];
    return Q.ok({tick,ready:ready.map(read),blocked:blocked.map(read),closed:closed.map(read)});
  }
  return {
    incidentPressure:{compile,begin,validReport,validate,inspect:inspectPressure},
    incidentAnchors:{compiler,gate,valid,reservation,inspect:inspectAnchors},
    incidentVariety:{deferred},incidentCatalog:{find},incidentCandidates:{inspect:candidates}
  };
}
