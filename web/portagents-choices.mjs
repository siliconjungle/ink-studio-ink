// Adapted from pu73-influence-choices and pu76-population-model.
import {point,vector} from './geometry-values.mjs';

export function choices(I,Q,id,endpoint){
  const own=(object,key)=>object!=null&&Object.hasOwn(object,key);
  function check(ok,message){if(!ok)throw Error(message);}
  const record=value=>value!==null&&typeof value==='object'&&!Array.isArray(value);
  const keys=(value,names)=>record(value)&&Object.keys(value).every(key=>
    Array.isArray(names)?names.some(name=>typeof name==='string'&&I.equalKey(key,name)):names.includes(key));
  const magnitude=n=>typeof n==='number'&&I.bounded(n,-1e9,1e9);
  const weight=n=>typeof n==='number'&&I.bounded(n,0,1e9);
  const integer=(n,min,max)=>typeof n==='number'&&I.integer(n,min,max);
  function compare(a,b){
    if(typeof a==='string'&&typeof b==='string'){
      for(let i=0;i<a.length&&i<b.length;i++){
        const d=I.order(a.charCodeAt(i),b.charCodeAt(i));
        if(d)return d;
      }
      return I.order(a.length,b.length);
    }
    if(typeof a==='number'&&typeof b==='number')return I.order(a,b);
    return a<b?-1:a>b?1:0;
  }

  function configure(config){
    check(keys(config,['board','profiles','members'])&&id(config.board)&&record(config.profiles)&&
      integer(Object.keys(config.profiles).length,1,128)&&record(config.members)&&
      integer(Object.keys(config.members).length,1,4096),'Invalid agent influence settings');
    const profiles=new Map(Object.entries(config.profiles).map(([name,raw])=>{
      check(id(name)&&keys(raw,['templates','priorityWeight','rewardWeight','distanceCost','minScore','when']),
        'Invalid influence preference '+name);
      const {templates,priorityWeight=1,rewardWeight=1,distanceCost=1,minScore=0,when}=raw;
      check(Array.isArray(templates)&&integer(templates.length,1,128)&&templates.every(id)&&
        new Set(templates).size===templates.length&&[priorityWeight,rewardWeight,distanceCost].every(weight)&&
        magnitude(minScore),'Invalid influence preference '+name);
      Q.condition(when,{});
      return [name,{templates:new Set(templates),priorityWeight,rewardWeight,distanceCost,minScore,when}];
    }));
    const members=Object.entries(config.members).sort(([a],[b])=>compare(a,b)).map(([agent,raw])=>{
      check(id(agent)&&keys(raw,['profile','wallet'])&&profiles.has(raw.profile),'Invalid influence member '+agent);
      if(raw.wallet!==undefined)endpoint(raw.wallet);
      return {agent,profile:profiles.get(raw.profile),wallet:raw.wallet};
    });
    return {board:config.board,members};
  }

  function rank(responders,offers,{maxPairs,cursor,report}){
    const bids=[];
    const count=I.pairs(responders.length,offers.length), start=I.cycle(cursor,0,count), reviewed=I.reviewed(count,maxPairs);
    for(let offset=0;offset<reviewed;offset++){
      const index=I.cycle(start,offset,count), offer=offers[I.offerIndex(index,responders.length)],
        responder=responders[I.cycle(index,0,responders.length)];
      const {profile,row,available,wallet}=responder;
      if(!profile.templates.has(offer.template))continue;
      const distance=I.distance(point(row.position),point(offer.position));
      if(!Number.isFinite(distance)){report(offer,responder,'target-unavailable');continue;}
      const score=I.score(offer.priority,profile.priorityWeight,offer.reward,profile.rewardWeight,distance,profile.distanceCost);
      const reason=available!==true?available:
        I.reject(!!Q.condition(profile.when,responder.context),!!offer.reward&&!wallet,score,profile.minScore);
      if(reason)report(offer,responder,reason,{score,distance});
      else bids.push({offer,responder,score,distance});
    }
    const limited=reviewed<count;
    return {bids,limited,cursor:limited?I.cycle(start,reviewed,count):0};
  }

  const byBid=(a,b)=>I.difference(b.score,a.score)||I.difference(a.distance,b.distance)||I.difference(a.offer.posted,b.offer.posted)||
    compare(a.offer.id,b.offer.id)||compare(a.responder.system,b.responder.system)||compare(a.responder.row.id,b.responder.row.id);

  const order=compare;
  const tick=n=>integer(n,0,10000000);
  const count=n=>integer(n,0,1e9);
  const entries=table=>Object.keys(table).sort(order).map(name=>[name,table[name]]);
  const numbers=bag=>Object.values(bag).reduce((total,n)=>I.accumulate(total,n),0);
  const at=value=>vector(value)||keys(value,['entity','socket'])&&
    I.location(id(value.entity),value.socket===undefined||id(value.socket));
  const actor=value=>keys(value,['system','agent','generation'])&&
    I.actor(id(value.system),id(value.agent),value.generation===undefined||integer(value.generation,1,Number.MAX_SAFE_INTEGER));
  const actorKey=({system,agent,generation})=>I.actorKey(system+'',agent+'',generation+'');

  function table(value,min,max,label){
    check(record(value)&&integer(Object.keys(value).length,min,max)&&Object.keys(value).every(id),
      'Invalid population '+label);
    return entries(value);
  }
  function list(value,max,test){
    return Array.isArray(value)&&integer(value.length,1,max)&&value.every(test)&&new Set(value).size===value.length;
  }

  function definitions(config){
    check(keys(config,['interval','groups','resources','districts','workplaces','households','rules',
      'rosters','maxHouseholds','maxNamed','householdDemand']),'Invalid population configuration');
    const {interval=60,groups,districts,resources={},workplaces={},households={},rules={},rosters=[],
      maxHouseholds=4096,maxNamed=2048,householdDemand={}}=config;
    check(integer(interval,1,36000)&&integer(maxHouseholds,1,16384)&&integer(maxNamed,1,4096)&&
      (Array.isArray(rosters)&&rosters.length===0||list(rosters,128,id)),'Invalid population limits');
    for(const [name,unit] of table(resources,0,32,'resources'))
      check(typeof unit==='string'&&I.units(unit.trim().length,unit.length),'Invalid demand units '+name);

    function demand(raw){
      for(const [name,value] of table(raw,0,32,'demand'))
        check(typeof value==='number'&&I.demand(own(resources,name),value),'Invalid demand resource '+name);
      return raw;
    }
    demand(householdDemand);

    for(const [name,group] of table(groups,1,32,'groups')){
      check(keys(group,['work','demand','after','next'])&&(group.work===undefined||typeof group.work==='boolean')&&
        (group.after===undefined||group.after>0&&tick(group.after))&&
        (group.next===undefined||group.after!==undefined&&id(group.next)&&name!==group.next&&own(groups,group.next)),
        'Invalid population group '+name);
      demand(group.demand??{});
    }
    function cohorts(raw){
      for(const [name,value] of table(raw,0,32,'cohorts'))
        check(own(groups,name)&&count(value),'Invalid population cohort '+name);
      check(count(numbers(raw)),'Household population exceeds capacity');
      return Object.fromEntries(entries(raw).filter(([,value])=>value>0));
    }
    for(const [name,row] of table(districts,1,128,'districts')){
      check(keys(row,['at','capacity','supply'])&&at(row.at)&&count(row.capacity),'Invalid population district '+name);
      for(const [resource,account] of table(row.supply??{},0,32,'supply')){
        check(own(resources,resource),'Unknown district supply resource '+resource);
        endpoint(account);
      }
    }
    for(const [name,row] of table(workplaces,0,256,'workplaces'))
      check(keys(row,['district','at','capacity','groups','from','priority'])&&id(row.district)&&own(districts,row.district)&&
        (row.at===undefined||at(row.at))&&count(row.capacity)&&Number.isFinite(row.priority??0)&&
        (row.groups===undefined||list(row.groups,32,group=>id(group)&&own(groups,group)&&groups[group].work===true))&&
        (row.from===undefined||list(row.from,128,district=>id(district)&&own(districts,district))),
      'Invalid population workplace '+name);

    function person(raw,initial=false){
      check(keys(raw,initial?['group','name','age','stageAge','actor']:['group','name','age','stageAge'])&&
        id(raw.group)&&own(groups,raw.group)&&(raw.name===undefined||typeof raw.name==='string'&&raw.name.length<=256)&&
        tick(raw.age??0)&&integer(raw.stageAge??0,0,raw.age??0)&&
        (raw.actor===undefined||actor(raw.actor)&&rosters.includes(raw.actor.system)), 'Invalid named resident');
    }
    function household(raw,initial=false){
      check(keys(raw,['district','groups','residents','demand'])&&id(raw.district)&&own(districts,raw.district),'Invalid household');
      cohorts(raw.groups??{});
      for(const [,row] of table(raw.residents??{},0,maxNamed,'named residents'))person(row,initial);
      if(raw.demand!==undefined)demand(raw.demand);
    }
    for(const [,row] of table(households,0,maxHouseholds,'households'))household(row,true);

    const fields=new Set();
    for(const [name,row] of table(rules,0,32,'rules')){
      check(keys(row,['kind','district','group','from','rate','count','prefix','to','where','when'])&&
        typeof row.kind==='string'&&I.validRule(row.kind)&&
        (row.district===undefined||id(row.district)&&own(districts,row.district))&&Array.isArray(row.when??[])&&
        (row.when??[]).length<=12,'Invalid population rule '+name);
      if(I.demographic(row.kind)){
        check(id(row.from)&&own(groups,row.from)&&typeof row.rate==='number'&&I.rate(row.rate)&&
          (row.kind==='death'||id(row.group)&&own(groups,row.group))&&(row.kind!=='transition'||row.from!==row.group),
        'Invalid demographic rate '+name);
      }else{
        check(own(districts,row.district)&&count(row.count)&&row.count>0,'Invalid migration rate '+name);
        if(row.kind==='immigrate')
          check(id(row.group)&&own(groups,row.group)&&id(row.prefix??name)&&(row.prefix??name).length<=80,
            'Invalid immigration household prefix '+name);
        if(row.kind==='move')check(id(row.to)&&own(districts,row.to)&&row.to!==row.district,'Invalid migration destination '+name);
      }
      Q.condition(row.where,undefined);
      for(const when of row.when??[]){
        check(keys(when,['field','at','args','when'])&&typeof when.field==='string'&&when.field.length>0&&
          (when.at===undefined||at(when.at))&&(when.args===undefined||record(when.args))&&record(when.when),
          'Invalid population rule condition '+name);
        Q.condition(when.when,undefined);
        fields.add(when.field);
      }
    }

    return {interval,groups,districts,resources,workplaces,households,rules,rosters,maxHouseholds,maxNamed,
      householdDemand,demand,cohorts,person,household,fields};
  }
  return {
    influenceChoices:{configure,rank,byBid,keys,compare},
    populationModel:{definitions,keys,entries,numbers,at,actor,actorKey,order}
  };
}
