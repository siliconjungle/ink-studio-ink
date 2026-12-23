import {numberValue as num} from './numeric-values.mjs';
import {worldData} from './portworld-data.mjs';
import {worldEdits} from './portworld-edits.mjs';
import {queries} from './portworld-queries.mjs';
import {travel} from './portworld-travel.mjs';
import {lifecycle} from './portworld-lifecycle.mjs';
import {controllers} from './portworld-controllers.mjs';

export function installState({ink,provide,original,load}){
  const I=ink('portworld_state');
  const check=(ok,message)=>{if(!ok)throw Error(message)};
  const own=(o,key)=>o!=null&&Object.hasOwn(o,key);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  const fields=(v,keys)=>record(v)&&I.allowed(Object.keys(v),keys);
  const vector=v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite);
  const finite=Number.isFinite;
  const safeKey=s=>typeof s==='string'&&I.safe_key(s);
  const id=s=>typeof s==='string'&&I.identifier(s);
  const data=worldData(I,{check,safeKey,finite});
  const freeze=v=>original('KIT.procedural.data.freeze')(v);
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,lo,hi);
  const bounded=(n,lo,hi)=>typeof n==='number'&&I.bounded(n,lo,hi);
  const adapters={check,own,record,fields,vector,finite,safeKey,id,freeze,integer,bounded,original,load,...data};
  const entities=lifecycle(I,adapters);
  provide('KIT.world.agentTravel.create',travel(I,adapters),{partial:true});
  const q=queries(I,adapters);
  for(const name of ['fromBiome','fromQuery','surfaces'])
    provide('KIT.world.characters.'+name,q[name],{partial:name!=='fromBiome'});
  for(const name of ['boarding','carry'])provide('KIT.world.'+name+'.fromQuery',q[name]);
  const edits=worldEdits(I,adapters);
  provide('KIT.world.apply',edits.apply,{partial:true});
  provide('KIT.world.capture',edits.capture,{partial:true});
  provide('KIT.world.data.prefabParts',edits.prefabParts,{partial:true});
  for(const [name,fn] of Object.entries(controllers(I,adapters)))provide('KIT.world.controllers.'+name,fn,{partial:true});
  provide('KIT.world.entityLifecycle.create',entities.create,{partial:true});
  provide('KIT.world.entityLifecycle.assertAvailable',entities.assertAvailable);
  provide('KIT.world.agentNeeds.create',needs(I,adapters),{partial:true});
}

function needs(I,{record,fields,id,check,own,integer,bounded,selector,equal}){
  const measure=x=>bounded(x,-1e9,1e9);
  function condition(rule,value){
    if(rule===undefined)return true;
    check(record(rule),'Expected a condition');
    if(own(rule,'all')||own(rule,'any')){
      const list=rule.all??rule.any;
      check(Array.isArray(list)&&list.length<=128,'Invalid logical condition');
      return I.logical(own(rule,'all'),list.flatMap(part=>[condition(part,value)]));
    }
    if(own(rule,'not'))return !condition(rule.not,value);
    check(fields(rule,['path','op','value']),'Unknown condition property');
    let actual=value;
    if(rule.path!==undefined)for(const key of selector(rule.path)){
      if(!own(actual,key)){actual=undefined;break}
      actual=actual[key];
    }
    const target=rule.value,op=rule.op??'eq';
    if(op==='exists')return actual!==undefined;
    if(op==='in')return Array.isArray(target)&&target.some(item=>equal(actual,item));
    if(op==='eq'||op==='ne')return equal(actual,target)===(op==='eq');
    check(['lt','lte','gt','gte'].includes(op),'Unknown condition operator '+rule.op);
    return typeof actual==='number'&&typeof target==='number'&&I.compare(op,actual,target);
  }
  return function create({needs,cycle}){
    check(needs===undefined||record(needs)&&Object.keys(needs).length<=32,'Invalid agent needs');
    check(cycle===undefined||integer(cycle,1,10000000),'Invalid activity schedule cycle');
    const meters=new Map(Object.entries(needs??{}).map(([name,row])=>{
      check(id(name)&&fields(row,['min','max','initial','perTick']),'Invalid agent need '+name);
      const {min=0,max=100,initial=min,perTick=0}=row;
      const meter={min,max,initial,perTick};
      check(Object.values(meter).every(Number.isFinite)&&I.meter_valid(meter),'Invalid bounds for agent need '+name);
      return [name,meter];
    }));
    const names=[...meters.keys()],rows=[...meters.values()];
    const defaults=Object.fromEntries(names.map(name=>[name,meters.get(name).initial]));
    let enabled=meters.size>0;
    function validValue(name,value){
      const row=meters.get(name);
      return row&&bounded(value,row.min,row.max);
    }
    function amounts(raw,label){
      check(record(raw)&&Object.entries(raw).every(([key,v])=>meters.has(key)&&measure(v)),'Invalid activity '+label);
      return Object.entries(raw);
    }
    function compile(name,spec){
      const {schedule,needWhen,needPriority,needEffects,needRates,commitment,urgent}=spec;
      if([schedule,needWhen,needPriority,needEffects,needRates,commitment,urgent].every(v=>v===undefined))return null;
      enabled=true;
      check(commitment===undefined||commitment==='finish'&&spec.duration!==undefined,'Invalid activity commitment '+name);
      check(needEffects===undefined||spec.duration!==undefined,'Activity need effects need a duration '+name);
      check(urgent===undefined||typeof urgent==='boolean','Invalid activity urgency '+name);
      check(needWhen===undefined||meters.size>0&&record(needWhen),'Invalid activity need condition '+name);
      condition(needWhen,defaults);
      if(schedule!==undefined){
        check(cycle!==undefined&&Array.isArray(schedule)&&schedule.length>0&&schedule.length<=16,
          'Activity schedule needs a cycle and at least one window '+name);
        for(const range of schedule)check(fields(range,['start','end'])&&Number.isFinite(range.start)&&
          Number.isFinite(range.end)&&I.window_valid(range.start,range.end,cycle),'Invalid activity schedule window '+name);
      }
      return {schedule,needWhen,priority:amounts(needPriority??{},'need priorities'),effects:amounts(needEffects??{},'need effects'),
        rates:new Map(amounts(needRates??{},'need rates')),commitment,urgent};
    }
    function gate(program,values,tick){
      if(!program)return null;
      if(program.schedule&&!I.schedule(program.schedule,tick,cycle).open)return 'outside-schedule';
      return condition(program.needWhen,values)?null:'need-condition';
    }
    function terms(program,values,tick){
      const output={};
      if(program?.schedule){
        const {phase,open}=I.schedule(program.schedule,tick,cycle);
        output.schedule={cycle,phase:num(phase),windows:program.schedule,open};
      }
      if(program?.needWhen)output.need={when:program.needWhen,pass:condition(program.needWhen,values)};
      return output;
    }
    function score(program,values){
      if(!program)return 0;
      return num(I.score(program.priority.map(([key])=>+values[key]),program.priority.map(([,weight])=>weight)));
    }
    function values(overrides={}){
      check(record(overrides)&&Object.entries(overrides).every(([name,v])=>validValue(name,v)),'Invalid initial agent need');
      return {...defaults,...overrides};
    }
    function validate(values,tick){
      return record(values)&&Object.keys(values).length===meters.size&&
        names.every(key=>own(values,key)&&validValue(key,values[key]))&&integer(tick,0,10000000);
    }
    function advance(values,elapsed,active){
      if(!meters.size||elapsed===0)return values;
      const result=I.advance(rows,names.map(key=>+values[key]),names.map(key=>active?.rates.get(key)??0),elapsed);
      return Object.fromEntries(names.map((key,i)=>[key,num(result[i])]));
    }
    function apply(values,program){
      if(!program?.effects.length)return values;
      const effects=program.effects;
      const result=I.apply_effects(effects.map(([key])=>meters.get(key)),effects.map(([key])=>+values[key]),
        effects.map(([,amount])=>amount));
      const next={...values};
      effects.forEach(([key],i)=>{next[key]=num(result[i])});
      return next;
    }
    return {get enabled(){return enabled},hasMeters:meters.size>0,compile,gate,terms,score,values,validate,advance,apply,validValue};
  };
}
