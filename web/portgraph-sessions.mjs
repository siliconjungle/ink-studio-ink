import {list,record} from './portgraph-abi.mjs';

const plain=v=>record(v)&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
export function sessionNodes(K,original,geometry,load,outputEvents){
  function portable(value){
    if(value===null||typeof value==='string'||typeof value==='boolean')return value;
    if(Number.isFinite(value))return K.portableNumber(value);
    if(list(value))return Array.from(value,portable);
    if(!plain(value)||Object.keys(value).some(k=>['__proto__','constructor','prototype'].includes(k)))
      throw new TypeError('Raster simulation needs finite JSON settings or numeric buffers');
    return Object.fromEntries(Object.keys(value).sort().map(k=>[k,portable(value[k])]));
  }
  function define({kind,settings={},clock},{seed:defaultSeed}){
    const {seed=0,dt=1/48,maxTicks=2400}={seed:defaultSeed,...clock};
    if(typeof kind!=='string'||!K.recipeKind(kind)||!plain(settings)||![seed,dt,maxTicks].every(Number.isFinite)||
      !K.validRecipe(seed,dt,maxTicks))throw new RangeError('Invalid raster simulation, seed or fixed clock');
    // Studio records the identity of immutable recipe nodes for its cache.
    const freeze=original('KIT.procedural.data.freeze');
    return {value:freeze({...K.recipe(kind,seed,dt,maxTicks),settings:portable(settings)})};
  }
  function tickAt(time,dt,take){
    if(take===undefined){
      if(!Number.isFinite(time)||time<0)throw new RangeError('Raster simulation time is outside its fixed-tick range');
      return K.sampleTick(time,dt);
    }
    const timing=load('KIT.procedural.takeTime'),frame=load('KIT.procedural.takeTime.requireFrame')(take);
    const domain=K.clockDomain(dt,frame.dt,frame.frameDt);
    if(domain===1)return take.tick;
    if(domain===2)return take.frame;
    return timing.index(timing.roundDown(timing.div(frame.start,timing.period(dt))));
  }
  function sample(materialPasses){
    let current,priorRecipe,priorCheckpoint,priorEvery,priorCache;
    return ({recipe,checkpoint,options},{time,take})=>{
      const {time:selected=time,every,cache}=options;
      if(K.sessionPlan(recipe!==priorRecipe,checkpoint!==priorCheckpoint,every!==priorEvery,cache!==priorCache)){
        const session=original('KIT.procedural.rasterSimulation.session');
        current=session(Object.keys(recipe).length?recipe:undefined,
          {checkpoint:Object.keys(checkpoint).length?checkpoint:undefined,every,cache,materialPasses});
        priorRecipe=recipe;
        priorCheckpoint=checkpoint;
        priorEvery=every;
        priorCache=cache;
      }
      const result=current.seekTick(tickAt(selected,current.recipe.dt,options.time===undefined?take:undefined));
      const grid=geometry['sim.outputField']({source:result.field}).value;
      const pointBuffer=geometry['sim.outputPoints']({source:result.points,options:{frame:'art-pixels',unit:'art-px'}}).value;
      return {...result,...result.passes,grid,pointBuffer};
    };
  }
  // Host engine instances retain textures and simulation state. The same
  // transition policy drives all three independently cached graph nodes.
  function retained(service,invoke){
    return ()=>{
      let session,settings,previous;
      const run=({source,options,reset,...input},{time,take,sequence})=>{
        const state=K.sessionStep({absent:!session,options:options!==settings,sequence:sequence!==previous,
          reset:Boolean(reset),cut:Boolean(take?.cut)});
        if(state.create){
          session=load('KIT.procedural.'+service+'.create')(options);
          settings=options;
          previous=sequence;
        }
        return invoke(session,source,time,input,reset&&typeof reset!=='boolean'?reset:state.reset);
      };
      run.clear=()=>{session=settings=previous=undefined;};
      return run;
    };
  }
  const frameBank=retained('frameBanks',(s,source,time,{masks},reset)=>s.sample(source,time,{masks,reset}));
  const subjectFeedback=retained('subjectFeedback',(s,source,time,input,reset)=>s.sample(source,time,{...input,reset}));
  const datamosh=retained('datamosh',(s,source,time,{motion,...planes},reset)=>s.sample(source,motion,time,{...planes,reset}));
  function feedback(){
    let current,prior,previous,first=0;
    return ({frames,flow,options},{time,seed,take,sequence})=>{
      const {dt,every,cache,maxTicks,time:local,...settings}=options;
      const tick=tickAt(local??time,dt??1/48,local===undefined?take:undefined);
      const step=K.feedbackStep({sequence:sequence!==prior?.sequence,bound:sequence!==undefined,
        tick,previous:previous??tick,frames:frames!==prior?.frames,flow:flow!==prior?.flow,
        options:options!==prior?.options,seed:seed!==prior?.seed,first});
      first=step.first;
      if(step.create){
        const {value}=define({kind:'feedback',settings:{...settings,frames,...(flow.length&&{flow})},
          clock:{seed,dt,maxTicks}},{seed});
        current=load('KIT.procedural.rasterSimulation.session')(value,{every,cache,firstTick:first});
        prior={frames,flow,options,seed,sequence};
      }
      const result=current.seekTick(tick);
      previous=tick;
      return result;
    };
  }
  function model(){
    let current,prior;
    return ({model,commands,checkpoint,options},{time,take})=>{
      const {tick,checkpointEvery:every,checkpointCache:cache}=options;
      if(Object.keys(options).some(k=>!['tick','checkpointEvery','checkpointCache'].includes(k)))
        throw new TypeError('Unknown simulation model graph option');
      if(K.modelStep({model:!prior||model!==prior.model,commands:commands!==prior?.commands,
        checkpoint:checkpoint!==prior?.checkpoint,every:every!==prior?.every,cache:cache!==prior?.cache})){
        current=load('KIT.world.models.session')(model,{commands,checkpoint:Object.keys(checkpoint).length?checkpoint:undefined,
          checkpointEvery:every,checkpointCache:cache});
        prior={model,commands,checkpoint,every,cache};
      }
      current.seek(tick===undefined?tickAt(time,current.view().world.dt,take):tick);
      const value=load('KIT.world.models.sample')(current);
      const events=outputEvents({source:current.events(),options:{dt:current.view().world.dt}}).value;
      return {value,outputs:value.outputs,probes:value.probes,checkpoint:current.checkpoint(),events};
    };
  }
  return {define,run:()=>sample(false),mpm:()=>sample(true),model,feedback,frameBank,subjectFeedback,datamosh};
}
