import {checkPrimitive} from './portsky-check.mjs';
import {primitiveBuild,supported,uniformSpace,affineSpace} from './portsky-primitives.mjs';

export function installBuild({ink,provide,original,load}){
  const I=ink('portsky_build'),prefix='KIT.diorama.';
  const errors=rows=>I.errors(rows.map(r=>r.level)).map(i=>rows[i]);
  function assemblyLighting(spec){
    const {palette,roles}=load(prefix+'sceneMaterials')(spec);
    const styles=load(prefix+'styles'),style=spec.style===undefined?'slate':spec.style;
    const base=typeof style==='string'?styles[style]:style.extends?styles[style.extends]:style;
    const own=typeof style==='object'?style:{},light=spec.light??{};
    function select(key,fallback){
      const has=v=>key==='sun'?Boolean(v):v!==undefined;
      return [fallback,base[key],own[key],light[key]][I.style(has(base[key]),has(own[key]),has(light[key]))];
    }
    const finish=Object.assign({},base.finish,own.finish,spec.finish);
    const catalog=spec.assetPacks===undefined?undefined:load('KIT.authoring.assetPacks.create')({packs:spec.assetPacks});
    return {palette,roles,sun:select('sun',[-.5,.8,.45]),amb:select('amb'),sky:select('sky'),
      finish:load('KIT.authoring.environments.apply')(finish,spec.environmentPreset,catalog,palette)};
  }
  function surfaceChart(solid,frame){
    const project=load('KIT.procedural.surfaceState.projection')(solid.surfaceState,{coordinatesOnly:true});
    const rest=affineSpace(I,load,solid.restAffine),rigid=uniformSpace(I,load,solid,frame);
    if(!rest&&!rigid)return project;
    const point=p=>rigid?rigid.inverse(rest?rest.inverse(p):p):rest.inverse(p);
    const normal=n=>rigid?rigid.inverseDirection(rest?rest.inverseDirection(n):n):rest.inverseDirection(n);
    const locate=(p,n)=>project(point(p),normal(n));
    locate.inspect=(chart,p,n)=>project.inspect(chart,point(p),normal(n));
    return locate;
  }
  function scene(spec,env){
    const id='drawing:'+spec.id,seed0=spec.seed??1,authored=spec.solids??[];
    const K=load('KIT'),editable=s=>K.drawing.kind(s)&&typeof s.id==='string';
    function resolve(seed,snapshot){
      if(snapshot===undefined)return {...spec,seed:seed??seed0};
      const state=K.authoring.data.validate(snapshot);
      if(state.id!==id)throw Error('Drawing snapshot belongs to a different scene');
      const marks=new Map();
      for(const {id,type,parameters,anchor,parent,styleRef} of Object.values(state.entities)){
        const mark={...parameters,id,kind:type};
        if(!K.drawing.kind(mark))throw Error('Invalid drawing entity: '+id);
        if(anchor||parent||styleRef)throw Error('Set carrier, part and material in drawing parameters: '+id);
        marks.set(id,mark);
      }
      const slots=new Map(Array.from(marks.keys(),(key,i)=>[key,i+2]));
      const all=authored.concat([...marks.values()]);
      const order=I.snapshot(authored.map(s=>editable(s)?slots.get(s.id)??1:0),marks.size);
      return {...spec,seed:seed??state.seed,solids:order.map(i=>all[i])};
    }
    const inputs=(parameters,controls)=>({...env?.parameterInputs,...parameters,...(controls!==undefined&&{controls})});
    const build=(seed,{snapshot,controls,parameterInputs,paintEvaporationCapture}={})=>
      load(prefix+'build')(resolve(seed,snapshot),{...env,paintEvaporationCapture,parameterInputs:inputs(parameterInputs,controls)});
    const model=(seed,{snapshot,controls,parameterInputs,...options}={})=>
      load(prefix+'build')(resolve(seed,snapshot),{...env,parameterInputs:inputs(parameterInputs,controls)},options);
    const authoring=(seed,{snapshot}={})=>{
      const A=K.authoring;
      let document;
      if(snapshot===undefined){
        const start=A.document({...A.document().snapshot(),id,seed:seed??seed0});
        start.transact('Load drawings',()=>{
          for(const {id,kind,...parameters} of authored.filter(editable))start.create(kind,{id,parameters});
        });
        document=A.document(start.snapshot());
      }else{
        resolve(seed,snapshot);
        document=A.document(snapshot);
      }
      return {document,realize(state=document.snapshot()){
        try{return {world:build(seed,{snapshot:state})};}
        catch(error){
          if(!error.problems)throw error;
          return {checks:errors(error.problems).map(({path,problem})=>({pass:false,path,message:problem}))};
        }
      }};
    };
    // Channel compilation is private to Studio's timeline validator.
    const {recording,poseCapture}=original(prefix+'scene')(spec,env);
    return {id:spec.id,name:spec.name||spec.id,blurb:spec.blurb||'',seed:seed0,build,recording,poseCapture,model,authoring};
  }
  function check(source,env){
    return checkPrimitive(I,load,source)??original(prefix+'check')(source,env);
  }
  function run(spec,env,request){
    const problems=load(prefix+'check')(spec,env||{}),bad=errors(problems);
    if(bad.length){
      const e=Error('diorama "'+spec.id+'" has '+bad.length+' mistake'+(bad.length>1?'s':'')+':\n'+load(prefix+'report')(bad));
      e.problems=problems;
      throw e;
    }
    return primitiveBuild(I,load,assemblyLighting(spec),spec,env||{},request);
  }
  function build(source,env,modelOptions){
    if(!supported(source,env))return original(prefix+'build')(source,env,modelOptions);
    return run(source,env,modelOptions?{kind:'model',options:modelOptions}:{kind:'world'});
  }
  function solidBounds(spec,ids,env){
    if(!supported(spec,env))return original(prefix+'solidBounds')(spec,ids,env);
    return run(spec,env,{kind:'bounds',ids:new Set(ids),measureBounds:true});
  }
  function sculptRestTrace(spec,solid,env,{measureBounds=false}={}){
    if(!supported(spec,env))return original(prefix+'sculptRestTrace')(spec,solid,env,{measureBounds});
    const trace={solid,measureBounds,stages:new Map(),...(measureBounds&&{bumpPhases:new WeakMap()})};
    run(spec,env,{kind:'trace',measureBounds,trace});
    if(!trace.output)throw new RangeError('The resolved scene is missing the sculpt solid '+solid);
    return trace;
  }
  const fields={};
  for(const [name,kind] of Object.entries({brushField:'field',sculptFieldReceivers:'receivers',paintingPlacements:'paintings'})){
    fields[name]=(spec,env)=>supported(spec,env)?run(spec,env,{kind}):original(prefix+name)(spec,env);
  }
  for(const [name,fn] of Object.entries({check,assemblyLighting,surfaceChart,scene,build,solidBounds,sculptRestTrace,...fields}))
    provide(prefix+name,fn,{partial:true});
}
