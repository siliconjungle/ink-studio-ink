// Dynamic fields and query calls follow pu23l-world-facts, pu23m-world-knowledge
// and the targeted interactions host API. Keep object identity for field reads.
import {numberValue as num} from './numeric-values.mjs';
export function facts(I){
  const own=(value,key)=>value!=null&&Object.hasOwn(value,key);
  const record=x=>x!==null&&typeof x==='object'&&!Array.isArray(x);
  const id=x=>typeof x==='string'&&x.length<=96&&I.identifier(x);
  const path=(x,max)=>typeof x==='string'&&x.length<=max&&I.qualified(x.split('/'),max);
  const qualified=x=>path(x,512);
  const validToken=x=>path(x,400);
  function eventId(x){
    if(typeof x!=='string'||x.length>13)return false;
    const parts=x.split('.');
    return parts.length===2&&I.eventId(...parts);
  }
  const fields = (value,keys) => record(value)&&Object.keys(value).every(key=>keys.includes(key));
  const tickOK = (value,max) => typeof value==='number'&&I.tick(value,+max);
  const eventTick = value=>Number(value.split('.')[0]);
  const eventReceiptOK = row=>fields(row,['id','tick','kind','system'])&&eventId(row.id)&&
    eventTick(row.id)===row.tick&&id(row.kind)&&id(row.system);
  const compare = (a,b) => {
    const [ta,ia] = a.split('.').map(Number), [tb,ib] = b.split('.').map(Number);
    return num(I.compare(ta,+ia,tb,+ib));
  };
  const point = value=>Array.isArray(value)&&value.length===3&&Array.from(value).every(n=>typeof n==='number')&&I.point(...value);
  const types = Object.freeze({number:n=>typeof n==='number'&&I.finite(n),integer:n=>typeof n==='number'&&I.integer(n),boolean:value=>typeof value==='boolean',
    string:value=>typeof value==='string'&&value.length<=1024,id:qualified,point});
  const atOK = value => fields(value,['place','entity','point','socket'])&&
    (own(value,'place')||own(value,'entity')||own(value,'point'))&&
    (!own(value,'place')||qualified(value.place))&&(!own(value,'entity')||id(value.entity))&&
    (!own(value,'point')||point(value.point))&&(!own(value,'socket')||id(value.socket)&&own(value,'entity'));
  const valueOK=(shape,value)=>own(types,shape)&&types[shape](value);
  const holderOK=value=>fields(value,['kind','id'])&&typeof value.kind==='string'&&I.holder(value.kind)&&qualified(value.id);
  const keyFor=(holder,fact)=>I.keyFor(''+holder.kind,''+holder.id,''+fact);
  function same(a,b,field){
    const x=a[field],y=b[field];
    if(typeof x!=='string'||typeof y!=='string')return x===y&&a.id===b.id;
    const u=a.id,v=b.id;
    return typeof u==='string'&&typeof v==='string'?I.same(x,u,y,v):x===y&&u===v;
  }
  const sameHolder=(a,b)=>same(a,b,'kind');
  const equalActor=(a,b)=>same(a,b,'system')&&a.generation===b.generation;
  function detail(fact,field) {
    if (field==='at') return fact.at;
    const [group,name] = field.split('/');
    return I.subject(group)?fact.subjects[name]:fact.data[name];
  }

  function validDetail(schema,field,value) {
    if (field==='at') return atOK(value);
    const [group,name] = field.split('/');
    return I.subject(group)?fields(value,['kind','id'])&&value.kind===schema.subjects[name]&&qualified(value.id):
      valueOK(schema.fields[name],value);
  }

  function validReceipt(receipt,holder,fact,schema,field,tick) {
    if (!fields(receipt,['value','event','tick','mode','via','from'])||!validDetail(schema,field,receipt.value)||
      !eventId(receipt.event)||!eventId(receipt.via)||!tickOK(receipt.tick,tick)||
      Number(receipt.event.split('.')[0])!==receipt.tick||compare(fact,receipt.event)>=0||
      compare(receipt.via,receipt.event)>=0) return false;
    if (receipt.mode==='witness')
      return receipt.from===undefined&&receipt.via===fact&&fact.split('.')[0]===receipt.event.split('.')[0];
    return receipt.mode==='report'&&holderOK(receipt.from)&&!sameHolder(receipt.from,holder)&&compare(fact,receipt.via)<0;
  }

  function capacityBlocker(busy,targetCount,targetMax,activeCount,activeMax){
    if(busy)return I.capacity(true,0,0,0,0);
    // Preserve JS relational coercion for non-numeric callers.
    if(typeof targetCount!=='number'||typeof targetMax!=='number'||typeof activeCount!=='number'||typeof activeMax!=='number'){
      return targetCount>=targetMax?'target-busy':activeCount>=activeMax?'capacity':null;
    }
    return I.capacity(false,targetCount,targetMax,activeCount,activeMax)||null;
  }
  function actorAt(query,ref){
    const result=query.probe(ref.system+'/agent',undefined,{agent:ref.id,generation:ref.generation});
    const row=result.value;
    return result.status==='ok'&&row?.id===ref.id&&row.mode!=='dormant'&&
      Array.isArray(row.position)&&row.position.length===3&&row.position.every(Number.isFinite)&&
      tickOK(row.generation,Number.MAX_SAFE_INTEGER)?row:null;
  }
  const number=x=>typeof x==='number'?x:NaN;
  function check(ok,message){if(!ok)throw Error(message);}
  function attributes(raw){
    check(record(raw)&&Object.keys(raw).length<=64,'Invalid interaction attributes');
    for(const [name,row] of Object.entries(raw))
      check(id(name)&&fields(row,['initial','min','max'])&&
        I.attribute(number(row.initial),row.min!==undefined,number(row.min),row.max!==undefined,number(row.max)),'Invalid interaction attribute '+name);
    return raw;
  }

  function changes(raw,definitions){
    check(record(raw)&&Object.keys(raw).length<=64,'Invalid interaction changes');
    for(const [name,row] of Object.entries(raw))
      check(own(definitions,name)&&fields(row,['add','set','mode'])&&
        I.change(number(own(row,'add')?row.add:row.set),own(row,'add')&&own(row,'set'),
          row.mode===undefined?'clamp':typeof row.mode==='string'?row.mode:''),'Invalid interaction change '+name);
    return raw;
  }

  function adjust(values,definitions,changes){
    const next={...values}, applied={};
    for(const [name,rule] of Object.entries(changes)){
      const {min=-Infinity,max=Infinity}=definitions[name], before=values[name];
      const desired=rule.set??(typeof before==='number'&&typeof rule.add==='number'?
        num(I.add(before,rule.add)):before+rule.add);
      const after=num(I.adjust(+desired,+min,+max));
      if(!I.finite(after)||rule.mode==='exact'&&after!==desired)return {reason:'attribute-limit'};
      next[name]=after;
      applied[name]={before,after};
    }
    return {values:next,applied};
  }

  return {
    targetedEffects:{attributes,changes,adjust},
    worldFacts:{qualified,eventId,eventReceiptOK,compare,atOK,valueOK},
    worldKnowledge:{holderOK,keyFor,sameHolder,detail,validDetail,validReceipt},
    targetedInteractions:{validToken,equalActor,capacityBlocker,actorAt}
  };
}
