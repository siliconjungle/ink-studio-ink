import {timingOutputs} from './portgraph-timing.mjs';
import {geometryOutputs} from './portgraph-geometry.mjs';
import {clockOutputs} from './portgraph-clock.mjs';
import {sessionNodes} from './portgraph-sessions.mjs';
import {worldNodes} from './portgraph-world.mjs';

export function installOutputs({ink,provide,original,load=original},literal){
  const K=Object.fromEntries(Object.entries(ink('portgraph_outputs')).filter(([k])=>k.startsWith('graph_'))
    .map(([k,v])=>[k.slice(6),v]));
  const bind=(name,fn,partial=false,branch='graph',method='run')=>
    provide('KIT.procedural.'+branch+'.operations.'+name.replace('.','%2E')+'.'+method,fn,{partial});
  const geometry=geometryOutputs(K),timing=timingOutputs(K);
  for(const [key,fn] of Object.entries({...geometry,...timing}))bind(key,fn);
  const clocks=clockOutputs(K,load);
  for(const [key,fn] of Object.entries(clocks))bind(key,fn,key==='sim.outputEvents');
  const sessions=sessionNodes(K,original,geometry,load,clocks['sim.outputEvents']);
  const {world,pulse}=worldNodes(K,load,clocks['sim.outputEvents']);
  bind('sim.world',world,true,'graph','instantiate');
  bind('sim.worldPulse',pulse,true);
  bind('sim.define',sessions.define,true);
  for(const kind of ['run','mpm','model'])bind('sim.'+kind,sessions[kind],true,'graph','instantiate');
  for(const kind of ['feedback','frameBank','datamosh','subjectFeedback'])
    bind('anim.'+kind,sessions[kind],true,'graph','instantiate');
  // Intern property keys as handles. Ink can then plan dynamic schemas and
  // projections without serializing user values or converting property names.
  function handles(keys){
    const slots=new Map(),names=[];
    const request=keys.map(key=>{
      if(!slots.has(key)){slots.set(key,names.length);names.push(key);}
      return slots.get(key);
    });
    return {request,names};
  }
  function schema({inputs,params}){
    const {request,names}=handles([...Object.keys(params??{}),...Object.keys(inputs??{})]);
    return {inputs:Object.fromEntries(K.schema(request).map(({slot,kind})=>[names[slot],kind])),
      outputs:{value:'record'},run:value=>({value})};
  }
  function project(source,keys){
    const {request,names}=handles(keys);
    const {slots,missing}=K.project(request,names.map(key=>Object.hasOwn(source,key)));
    const values=slots.map(i=>source[names[i]]);
    if(missing<request.length)throw new RangeError('Missing graph record key '+keys[missing]);
    return values;
  }
  const read=({record,key})=>({value:project(record,[key])[0]});
  function collect({source,keys}){
    // An accessor can change which following fields exist. Keep property
    // reads interleaved with presence checks in that case and for holes.
    let batch=Array.isArray(keys);
    for(let i=0;batch&&i<keys.length;i++){
      const field=Object.getOwnPropertyDescriptor(keys,i);
      batch=field&&typeof field.value==='string'&&!Object.getOwnPropertyDescriptor(source,field.value)?.get;
    }
    return {value:batch?project(source,keys):keys.map(key=>project(source,[key])[0])};
  }
  for(const branch of ['graph','graph.arrays']){
    bind('data.get',read,false,branch);
    bind('data.collect',collect,false,branch);
    bind('data.record',schema,false,branch,'specialize');
  }
  // The external uniform program compiler owns program validation and execution.
  function valueProcessor(node){
    const plan=original('KIT.procedural.valueProcessor.compile')(literal(node,'program'));
    const flags=K.signalFlags(plan.report.readsTime,plan.report.readsSeed);
    return {inputs:{program:'record',...plan.sockets},outputs:plan.ports,...flags,
      run({program,...parameters},{time,seed,functionExecution}){
        return plan.run({parameters,...(flags.time&&{time}),
          ...(flags.seed&&{seed:K.signedSeed(Number(functionExecution?.system.seed??seed))})});
      }};
  }
  for(const branch of ['graph','graphFunctions'])bind('fn.valueProcessor',valueProcessor,true,branch,'specialize');
}
