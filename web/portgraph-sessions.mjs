import {list,record} from './portgraph-abi.mjs';

const plain=v=>record(v)&&[Object.prototype,null].includes(Object.getPrototypeOf(v));
export function sessionNodes(K,original,geometry,load){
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
  return {define,run:()=>sample(false),mpm:()=>sample(true)};
}
