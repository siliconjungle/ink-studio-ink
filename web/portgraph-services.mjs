import {timeServices} from './portgraph-exact.mjs';
import {simulationMeasure} from './portgraph-simulation.mjs';
import {check,fields,integer,record} from './portgraph-abi.mjs';
import {numberValue} from './numeric-values.mjs';

// Keep object identities across calls, including method receivers owned by a
// previous result. Plans are materialized once, on first invocation.
function adapter(route,load){
  let plan;
  return function run(input){
    const {inputs,steps,keys,values}=plan??=route();
    const handles=Object.fromEntries(inputs.map(name=>[name,input[name]]));
    for(const {slot,service,receiver,args} of steps){
      if(service==='@overlay'){
        const [base,key]=args;
        handles[slot]={...handles[base],[key]:handles[key]};
        continue;
      }
      if(service==='@callback'){
        const target=handles[receiver],method=args[0];
        handles[slot]=point=>target[method](point);
        continue;
      }
      const values=args.map(name=>handles[name]);
      handles[slot]=receiver?handles[receiver][service](...values):load(service)(...values);
    }
    return keys.length?Object.fromEntries(keys.map((key,i)=>[key,handles[values[i]]])):handles[values[0]];
  };
}

function playback(K,load){
  const T=timeServices(load),zero=[0,0,0];
  function player(actorTrack){
    let source,track;
    const use=(input,{time,take})=>{
      const {sheet}=input;
      const step=K.sheet({changed:sheet!==source,take:take!==undefined});
      if(step.open){
        track=load(actorTrack?'KIT.world.actorPerformance.open':'KIT.world.eventVisualEffects.open')(sheet);
        source=sheet;
      }
      const at=step.exact?load('KIT.procedural.takeTime.pack')(T.requireFrame(take).start):time;
      if(actorTrack){
        const {actor}=input,value=track.sample(at);
        check(actor===''||Object.hasOwn(value.cast,actor),'Unknown performance actor '+actor);
        const {cast,props,lettering,caption}=value;
        return {value,pose:actor?cast[actor].pose:{},cast,props,lettering,caption};
      }
      const {channel,branch}=input,value=track.sample(at,{branch}),{active}=value;
      const slot=K.shader(active.map(row=>({shader:row.kind==='shader',selected:row.target===channel})));
      const shader=active[slot];
      return {value,active,amount:shader?.amount??0,position:shader?.at??zero,shader:shader??{}};
    };
    use.clear=()=>{source=track=undefined;};
    return use;
  }
  return {actorPerformance:()=>player(true),eventEffects:()=>player(false)};
}

function density(K,load){
  function level(value){
    if(!Number.isFinite(value)||value<=0)throw new RangeError('Density threshold must be positive');
  }
  function bounds({min,max}={}){
    if(![min,max].every(v=>Array.isArray(v)&&v.length===3&&v.every(Number.isFinite))||min.some((n,i)=>n>=max[i]))
      throw new RangeError('Density needs finite XYZ bounds with positive extent');
    return {min:min.slice(),max:max.slice()};
  }
  function mesh(field,{iso=.5,time=0,resolution=.12,...options}={}){
    level(iso);
    const extent=bounds(field?.bounds||{});
    if(typeof field?.sample!=='function'||!Number.isFinite(time)||!Number.isFinite(resolution)||resolution<=0)
      throw new RangeError('Density meshing needs a field, time and positive pitch');
    const {min,max}=K.densityBounds(extent.min,extent.max,resolution);
    const signed=(x,y,z)=>numberValue(K.densityDistance(iso,Number(field.sample(x,y,z,time))));
    return load('KIT.sdf.toMesh')(signed,{...options,bounds:{min:min.map(numberValue),max:max.map(numberValue)},resolution});
  }
  function points(field,{minDensity=.15,time=0,mask,radius=.18,...options}){
    level(minDensity);
    if(typeof field?.sample!=='function'||!Number.isFinite(time)||(mask!==undefined&&typeof mask!=='function'))
      throw new TypeError('Density scattering needs a field, time and optional mask function');
    const extent=bounds(field.bounds||{});
    const accept=p=>K.densityTest(Number(field.sample(...p,time)),minDensity)&&(!mask||mask(p));
    const center=K.densityBounds(extent.min,extent.max,0).center.map(numberValue);
    return load('KIT.procedural.sampling.poisson')({reseed:128,...(accept(center)&&{seeds:[center]}),...options,
      bounds:extent,radius,mask:accept}).samples;
  }
  return {
    densityMesh:({source,options})=>({value:mesh(source,options)}),
    densityPoints:({source,options},{seed})=>({value:points(source,{seed,...options})})
  };
}

function fitTargets(K,load){
  return ({plan})=>{
    const {evaluator}=plan;
    const {parameters,targets}=load('KIT.world.inverseTargets.definitions')(plan);
    check(fields(evaluator,['kind','world','inputs','outputs'])&&evaluator.kind==='world'&&record(evaluator.world)&&
      record(evaluator.inputs)&&Object.keys(evaluator.inputs).length===parameters.length&&
      record(evaluator.outputs)&&Object.keys(evaluator.outputs).length===targets.length,'Invalid world inverse evaluator');
    const root=load('KIT.world.runtime.create')(evaluator.world),composition=root.composition();
    const connected=new Set(composition.connections.map(row=>row.to)),seen=new Set();
    const link=load('KIT.quantities.assertLink');
    function lookup(path,input){
      check(typeof path==='string','Inverse world binding needs a system/port name');
      const [system,port]=load('KIT.world.data.endpoint')(path),spec=composition.systems[system];
      return input?spec?.reads.inputs[port]:spec?.writes.outputs[port];
    }
    const inputs=parameters.map(({name,quantity})=>{
      const path=evaluator.inputs[name],descriptor=lookup(path,true);
      check(descriptor?.type==='number'&&!seen.has(path)&&!connected.has(path),
        'Inverse parameter '+name+' needs a distinct unconnected scalar world input at '+path);
      seen.add(path);
      link(quantity,descriptor.quantity,'parameter '+name,path,{sampled:true});
      return path;
    });
    const bindings=targets.map(({name,array,values,quantity})=>{
      const binding=evaluator.outputs[name];
      check(fields(binding,['port','tick'])&&integer(binding.tick,1,10000),
        'Inverse output '+name+' needs a port and a positive world tick');
      const descriptor=lookup(binding.port,false),type=K.fitShape(array,values.length);
      check(type&&descriptor?.type===type,'World output shape does not match inverse target '+name);
      link(descriptor.quantity,quantity,binding.port,'target '+name,{sampled:true});
      return {name,port:binding.port,tick:binding.tick};
    });
    const schedule=K.bindTicks(bindings.map(row=>row.tick)),budget=plan.settings?.maxEvaluations??256;
    check(typeof budget==='number'&&K.fitBudget(schedule.at(-1).tick,budget),'Inverse world fitting exceeds its tick budget');
    const commands=candidate=>K.commands(inputs,parameters.map(({name})=>candidate[name]));
    function evaluate(candidate){
      const run=root.reset(),measured={};
      run.schedule(commands(candidate));
      let signals;
      for(const {slot,tick,advance} of schedule){
        if(advance)signals=run.advance(tick).signals;
        const {name,port}=bindings[slot];
        measured[name]=signals[port];
      }
      return measured;
    }
    const result=load('KIT.world.inverseTargets.fit')(plan,evaluate);
    return {value:load('KIT.procedural.data.freeze')({...result,...(result.parameters&&{commands:commands(result.parameters)})})};
  };
}

export function installServices({ink,provide,load}){
  const K=Object.fromEntries(Object.entries(ink('portgraph_services')).filter(([k])=>k.startsWith('graph_'))
    .map(([k,v])=>[k.slice(6),v]));
  const bind=(name,fn,method='run')=>provide('KIT.procedural.graph.operations.'+
    name.replaceAll('.','%2E')+'.'+method,fn,{partial:name!=='densityPoints'});
  for(const [key,route] of Object.entries(K))if(key.startsWith('route__'))
    bind(key.slice(7).replaceAll('__','.'),adapter(route,load));
  for(const [name,fn] of Object.entries(playback(K,load)))bind('scene.'+name,fn,'instantiate');
  bind('sim.measure',simulationMeasure(K,load,ink));
  bind('sim.fit-targets',fitTargets(K,load));
  for(const [name,fn] of Object.entries(density(K,load)))bind(name,fn);
}
