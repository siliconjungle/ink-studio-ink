import {signalSession} from './portgraph-signal.mjs';

// Programs own argument order, handles, method receivers, object projections
// and result wiring. The bridge preserves opaque objects and callback identity.
function execute(load,{op,key,args,fields},handles){
  const values=args.map(index=>handles[index]);
  const [first]=values;
  switch(op){
    case 'constant':return load(key);
    case 'call':return Reflect.apply(load(key),load(key.slice(0,key.lastIndexOf('.'))),values);
    case 'field':return first[key];
    case 'pack':return fields.reduce((result,k,i)=>k?{...result,[k]:values[i]}:{...result,...values[i]},{});
    default:throw Error('Unknown graph instruction '+op);
  }
}
function adapter(load,program,name){
  let plan;
  function run(input){
    const {inputs,body,result}=plan??=program();
    const handles=inputs.map(key=>input[key]);
    for(const step of body)handles.push(execute(load,step,handles));
    return handles[result];
  }
  if(name==='material.paint')return ({source,session,...options},{materialDiagnostics=false}={})=>
    run({source,session,options,materialDiagnostics});
  if(name==='music.instrumentLibrary'||name==='music.instrumentPresets')return ()=>run();
  return run;
}
function fonts(K,load){
  function resolve(name,resources){
    const own=Object.hasOwn(resources,name);
    if(!K.font(own,own&&load('KIT.procedural.graphTypes.validator')('fontResource')(resources[name])))
      throw new RangeError('Unknown graph font '+name);
    return resources[name];
  }
  return {
    resolve:({name,resources})=>({value:resolve(name,resources)}),
    stack({names,resources}){
      if(!names.length||names.length>32||!K.stack(names.length,new Set(names).size))
        throw new RangeError('A font stack needs one to 32 distinct names');
      return {value:names.map(name=>resolve(name,resources))};
    }
  };
}
function recovery(K,load){
  return function instantiate(){
    let session,settings,prior;
    const run=({source,options,reset,...input},{time,take,sequence})=>{
      const plan=K.recovery(!session,options!==settings,prior!==sequence,!!reset,!!take?.cut);
      if(plan.create){
        session=signalSession(K,load,options);
        settings=options;
        prior=sequence;
      }
      return session.sample(source,time,{...input,reset:reset||plan.cut});
    };
    run.clear=()=>{session=settings=prior=undefined;};
    return run;
  };
}
function images(K,load,literal,pixel){
  return function specialize(node){
    const key=pixel?'program':'map';
    const plan=load(pixel?'KIT.procedural.pixelProcessor.compile':'KIT.procedural.fxMap.compile')(literal(node,key));
    const images=pixel?[...plan.report.resources]:Object.entries(plan.sockets)
      .filter(([,type])=>typeof type==='string'&&K.imageKind(type)).map(([name])=>name);
    function partition(values){
      const entries=Object.entries(values),mask=K.imagePartition(entries.map(([name])=>name),images);
      const parameters={},resources={};
      entries.forEach(([name,value],i)=>{(mask[i]?resources:parameters)[name]=value;});
      return {resources,parameters};
    }
    const inputs={[key]:'record',width:'pixelCount',height:'pixelCount'};
    const outputs=plan.ports;
    if(pixel)return {inputs:{...inputs,...plan.sockets},outputs,time:plan.report.readsTime,seed:plan.report.readsSeed,
      run({program,width,height,...values},{time,seed,functionExecution}){
        return plan.run({width,height,...partition(values),time,seed:(functionExecution?.system.seed??seed)|0});
      }};
    return {inputs:{...inputs,background:{type:'any',default:null},options:{type:'record',default:{}},...plan.sockets},
      outputs,time:plan.readsTime,seed:'options',run({map,width,height,background,options,...values},{time,seed}){
        const {resources:images,parameters}=partition(values);
        return plan.run({width,height,background,options,images,parameters,time,seed});
      }};
  };
}
export function installDispatch({ink,provide,load},literal){
  const K=Object.fromEntries(Object.entries(ink('portgraph_dispatch')).filter(([name])=>name.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const bind=(name,fn,kind='run',partial=true)=>provide('KIT.procedural.graph.operations.'+
    name.replaceAll('.','%2E')+'.'+kind,fn,{partial});
  for(const [key,program] of Object.entries(K))if(key.startsWith('program__')){
    const name=key.slice(9).replaceAll('__','.');
    bind(name,adapter(load,program,name),'run',!['music.instrumentLibrary','music.instrumentPresets'].includes(name));
  }
  for(const [name,fn] of Object.entries(fonts(K,load)))bind('font.'+name,fn);
  bind('image.pixelProcessor',images(K,load,literal,true),'specialize');
  bind('image.fxMap',images(K,load,literal,false),'specialize');
  bind('fx.signalRecovery',recovery(K,load),'instantiate',false);
}
