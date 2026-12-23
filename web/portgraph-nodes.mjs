import {check,fields,list,integer} from './portgraph-abi.mjs';
import {timeServices} from './portgraph-exact.mjs';
import {measurementNodes} from './portgraph-measurements.mjs';
import {numberValue} from './numeric-values.mjs';

function attributes(K,load,name){
  let fixed;
  return input=>{
    const slots=Object.create(null);
    if(name==='attributeLineage')slots.domain=input.domain;
    else fixed??=K[name]();
    const plan=fixed??K[name](typeof slots.domain==='string'?slots.domain:'');
    if(name==='attributeMesh'){
      const {mesh,options,...domains}=input;
      const entries=Object.entries(domains);
      const columns=K.columns(entries.map(([,value])=>value!==null));
      slots.mesh=mesh;
      slots.merged={...options,...Object.fromEntries(columns.map(i=>entries[i]))};
    }else for(const key of plan.inputs)if(!Object.hasOwn(slots,key))slots[key]=input[key];
    for(const {service,args,dest} of plan.calls){
      const value=load('KIT.procedural.attributes.'+service)(...args.map(key=>slots[key]));
      if(dest.length===1)slots[dest[0]]=value;
      else for(const key of dest)slots[key]=value[key];
    }
    return Object.fromEntries(plan.keys.map((key,i)=>[key,slots[plan.values[i]]]));
  };
}

function kernel(K,T,load,kind,spec){
  const revision=spec.cacheVersion,allowed=Object.keys(spec.inputs.clock.properties);
  function aliases(keys){
    const ports=K.ports(keys);
    return Object.fromEntries(keys.map((key,i)=>[key,ports[i]]));
  }
  return ()=>{
    let run,prior;
    return ({config,commands,clock,checkpoint},{time,take})=>{
      const {tick,dt=1/60,seed=1,blockSize}=clock;
      check(fields(clock,allowed),'Invalid kernel graph clock settings');
      if(K.rebuild({absent:!prior,config:config!==prior?.config,commands:commands!==prior?.commands,
        dt:dt!==prior?.dt,seed:seed!==prior?.seed,block:blockSize!==prior?.blockSize,checkpoint:checkpoint!==prior?.checkpoint})){
        const model={format:load('KIT.world.models.format'),version:1,id:kind,revision,seed,
          numerics:{dt,...(blockSize!==undefined&&{blockSize})},domain:{},parameters:{},initial:{},boundaries:{},
          operators:{solver:{kind,revision,config}},inputs:aliases(Object.keys(spec.inputs.commands.properties)),
          outputs:aliases(Object.keys(spec.outputs).filter(key=>key!=='checkpoint')),commands,probes:{}};
        run=load('KIT.world.models.session')(model,Object.keys(checkpoint).length?{checkpoint}:{});
        prior={config,commands,dt,seed,blockSize,checkpoint};
      }
      const at=tick!==undefined?tick:take===undefined?numberValue(K.kernelTick(Number(time),Number(dt))):
        T.index(T.roundDown(T.div(T.requireFrame(take).start,T.period(dt))));
      run.seek(at);
      const {outputs}=load('KIT.world.models.sample')(run);
      return {...outputs,checkpoint:run.checkpoint()};
    };
  };
}

function waveSensors(K,load){
  return ({rig,trace,checkpoint})=>{
    const resume=Object.keys(checkpoint).length>0;
    const model=load('KIT.world.virtualSensors.prepare')(rig);
    const {sampleRate}=trace?.info??{},{start,end}=trace??{},count=end-start;
    check(trace?.format===load('KIT.world.waveNetworks.traceFormat')&&trace.version===1&&integer(sampleRate,1000,192000)&&
      integer(start,0,Number.MAX_SAFE_INTEGER)&&integer(end,start+1,Number.MAX_SAFE_INTEGER)&&
      integer(count,1,262144)&&count*model.specs.length<=1000000,'Expected a bounded native wave trace');
    const {dt,time,final}=K.waveClock(start,end,sampleRate,0);
    const state=resume?checkpoint:model.initial(time);
    model.validate(state);
    const {steps}=K.waveClock(start,end,sampleRate,state.steps);
    check(K.aligned(state.time,time)&&Number.isSafeInteger(steps),'Sensor checkpoint disagrees with the wave sample clock');
    const sensors={},readings={},statistics={};
    for(const spec of model.specs){
      const {name,bound,quantity}=spec;
      check(bound.type==='wave','Wave recording needs a native wave probe on '+name);
      check(quantity.sampleRate===undefined||load('KIT.quantities.equalRate')(quantity.sampleRate,sampleRate),
        'Wave microphone or tap cadence does not match its probe on '+name);
      const input=trace[bound.measure]?.[bound.probe];
      check(list(input)&&input.length===count,'Wave trace is missing '+bound.measure+' probe '+bound.probe);
      let current=state.sensors[name];
      const output=new Array(count);
      for(let i=0;i<count;i++){
        const raw=input[i];
        check(Number.isFinite(raw),'Wave probe '+bound.probe+' returned a non-finite sample');
        current=model.signal(spec,current,dt,{status:'ok',raw});
        output[i]=current.value;
      }
      sensors[name]=current;
      readings[name]=output;
      statistics[name]=K.stats(output);
    }
    const snapshot={...state,time:final,steps,sensors};
    const value={format:load('KIT.world.virtualSensors.reportFormat'),version:1,kind:'wave',rig:model.info,
      sampleRate,start,end,readings,statistics,endpoint:model.report(snapshot),checkpoint:snapshot};
    return {value,checkpoint:snapshot};
  };
}

function scorePlayer(K,T,load){
  return ()=>{
    let prepared,player,previous,previousCheckpoint,baseline;
    return ({score,options,checkpoint},{time,take})=>{
      check(fields(options,['tick']),'Unknown gesture score graph option');
      if(K.gestureState({score:score!==previous,checkpoint:checkpoint!==previousCheckpoint})){
        const next=load('KIT.world.gestureScores.prepare')(score);
        const saved=Object.keys(checkpoint).length?checkpoint:undefined;
        player=next.open(saved);
        prepared=next;
        baseline=saved;
        previous=score;
        previousCheckpoint=checkpoint;
      }
      let tick=options.tick;
      if(tick===undefined){
        if(take===undefined)tick=prepared.tickAt(time);
        else {
          const rate=prepared.info.identity.rate;
          tick=T.index(T.roundDown(T.mul(T.requireFrame(take).start,[BigInt(rate),1n])));
          check(integer(tick,0,1e12),'Gesture time lies outside the score clock');
        }
      }
      const seek=Number.isSafeInteger(tick)&&K.gestureSeek(tick,baseline?.tick??0,player.position());
      check(seek.allowed,'Gesture graph cannot seek before its starting checkpoint');
      if(seek.rewind)player=prepared.open(baseline);
      player.advance(tick);
      const value=player.view();
      const outputs=Object.fromEntries(Object.entries(value.channels).map(([name,row])=>[name,row.value]));
      return {value,outputs,checkpoint:player.snapshot()};
    };
  };
}

export function installNodes({ink,provide,original,load=original}){
  const K=Object.fromEntries(Object.entries(ink('portgraph_nodes')).filter(([key])=>key.startsWith('graph_'))
    .map(([key,fn])=>[key.slice(6),fn]));
  const T=timeServices(load);
  const path=name=>'KIT.procedural.graph.operations.'+name.replaceAll('.','%2E');
  for(const name of Object.keys(K).filter(key=>key.startsWith('attribute'))){
    provide(path(name)+'.run',attributes(K,load,name),{partial:['attributeElements','attributeMesh','attributeLineage'].includes(name)});
  }
  for(const kind of ['acoustic-wave-network','contact-exciter','modal-resonator']){
    const parent=path('kernel.'+kind+'.v1');
    provide(parent+'.instantiate',kernel(K,T,load,kind,original(parent)),{partial:true});
  }
  provide(path('sim.wave-sensors')+'.run',waveSensors(K,load),{partial:true});
  provide(path('sim.gesture-score')+'.instantiate',scorePlayer(K,T,load),{partial:true});
  // The linked stream receiver owns the cursor, frame tags and effect lifetime.
  provide(path('sim.liveWorld')+'.instantiate',()=>{
    const receiver=load('KIT.world.liveSnapshots.receiver')();
    const apply=({packet})=>receiver.apply(packet);
    apply.clear=receiver.clear;
    return apply;
  },{partial:true});
  provide(path('sim.controller')+'.run',({controller,samples,options,checkpoint})=>{
    check(fields(options,['dt']),'Unknown controller graph option');
    const settings={...options,samples},dt=settings.dt;
    const request=K.controllerRequest({count:Array.isArray(samples)?samples.length:0,
      defaulted:dt===undefined,dt:Number.isFinite(dt)?dt:0,keys:Object.keys(checkpoint).length});
    check(request.valid,'Controller run needs up to 4096 input samples and a positive interval');
    if(request.restore)settings.checkpoint=checkpoint;
    const value=load('KIT.world.controllers.trace')(controller,settings);
    return {value,checkpoint:value.checkpoint};
  },{partial:true});
  for(const [name,fn] of Object.entries(measurementNodes(K,T,ink)))
    provide(path('audio.'+name)+'.run',fn,{partial:name!=='soundMeasurements'});
}
