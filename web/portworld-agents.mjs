import {point,xyz} from './geometry-values.mjs';
import {numberValue as num} from './numeric-values.mjs';
import {factory as agentOrders} from './portworld-agentorders.mjs';
import {factory as agentDecisions} from './portworld-agentdecisions.mjs';
import {factory as actionWindows} from './portworld-actionwindows.mjs';
import {factory as formations} from './portworld-formations.mjs';
import {factory as characters} from './portworld-characters.mjs';
import {factory as discretization} from './portworld-discretization.mjs';
import {factory as crowd} from './portworld-crowd.mjs';
import {factory as bottlenecks} from './portworld-bottlenecks.mjs';

export function installAgents({ink,provide,load}){
  const I=ink('portworld_agents');
  const record=value=>I.is_record(typeof value==='object',value===null,Array.isArray(value));
  const abi={point,num,unpack:p=>xyz(p).map(num),
    integer:(n,a,b)=>typeof n==='number'&&I.integer(n,a,b),
    bounded:(n,a,b)=>typeof n==='number'&&I.bounded(n,a,b),
    keys:(row,names)=>record(row)&&I.allowed(Object.keys(row),names)};
  const kind=value=>value===null?'null':typeof value;
  function check(value,message){
    const type=kind(value);
    const scalar=type==='number'?value:type==='string'?value.length:type==='boolean'||type==='bigint'?Number(value):0;
    if(!I.truth(type,scalar))throw Error(message);
  }
  function own(value,key){
    const type=kind(value),string=type==='string';
    const coerce=typeof key==='object'||typeof key==='function';
    const index=!string||coerce||typeof key==='symbol'?-1:Number(key);
    const canonical=typeof key==='number'||typeof key==='bigint'||typeof key==='string'&&String(index)===key;
    const action=I.probe(type,string?value.length:0,key==='length',canonical?index:-1,coerce);
    return action==='host'?Object.hasOwn(value,key):action==='own';
  }
  function read(value,path){
    for(const key of path){
      if(!own(value,key))return undefined;
      value=value[key];
    }
    return value;
  }
  provide('KIT.world.data.record',record);
  provide('KIT.world.data.check',check);
  provide('KIT.world.data.own',own,{partial:true});
  provide('KIT.world.data.read',read,{partial:true});
  provide('KIT.world.agentOrders.holding',book=>own(book,'priorTask'),{partial:true});
  provide('KIT.world.directSolvers.array',value=>{
    const view=ArrayBuffer.isView(value);
    return I.is_array(Array.isArray(value),view,view&&typeof value.length==='number');
  });
  provide('KIT.world.acousticPropagation.same',(a,b)=>{
    if(a===b)return true;
    if(a?.length!==b?.length)return false;
    // Arbitrary JS values and sparse arrays require strict equality, property
    // lookup order and the caller's own .every method.
    if(ArrayBuffer.isView(a)&&ArrayBuffer.isView(b)&&a.every===Float64Array.prototype.every&&
      typeof a[0]==='number'&&typeof b[0]==='number')return I.same(Array.from(a),Array.from(b));
    return a.every((n,i)=>{
      const y=b[i];
      return typeof n==='number'&&typeof y==='number'?I.same_number(n,y):n===y;
    });
  },{partial:true});
  let kit;
  function context(){
    const source=load('KIT'),V={...source.V};
    for(const op of ['add','sub','cross'])V[op]=(a,b)=>abi.unpack(I[op](point(a),point(b)));
    for(const op of ['dot','dist'])V[op]=(a,b)=>num(I[op](point(a),point(b)));
    V.len=a=>num(I.len(point(a)));
    V.mul=(a,k)=>abi.unpack(I.mul(point(a),k));
    V.mad=(a,b,k)=>abi.unpack(I.mad(point(a),point(b),k));
    return {world:source.world,procedural:source.procedural,anim:source.anim,V,M:source.M};
  }
  for(const [name,factory] of Object.entries({agentOrders,agentDecisions,actionWindows,formations,characters,
    discretization,crowd,bottlenecks})){
    let method;
    provide('KIT.world.'+name+(name==='discretization'?'.compile':'.create'),(...args)=>{
      method??=factory(kit??=context(),I,abi);
      return method(...args);
    },{partial:true});
  }
}
