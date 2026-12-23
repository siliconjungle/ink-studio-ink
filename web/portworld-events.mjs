export function events(I,{original,check,record,id}){
  const freeze=value=>original('KIT.procedural.data.freeze')(value);
  const main={version:1,lineage:[{branch:'main',fromTick:0}]};
  const eventId=value=>typeof value==='string'&&I.parse_event(value).valid;
  function tickOf(value){
    if(typeof value==='string'){
      const parsed=I.parse_event(value);
      if(parsed.valid)return parsed.tick;
    }
    // Public callers may also supply arbitrary Number-compatible prefixes.
    return Number(value.split('.')[0]);
  }
  function branchAt(stream,tick){
    if(stream==null)return 'main';
    const {lineage}=stream;
    const index=I.branch(lineage.map(row=>+row.fromTick),+tick);
    return lineage[index]?.branch??'main';
  }
  function stream(previous,tick,name){
    check(name===undefined||id(name),'Invalid event branch ID');
    const state=previous===undefined?main:previous;
    const error='Invalid saved event branch lineage';
    check(state?.version===1&&Array.isArray(state.lineage)&&state.lineage.length>0&&
      state.lineage.every(row=>id(row?.branch)&&Number.isSafeInteger(row.fromTick)),error);
    const {lineage}=state;
    const {valid,replace,next}=I.lineage(lineage.map(row=>row.fromTick),+tick);
    check(valid,error);
    if(name===undefined||name===lineage.at(-1).branch)return freeze(state);
    return freeze({version:1,lineage:[...(replace?lineage.slice(0,-1):lineage),{branch:name,fromTick:next}]});
  }
  const qualified=value=>typeof value==='string'&&value.split('/').every(id);
  function subjects(kind,detail){
    const rows=[];
    function add(role,kind,id){
      if(qualified(role)&&qualified(kind)&&qualified(id))rows.push({role,kind,id});
    }
    for(const table of [detail.subjects,detail.fact?.subjects]){
      if(Array.isArray(table))for(const item of table)add(item?.role??'subject',item?.kind,item?.id);
      else if(record(table))for(const [role,item] of Object.entries(table))add(role,item?.kind,item?.id);
    }
    for(const key of ['entity','body','agent','actor','place','site','item','faction'])add(key,key,detail[key]);
    for(const [key,value] of Object.entries(detail.fact?.at??{}))if(key==='entity'||key==='place')add(key,key,value);
    add('agent','agent',detail.order?.agent??detail.assignment?.agent);
    if(kind==='transfer'){
      add('from','account',detail.from);
      add('to','account',detail.to);
    }
    return I.subjects(rows);
  }
  function context(row,world,stream,options={}){
    const {detail=row,command,causalParents=[],lifecycle}=options;
    const {tick,id:local,kind}=row,branch=branchAt(stream,tick);
    const story=id(detail.document)&&id(detail.story)?detail.document+'/'+detail.story:
      [detail.story,detail.incident,detail.candidate].find(key=>qualified(key)&&key.split('/').length===2)??null;
    const current=story&&lifecycle?.[story]?.flow?.current;
    const stage=story?(id(detail.stage)&&(!current||detail.visit!==undefined)?detail.stage:current?.stage??null):null;
    const visit=story?(Number.isSafeInteger(detail.visit)?detail.visit:current?.visit??null):null;
    const candidates=new Set();
    const add=value=>{if(typeof value==='string')candidates.add(value)};
    const evidence=detail.evidence??detail.source?.evidence;
    if(evidence?.kind==='event'&&Array.isArray(evidence.events))evidence.events.forEach(add);
    if(Array.isArray(detail.fact?.causes))detail.fact.causes.forEach(cause=>add(cause?.id));
    if(Array.isArray(detail.causes))detail.causes.forEach(cause=>add(typeof cause==='string'?cause:cause?.id));
    if(record(detail.learning?.via))Object.values(detail.learning.via).forEach(add);
    for(const value of [detail.receipt?.event?.id,detail.custody?.source?.id,detail.custody?.previous,
      detail.memory?.source,detail.visit?.source?.id,detail.change?.source?.id,
      kind==='event-action-scheduled'?detail.trigger:undefined,command?.source])add(value);
    const causes=I.causes([...candidates],typeof local==='string'?local:'').map(id=>({
      type:'event',world,branch:branchAt(stream,tickOf(id)),id
    }));
    if(command){
      const {index,action,id}=command;
      causes.push({type:'command',world,branch,tick,index,action,...(id!==undefined&&{id})});
    }
    for(const id of new Set(causalParents)){
      if(id==='omitted')causes.push({type:'omitted'});
      else if(typeof id==='string'&&/^c\.\d+\.\d+$/.test(id))
        causes.push({type:'trace',world,branch:branchAt(stream,Number(id.split('.')[1])),id});
    }
    return {version:1,world,branch,story,stage,visit,subjects:subjects(kind,detail),causes};
  }
  function read(row,world,stream){
    const {id,tick,kind,system,eventContext,...payload}=row;
    return freeze({...(eventContext?.version===1?eventContext:context(row,world,stream)),id,tick,kind,system,payload});
  }
  return {eventId,tickOf,branchAt,stream,context,read};
}
