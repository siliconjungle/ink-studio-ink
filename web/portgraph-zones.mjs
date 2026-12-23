export function jsonCopier(K,record){
  return function copy(value,path='$'){
    if(value===null||typeof value==='string'||typeof value==='boolean'||Number.isFinite(value))return value;
    if(Array.isArray(value))return Array.from(value,(item,i)=>copy(item,path+'['+i+']'));
    if(!record(value))throw new Error(path+': expected finite JSON data');
    const result={};
    for(const key of Object.keys(value)){
      if(K.reserved(key))throw new Error(path+': unsafe key '+key);
      result[key]=copy(value[key],path+'.'+key);
    }
    return result;
  };
}

export function zoneOperations(K,{record},seedFor){
  function repeat(value,times,apply,{seed=0,limit=4096}={}){
    if(typeof times!=='number'||typeof seed!=='number'||!K.zone(times,Number(limit),100000,seed)||typeof apply!=='function')
      throw new RangeError('Invalid repeat zone');
    for(let index=0;index<times;index++)value=apply(value,{index,seed:seedFor(index,seed)});
    return value;
  }
  function each(elements,apply,{seed=0,limit=100000}={}){
    if(!Array.isArray(elements)||typeof seed!=='number'||!K.zone(elements.length,Number(limit),250000,seed)||typeof apply!=='function')
      throw new RangeError('Invalid per-element zone');
    const seen=new Set();
    return elements.map((value,index)=>{
      const id=value?.id??index;
      if((typeof id!=='string'&&!Number.isSafeInteger(id))||seen.has(id))
        throw new RangeError('Per-element items need unique string or integer IDs');
      seen.add(id);
      return apply(value,{id,index,seed:seedFor(typeof id+'/'+id,seed)});
    });
  }
  const copy=jsonCopier(K,record);
  function simulation({initial,step,dt=1/60,checkpoint=15,cache=32,maxSteps=10000,clone=copy,seed=0}={}){
    if(typeof step!=='function'||typeof clone!=='function'||!Number.isFinite(dt)||dt<=0||
        ![checkpoint,cache,maxSteps].every(n=>typeof n==='number'&&K.bound(n,100000))||!Number.isSafeInteger(seed))
      throw new RangeError('Invalid simulation zone');
    let revision,root;
    const frames=new Map();
    function sample(time,{inputs,version=0}={}){
      const frame=K.frame(Number(time),dt);
      if(!Number.isFinite(time)||!K.canIterate(frame,maxSteps))throw new RangeError('Simulation time exceeds its step budget');
      if(!Object.is(revision,version)||root===undefined){
        root=clone(typeof initial==='function'?initial(inputs,seed):initial);
        revision=version;
        frames.clear();
        frames.set(0,root);
      }
      let start=0;
      for(const key of frames.keys())if(key<=frame&&key>start)start=key;
      let result=clone(frames.get(start)??root);
      for(let i=start+1;i<=frame;i++){
        const {time}=K.sampleInfo(i,start,dt);
        result=step(result,{index:i,time,dt,inputs,seed:seedFor(i,seed)});
        if(K.checkpoint(i,checkpoint,frame)){
          frames.set(i,clone(result));
          if(frames.size>cache+1)frames.delete([...frames.keys()].find(key=>key!==0));
        }
      }
      const info=K.sampleInfo(frame,start,dt);
      return {frame,time:info.time,state:result,steps:info.steps,checkpoints:[...frames.keys()].sort((a,b)=>a-b)};
    }
    return {sample,clear(){root=undefined;frames.clear();}};
  }
  return {each,repeat,simulation};
}

// Quantity parsing and graph evaluation are separate Studio services. Keep
// these registrations partial even when a particular spec has no quantities.
export function schemaOperations(K,{validator,identifier,compatible},load){
  const units=()=>load('KIT.quantities');
  function sockets(spec){
    if(!spec||typeof spec!=='object'||Array.isArray(spec))throw new TypeError('Expected named graph sockets');
    return Object.fromEntries(Object.entries(spec).map(([key,raw])=>{
      const config=typeof raw==='string'?{type:raw}:raw;
      const check=validator(config?.type);
      if(!identifier(key,false,100)||!check)throw new RangeError('Unknown graph socket '+key);
      if(Object.hasOwn(config,'default')&&!check(config.default))throw new TypeError('Wrong default type for graph socket '+key);
      const quantity=config.quantity===undefined?undefined:units().normalize(config.quantity,'Graph socket '+key);
      if(quantity&&(config.type==='any'||!['number','vec2','vec3'].some(type=>compatible(config.type,type))))
        throw new TypeError('Physical graph socket '+key+' needs a scalar or vector type');
      return [key,{...config,...(quantity&&{quantity})}];
    }));
  }
  function operationSchema(operation){
    return {inputs:sockets(operation.inputs||{}),outputs:sockets(operation.outputs||{value:'any'})};
  }
  function group(spec,{operations,groups,outputs,system}={}){
    const inputs=sockets(spec.inputs||{}),declared=Object.hasOwn(spec,'result');
    const create=load('KIT.procedural.graph.create');
    const plan=outputs===undefined||system===undefined?create(spec,{operations,groups,planOnly:true}):undefined;
    const inferred=outputs===undefined&&plan.plan().outputs;
    const result=sockets(outputs??Object.fromEntries(Object.entries(inferred).map(([key,{type,quantity}])=>
      [key,quantity?{type,quantity}:declared?type:'any'])));
    if(declared&&(typeof spec.result!=='string'||!K.groupOutput(declared,spec.result,Object.keys(result).length===1,result.result?.type??'')))
      throw new TypeError('Function group outputs must match its declared result');
    return {inputs,outputs:result,expandedNodes:Object.keys(spec.nodes??{}).length,time:!declared,
      system:system??plan?.readsSystem,...(declared&&{functionResult:spec.result}),instantiate(){
        const graph=create(spec,{operations,groups});
        let latest;
        function run(args,ctx,workers){
          latest=graph.evaluate(args,workers?{...ctx,textureCache:ctx.textureCache,functionExecution:ctx.functionExecution,workers}:ctx);
          return latest.outputs;
        }
        run.async=async(args,ctx)=>{
          latest=await graph.evaluateAsync(args,ctx);
          return latest.outputs;
        };
        run.inspect=()=>latest;
        run.clear=()=>graph.clear();
        return run;
      }};
  }
  function quantity(spec){
    const given={...spec.params,...spec.inputs},U=units();
    const literal=k=>given[k]&&Object.hasOwn(given[k],'value')?given[k].value:given[k];
    const from=U.normalize(literal('from'),'Conversion from'),to=U.normalize(literal('to'),'Conversion to');
    const type=literal('shape')??'number';
    if(!from||!to)throw new TypeError('Unit conversion needs source and target quantities');
    U.assertLink(from,to,'conversion input','conversion output',{convert:true});
    U.assertLink(to,from,'conversion output','conversion input',{convert:true});
    const a=U.unit(from.unit),b=U.unit(to.unit);
    if(!['number','vec2','vec3'].includes(type)||type!=='number'&&(a.offset||b.offset))
      throw new TypeError('Quantity conversion needs number, vec2 or vec3; offset units need a scalar');
    function scalar(value){
      const result=K.quantity(Number(value),a.scale,b.scale,a.offset,b.offset);
      if(!Number.isFinite(value)||!Number.isFinite(result))throw new TypeError('Physical conversion needs a finite numeric value');
      return result;
    }
    return {inputs:{value:{type,quantity:from},from:'record',to:'record',shape:{type:'string',default:'number'}},
      outputs:{value:{type,quantity:to}},run({value}){
        if(!Array.isArray(value))return {value:scalar(value)};
        if(a.offset||b.offset)throw new TypeError('Offset unit conversion needs a scalar');
        return {value:value.map(scalar)};
      }};
  }
  return {operationSchema,group,'operations.quantity%2Econvert.specialize':quantity};
}
