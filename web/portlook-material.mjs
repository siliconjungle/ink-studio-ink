import {simulation} from './portlook-simulation.mjs';
import {numberValue} from './numeric-values.mjs';

export function installMaterial({ink,provide,load}){
  const I=ink('portlook_material');
  for(const name of ['wax','jelly','glass','fur']){
    let recipe;
    provide('KIT.look.'+name,function look(ramp,o){
      const result={r:ramp},fields={};
      if(name==='fur')result.fur=fields;
      for(const {key,option,tag,value} of recipe??=I.recipe(name)){
        const fallback=[value,null,false,true,undefined][tag];
        const raw=option&&o&&o[option]!==undefined?o[option]:fallback;
        if(name==='fur')fields[key]=raw;
        else if(key==='a'||key==='glass'||key==='gloss')result[key]=raw;
        else (result.sss??=fields)[key]=raw;
      }
      return result;
    });
  }

  function paintMixer(supplied){
    if(!Array.isArray(supplied))throw Error('Paint mixing needs an ordered layer array');
    const ids=new Set();
    const layers=supplied.map(layer=>{
      const {id,operation='add',coverage}=layer||{};
      if(typeof id!=='string'||!id||ids.has(id)||!['add','erase'].includes(operation)||typeof coverage!=='function')
        throw Error('Paint layers need unique IDs, operations and coverage functions');
      ids.add(id);
      return {id,operation,coverage};
    });
    function visit(x,y,rank,select){
      let state={remaining:1,background:0,rank};
      const contributions=[];
      for(let i=layers.length-1;i>=0&&state.remaining>0;i--){
        const layer=layers[i],coverage=layer.coverage(x,y);
        if(!Number.isFinite(coverage)||coverage<0||coverage>1)throw Error('Paint coverage must be in 0..1');
        const erase=layer.operation==='erase';
        state=I.paint(state.remaining,coverage,state.rank,state.background,erase);
        if(select&&state.hit)return erase?null:layer.id;
        if(!select&&!erase&&state.weight)contributions.push({id:layer.id,weight:state.weight});
      }
      return select?null:{contributions,background:I.background(state)};
    }
    function pick(x,y,rank){
      if(!Number.isFinite(x)||!Number.isFinite(y)||!Number.isFinite(rank)||rank<0||rank>=1)
        throw Error('Paint mixing needs finite coordinates and a rank in [0, 1)');
      return visit(x,y,rank,true);
    }
    function sample(x,y){
      if(!Number.isFinite(x)||!Number.isFinite(y))throw Error('Paint mixing needs finite coordinates');
      return visit(x,y,0,false);
    }
    return Object.freeze({pick,sample});
  }
  provide('KIT.procedural.materials.paintMixer',paintMixer,{partial:true});

  let decode,encode;
  function pack(plan){
    const layers=plan.layers.map(row=>({mask:{width:0,height:0,y:0,min:[],max:[],feather:0,...row.mask},
      roughness:row.roughness??-1,sheen:row.sheen??-1,relief:row.relief,pigment:row.pigment??[]}));
    return {width:plan.width,bitmap:plan.bitmap,layers};
  }
  function apply(plan,state,uv,rest,base){
    const input=pack(plan);
    const weights=I.weights(input,state.amounts,uv,rest);
    const tinted=I.needsColor(input.layers,weights);
    const color=tinted?(decode??=load('ColorSpace.prepare')('srgb','srgb-linear'))(base.color):[];
    const result=I.apply(input.layers,weights,{color,height:0,roughness:Number(base.roughness),sheen:Number(base.sheen)});
    const channel=(key)=>input.layers.some((row,i)=>row[key]>=0&&weights[i])?numberValue(result[key]):base[key];
    return {color:tinted?(encode??=load('ColorSpace.prepare')('srgb-linear','srgb'))(result.color):base.color,
      roughness:channel('roughness'),sheen:channel('sheen'),height:result.height};
  }
  function slope(plan,state,uv,rest,uvStep,restStep){
    return numberValue(I.slope(pack(plan),state.amounts,uv,rest,uvStep,restStep));
  }
  for(const [name,fn] of Object.entries(simulation(I,load,apply,slope)))
    provide('SimulationMaterialLayers.'+name,fn,{partial:name!=='slope'});
}
