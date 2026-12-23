const own=Object.hasOwn;
const frozen=value=>Array.isArray(value)?Object.freeze(value.slice()):value;
const binding=(type,value)=>Object.freeze({type,value:frozen(value)});
const valueTypes=['number','integer','vec2','vec3','vec4','srgb','srgb-linear','unitScalar','boolean','string'];

export function controlOperations(K,{literal,record,validType,validResultType,identifier,valid}){
  const frames=new WeakSet();
  function frame(bindings,parent){
    const result=Object.freeze({format:'ink-studio/function-locals',version:1,bindings:Object.freeze(bindings),parent});
    frames.add(result);
    return result;
  }
  function adopt(scope){
    if(scope===null||frames.has(scope))return scope;
    return frame(Object.fromEntries(Object.entries(scope.bindings).map(([k,row])=>[k,binding(row.type,row.value)])),
      adopt(scope.parent));
  }
  function scope(node){
    const definitions=literal(node,'variables',{});
    const inherited=own(node.inputs??{},'parent')||own(node.params??{},'parent');
    if(!record(definitions)||!K.canIterate(Object.keys(definitions).length,32)||
      Object.entries(definitions).some(([k,t])=>!identifier(k)||k==='variables'||k==='parent'||!validType(t)))
      throw new TypeError('Function scope needs up to 32 named value types');
    return {inputs:{variables:{type:'record',default:{}},...definitions,...(inherited&&{parent:'functionLocals'})},
      outputs:{value:'functionLocals'},run({parent=null,...values}){
        let depth=0;
        for(let f=parent;f!==null;f=f.parent)if(!K.canIterate(depth=K.counter(depth),15))
          throw new RangeError('Function local scopes exceed their nesting limit');
        const bindings=Object.fromEntries(Object.entries(definitions).map(([k,t])=>[k,binding(t,values[k])]));
        return {value:frame(bindings,adopt(parent))};
      }};
  }
  const variable=write=>node=>{
    const name=literal(node,'name'),type=node.type;
    if(!identifier(name)||!validType(type))throw new TypeError('Function variable needs a literal name and declared value type');
    return {inputs:{scope:'functionLocals',name:'string',...(write&&{value:type})},
      outputs:{value:write?'functionLocals':type},run({scope,value}){
        const ancestors=[];
        for(let f=scope;f!==null;f=f.parent){
          const found=own(f.bindings,name),row=found?f.bindings[name]:undefined;
          const decision=K.lookup(found,typeof row?.type==='string'?row.type:'',type);
          if(!decision){ancestors.push(f);continue;}
          if(decision===2)throw new TypeError('Function variable '+name+' is '+row.type+', expected '+type);
          if(!write)return {value:frozen(row.value)};
          let local=adopt(scope);
          const stack=[];
          for(let i=0;i<ancestors.length;i++){stack.push(local.bindings);local=local.parent;}
          let result=frame({...local.bindings,[name]:binding(type,value)},local.parent);
          while(stack.length)result=frame(stack.pop(),result);
          return {value:result};
        }
        throw new RangeError('Unknown function variable '+name);
      }};
  };
  function system(node){
    const name=literal(node,'name'),custom=name==='context';
    const expected=K.environment(typeof name==='string'?name:'');
    const declared=node.type===undefined?'':typeof node.type==='string'&&node.type?node.type:'?';
    const type=K.systemType(custom,declared,expected);
    if(!validType(type))throw new TypeError('Function system read needs a literal variable name and a type for context');
    return {inputs:{name:'string',...(custom&&{key:'string'})},outputs:{value:type},system:true,
      run({key},{functionExecution:{system}}){
        const table=custom?system.context:system,slot=custom?key:name;
        if(!own(table,slot)||!valid(type,table[slot]))throw new TypeError('Function context '+slot+' needs a '+type+' value');
        return {value:table[slot]};
      }};
  }
  function required(groups,name,label){
    const group=typeof name==='string'&&own(groups,name)&&groups[name];
    if(typeof group?.instantiate!=='function'||!validResultType(group.functionResult))
      throw new TypeError(label+' needs a declared function for '+String(name));
    return group;
  }
  function reserved(inputs,keys,label){
    if(keys.some(k=>own(inputs,k)))throw new TypeError(label+' function inputs conflict with control sockets');
  }
  const canonical=value=>JSON.stringify(value,(_,v)=>record(v)?
    Object.fromEntries(Object.entries(v).sort(([a],[b])=>a<b?-1:a>b?1:0)):v);
  function sameInputs(a,b){
    const keys=Object.keys(a);
    return keys.length===Object.keys(b).length&&keys.every(k=>own(b,k)&&a[k].type===b[k].type&&
      canonical(a[k].quantity)===canonical(b[k].quantity)&&canonical(a[k].default)===canonical(b[k].default));
  }
  function carrier(group,label){
    const {state,...extra}=group.inputs;
    if(state?.type!==group.functionResult)throw new TypeError(label+' needs a state input matching the function result');
    return {type:state.type,extra};
  }
  function dispatch(group,call,values,ctx,workers,flow=ctx.functionExecution){
    flow.work.remaining=K.dispatch(Number(flow.work.remaining),Number(group.expandedNodes??1));
    if(flow.work.remaining<0)throw new RangeError('Function control exceeds the evaluation work budget');
    return call(values,{...ctx,textureCache:ctx.textureCache,functionExecution:flow},workers).result;
  }
  function branch(node,groups){
    const choices=['whenTrue','whenFalse'].map(k=>required(groups,literal(node,k),'fn.branch'));
    const [a,b]=choices;
    if(a.functionResult!==b.functionResult||!sameInputs(a.inputs,b.inputs))
      throw new TypeError('Function branches need the same input and result contracts');
    reserved(a.inputs,['whenTrue','whenFalse','condition'],'fn.branch');
    return {inputs:{whenTrue:'string',whenFalse:'string',condition:'boolean',...a.inputs},
      outputs:{value:a.functionResult,taken:'boolean'},system:a.system||b.system,workerGroup:true,instantiate(){
        const runs=new Map();
        let latest;
        function run({condition,whenTrue,whenFalse,...values},ctx,workers){
          const group=choices[K.branch(Boolean(condition))];
          if(!runs.has(group))runs.set(group,group.instantiate());
          latest=runs.get(group);
          return {value:dispatch(group,latest,values,ctx,workers),taken:condition};
        }
        run.inspect=()=>latest?.inspect?.();
        run.clear=()=>{runs.clear();latest=undefined;};
        return run;
      }};
  }
  function sequence(node,groups){
    const steps=literal(node,'steps');
    if(!Array.isArray(steps)||!K.bound(steps.length,64))throw new RangeError('Function sequence needs one to 64 literal function names');
    const stages=Array.from(steps,name=>required(groups,name,'fn.sequence'));
    const {type,extra}=carrier(stages[0],'fn.sequence');
    if(stages.some(g=>g.functionResult!==type||!sameInputs(g.inputs,stages[0].inputs)))
      throw new TypeError('Function sequence stages need the same state and input contracts');
    reserved(extra,['steps','initial'],'fn.sequence');
    return {inputs:{steps:'array<string>',initial:type,...extra},outputs:{value:type},
      system:stages.some(g=>g.system),workerGroup:true,instantiate(){
        const calls=stages.map(g=>g.instantiate());
        function run({steps,initial,...values},ctx,workers){
          let state=initial;
          for(let i=0;i<calls.length;i++)state=dispatch(stages[i],calls[i],{...values,state},ctx,workers);
          return {value:state};
        }
        run.inspect=()=>calls.at(-1).inspect?.();
        run.clear=()=>calls.forEach(call=>call.clear?.());
        return run;
      }};
  }
  function loop(node,groups){
    const body=required(groups,node.group,'fn.loop'),{type,extra}=carrier(body,'fn.loop');
    const limit=literal(node,'limit',64),predicate=literal(node,'while','');
    if(typeof limit!=='number'||!K.bound(limit,1024))throw new RangeError('Function loop limit must be a literal integer from 1 to 1024');
    const test=predicate===''?null:required(groups,predicate,'fn.loop while');
    if(test&&(test.functionResult!=='boolean'||!sameInputs(body.inputs,test.inputs)))
      throw new TypeError('Function loop continuation needs the body inputs and a Boolean result');
    const {index,...inputs}=extra;
    if(index&&index.type!=='integer')throw new TypeError('Function loop index must be an integer');
    reserved(inputs,['initial','count','limit','while'],'fn.loop');
    return {inputs:{initial:type,count:'integer',limit:{type:'integer',default:64},while:{type:'string',default:''},...inputs},
      outputs:{value:type,iterations:'integer'},system:body.system||test?.system,workerGroup:true,instantiate(){
        const next=body.instantiate(),take=test?.instantiate();
        let visited=false;
        function run({initial,count,limit:unused,while:continuation,...values},ctx,workers){
          if(!K.canIterate(Number(count),limit))throw new RangeError('Function loop count exceeds its authored bound');
          let state=initial,iterations=0;
          visited=false;
          while(iterations<count){
            const params={...values,state,...(index&&{index:iterations})};
            if(test&&!dispatch(test,take,params,ctx,workers))break;
            state=dispatch(body,next,params,ctx,workers);
            visited=true;
            iterations=K.counter(iterations);
          }
          return {value:state,iterations};
        }
        run.inspect=()=>visited?next.inspect?.():undefined;
        run.clear=()=>{next.clear?.();take?.clear?.();visited=false;};
        return run;
      }};
  }
  function withSystem(node,groups){
    const body=required(groups,node.group,'fn.withSystem');
    reserved(body.inputs,['position','size','context'],'fn.withSystem');
    return {inputs:{position:'vec2',size:'vec2',context:{type:'record',default:{}},...body.inputs},
      outputs:{value:body.functionResult},system:body.system,workerGroup:true,instantiate(){
        const next=body.instantiate();
        function run({position,size,context:patch,...values},ctx,workers){
          const flow=ctx.functionExecution;
          if(!size.every(n=>typeof n==='number'&&K.bound(n,Number.MAX_SAFE_INTEGER)))
            throw new RangeError('Function system size needs positive integer pixels');
          const entries=Object.entries({...flow.system.context,...patch});
          if(!K.canIterate(entries.length,64)||entries.some(([k,v])=>!identifier(k)||!valueTypes.some(t=>valid(t,v))))
            throw new TypeError('Function context needs up to 64 named typed values');
          const context=Object.freeze(Object.fromEntries(entries.map(([k,v])=>[k,frozen(v)])));
          const system=Object.freeze({...flow.system,position:frozen(position),size:frozen(size),context});
          return {value:dispatch(body,next,values,ctx,workers,{...flow,system})};
        }
        run.inspect=()=>next.inspect?.();
        run.clear=()=>next.clear?.();
        return run;
      }};
  }
  return {scope,get:variable(false),set:variable(true),system,branch,sequence,loop,withSystem};
}
