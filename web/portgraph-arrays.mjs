const own=Object.hasOwn;
const socket=s=>typeof s==='string'?s:s?.type;
const direction={type:'string',default:'asc'};
const filterError='Array filter groups must return a boolean';

export function arrayOperations(K,{known,compatible,identifier}){
  function stableSort(items,key,order='asc'){
    const sign=typeof order==='string'?K.sortDirection(order):0;
    if(!sign)throw new RangeError('Array sort direction must be asc or desc');
    if(!Array.isArray(items)||!K.visitBudget(items.length,1))throw new RangeError('Array sort needs at most 100000 items');
    let type;
    const rows=items.map((item,index)=>{
      const value=key(item,index);
      type??=typeof value;
      if(typeof value!==type||type!=='string'&&!Number.isFinite(value))
        throw new TypeError('Array sort keys must all be finite numbers or all strings');
      return {value,index,item};
    });
    // JS strings sort by UTF-16 units. Pass the differing unit or the
    // prefix length to the same stable ordering kernel as numeric keys.
    return rows.sort(({value:a,index:i},{value:b,index:j})=>{
      if(type==='number')return K.order(a,b,i,j,sign<0);
      for(let n=0;n<a.length&&n<b.length;n++){
        const x=a.charCodeAt(n),y=b.charCodeAt(n);
        if(x!==y)return K.order(x,y,i,j,sign<0);
      }
      return K.order(a.length,b.length,i,j,sign<0);
    }).map(row=>row.item);
  }
  function seedFor(key,seed){
    const name=String(key);
    let h=seed===undefined?2166136261:seed>>>0;
    for(let i=0;i<name.length;i++)h=K.laneSeed(h,name.charCodeAt(i));
    return h;
  }
  function worker(group,kind,port,index){
    const {reducing,sorting,filtering,keyed}=kind;
    const lanes=[],byId=new Map();
    let segment;
    function truncate(length){
      for(let i=length;i<lanes.length;i++)lanes[i]?.clear?.();
      if(length<lanes.length)lanes.length=length;
    }
    function prune(ids){
      for(const [id,lane] of byId)if(!ids?.has(id)){
        lane.clear?.();
        byId.delete(id);
      }
    }
    function clear(){truncate(0);prune();}
    function run({items,...args},{time,seed,take,sequence,textureCache,functionExecution},workers){
      if(!K.visitBudget(items.length,Number(group.expandedNodes??1)))
        throw new RangeError('Array operation exceeds its 100000 node visit budget');
      const ids=new Set();
      if(keyed)for(const {id,splitFrom} of items){
        if(!identifier(id,true)||ids.has(id)||splitFrom!==undefined&&(!identifier(splitFrom,true)||splitFrom===id))
          throw new RangeError('array.mapById needs unique part IDs and valid split sources');
        ids.add(id);
      }
      if(segment!==sequence){clear();segment=sequence;}
      if(keyed)prune(ids);
      else truncate(items.length);
      const initial=reducing?args.initial:undefined,order=sorting?args.direction:undefined;
      if(reducing)delete args.initial;
      if(sorting)delete args.direction;
      const transient=sequence===undefined?group.instantiate():undefined;
      function evaluate(item,i,accumulator){
        const key=keyed?item.id:i;
        let lane=transient;
        if(!lane&&keyed){
          if(!byId.has(key))byId.set(key,group.instantiate());
          lane=byId.get(key);
        }
        lane??=(lanes[i]??=group.instantiate());
        const values={...args,item,...(index&&{index:i}),...(reducing&&{accumulator})};
        return lane(values,{time,take,sequence,textureCache,functionExecution,seed:seedFor(key,seed)},workers)[port];
      }
      try{
        if(reducing)return {value:items.reduce((acc,v,i)=>evaluate(v,i,acc),initial)};
        if(sorting)return {value:stableSort(items,evaluate,order)};
        if(filtering)return {value:items.filter((item,i)=>{
          const keep=evaluate(item,i);
          if(typeof keep!=='boolean')throw new TypeError(filterError);
          return keep;
        })};
        return {value:items.map((item,i)=>{
          const value=evaluate(item,i);
          if(!keyed)return value;
          const {id,splitFrom}=item;
          return {id,value,...(splitFrom!==undefined&&{splitFrom})};
        })};
      }finally{transient?.clear?.();}
    }
    run.clear=clear;
    return run;
  }
  function specialize(spec,groups){
    const group=typeof spec.group==='string'&&own(groups,spec.group)&&groups[spec.group];
    const kind=K.kind(typeof spec.op==='string'?spec.op:'');
    const {sorting,reducing}=kind;
    if(!group&&sorting&&spec.group===undefined)return {
      inputs:{items:'array',direction:{...direction}},outputs:{value:'array'},
      run:({items,direction})=>({value:stableSort(items,x=>x,direction)})
    };
    if(typeof group?.instantiate!=='function')throw new TypeError(spec.op+' needs a registered graph group');
    const item=socket(group.inputs?.item),index=socket(group.inputs?.index),acc=socket(group.inputs?.accumulator);
    const port=group.functionResult?'result':'value',value=socket(group.outputs?.[port]);
    const inputs=group.inputs??{};
    const error=K.groupError(kind,{
      item:known(item),value:known(value),index:index===undefined||compatible('number',index),
      recordItem:compatible('record',item),accumulator:known(acc)&&compatible(value,acc),extraAccumulator:acc!==undefined,
      filterResult:compatible(value,'boolean'),sortResult:compatible(value,'number')||compatible(value,'string'),
      items:own(inputs,'items'),initial:own(inputs,'initial'),direction:own(inputs,'direction')
    });
    if(error)throw new TypeError([
      '',spec.op+' groups need an item input, a value or function result output, and an optional numeric index',
      'array.mapById groups must accept a record item',
      'Only array.reduce groups need a compatible accumulator input and value output',
      filterError,'Array sort groups must return number or string keys','Array group input conflicts with an array operation port'
    ][error]);
    const extra=Object.fromEntries(Object.entries(inputs).filter(([k])=>!['item','index','accumulator'].includes(k)));
    const ports=K.groupPorts(kind,item,value,acc??'');
    return {inputs:{items:ports.items,...extra,...(reducing&&{initial:acc}),...(sorting&&{direction:{...direction}})},
      outputs:{value:ports.output},time:true,system:group.system,workerGroup:true,
      instantiate:()=>worker(group,kind,port,index)};
  }
  const operations=Object.fromEntries(['map','mapById','filter','reduce','sort'].map(op=>['array.'+op,specialize]));
  operations['data.typed']=({type})=>{
    if(!known(type))throw new TypeError('Unknown data.typed port type '+type);
    return {inputs:{value:type},outputs:{value:type},run:({value})=>({value})};
  };
  return {stableSort,operations,seedFor};
}
