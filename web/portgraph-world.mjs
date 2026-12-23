import {check,integer} from './portgraph-abi.mjs';

// Keep the engine's stream tokens so worldScalar and worldRecord can retain
// values across queries without carrying them into a different recording.
export function worldNodes(K,load,eventsOf){
  let empty;
  function world(){
    let session,prior,configured,spec,stream;
    function run({source,commands,options},{time,take}){
      const W=load('KIT.world'),T=load('KIT.procedural.takeTime');
      const tickOK=v=>integer(v,0,W.runtime.maxTick);
      if(configured!==options){
        check(W.boundarySignals.fields(options,['tick','eventFrom','queries','checkpointEvery','checkpointCache'])&&
          ['tick','eventFrom'].every(key=>options[key]===undefined||tickOK(options[key])),
          'Invalid world graph port sampling options');
        const queries=W.graphPorts.queries(options.queries);
        spec={...options,queries};
        if(!W.data.equal(configured?.queries??{},options.queries??{}))stream={};
        configured=options;
      }
      const {checkpointEvery,checkpointCache}=spec;
      const missing=report=>({value:null,checkpoint:{},report:{status:'missing',...report}});
      if(!Object.keys(source).length)return missing({reason:'no world source'});
      if(K.sessionPlan(source!==prior?.source,commands!==prior?.commands,
        checkpointEvery!==prior?.checkpointEvery,checkpointCache!==prior?.checkpointCache)){
        check([W.format,W.runtime.checkpointFormat,W.runtime.runFormat,W.models.format].includes(source.format),
          'World graph source needs a native world, model, checkpoint or recording');
        session=W.scrub.create(source,{commands,checkpointEvery,checkpointCache});
        prior={source,commands,checkpointEvery,checkpointCache};
        stream={};
      }
      const {dt,takeClock}=session.view().world,period=T.period(dt,takeClock?.simulationRate);
      const timing=spec.tick===undefined&&take!==undefined?load('KIT.procedural.takeTime.requireFrame')(take):undefined;
      const tickAt=point=>dt===timing.dt?timing.locate(point).tick:T.index(T.roundDown(T.div(point,period)));
      const tick=spec.tick??(timing?tickAt(timing.start):K.worldTick(time,dt));
      const {fromTick,toTick}=session.status();
      if(!tickOK(tick)||tick<fromTick||tick>toTick)
        return missing({reason:'outside world source range',tick,fromTick,toTick});
      const previous=timing&&take.frame>0?tickAt(T.sub(timing.start,T.sub(timing.end,timing.start))):K.frameCount(1,tick);
      const plan=K.worldWindow({start:fromTick,event:spec.eventFrom!==undefined,from:spec.eventFrom??0,previous,tick});
      check(plan.valid,'World graph event range starts after its selected tick');
      const events=[];
      function collect(frame){
        check(events.length+frame.events.length<=100000,'World graph event window exceeds its event budget');
        for(const row of frame.events)events.push(W.committedEvents.read(row,frame.world.id,frame.eventStream));
      }
      const view=session.scan(plan.begin,tick,plan.collect?collect:()=>{});
      const eventFrom=plan.first,value=W.graphPorts.frameOf(view,session.query(),spec.queries,{events,eventFrom});
      W.graphPorts.tagFrame(value,stream);
      return {value,checkpoint:session.checkpoint(),
        report:{status:'live',world:value.world,branch:value.branch,tick,eventFrom,events:events.length}};
    }
    run.clear=()=>{session=prior=configured=spec=stream=undefined;};
    return run;
  }
  function pulse({source,options}){
    const W=load('KIT.world'),T=load('KIT.procedural.takeTime');
    const {kind,system,story,branch,where,missing='empty'}=options;
    const {id}=W.data;
    check(W.boundarySignals.fields(options,['kind','system','story','branch','where','missing'])&&
      [kind,system,branch].every(v=>v===undefined||id(v))&&
      (story===undefined||typeof story==='string'&&story.split('/').length===2&&story.split('/').every(id))&&
      ['empty','error'].includes(missing),'Invalid world pulse options');
    W.query.condition(where,undefined);
    empty??=load('KIT.procedural.data.freeze')({format:'ink-studio/event-log',version:1,entries:[],dropped:0});
    if(!source){
      check(missing!=='error','World pulse source is unavailable');
      return {value:empty,report:{status:'missing',reason:'no world frame',count:0}};
    }
    const events=source.events.filter(row=>K.pulseMatch({kind:kind===undefined||kind===row.kind,
      system:system===undefined||system===row.system,story:story===undefined||story===row.story,
      branch:branch===undefined||branch===row.branch})&&W.query.condition(where,row));
    const dt=source.simulationRate===undefined?source.dt:T.pack(T.period(source.dt,source.simulationRate));
    const publicView=W.inspectionLinks.isPublic(source);
    const entries=events.map(event=>{
      const beatId=W.inspectionLinks.identify(event,publicView);
      return beatId?{...event,beatId}:event;
    });
    const value=entries.length?eventsOf({source:entries,options:{dt}}).value:empty;
    return {value,report:K.pulseReport(events.length,source.tick,source.eventFrom)};
  }
  return {world,pulse};
}
