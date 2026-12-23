import {worldData} from './portworld-data.mjs';
import {carry} from './portworld-carry.mjs';
import {boarding} from './portworld-boarding.mjs';
import {promotion} from './portworld-promotion.mjs';
import {forecast} from './portworld-future.mjs';
import {branchSession} from './portworld-branches.mjs';
import {inspection} from './portworld-inspection.mjs';
import {execution} from './portworld-execution.mjs';
import {binauralProfile} from './portworld-binaural.mjs';
import {vector} from './geometry-values.mjs';

export function installScene({ink,provide,load}){
  const I=ink('portworld_scene');
  const check=(ok,message)=>{if(!ok)throw Error(message)};
  const own=(o,key)=>o!=null&&Object.hasOwn(o,key);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  const fields=(v,keys)=>record(v)&&I.allowed(Object.keys(v),keys);
  const id=s=>typeof s==='string'&&I.identifier(s);
  const safeKey=s=>typeof s==='string'&&I.safe_key(s);
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,lo,hi);
  const range=(n,lo,hi)=>typeof n==='number'&&I.bounded(n,lo,hi);
  const data=worldData(I,{check,safeKey,finite:Number.isFinite});
  const freeze=v=>load('KIT.procedural.data.freeze')(v);
  const clone=v=>load('KIT.procedural.data.clone')(v);
  const point=p=>vector(p)&&Array.from(p).every(Number.isFinite);
  const adapters={load,check,own,record,fields,id,integer,range,safeKey,freeze,clone,vector,point,...data};
  for(const [name,method] of Object.entries(binauralProfile(I,adapters)))
    provide('KIT.world.binauralProfile.'+name,method);
  for(const [key,build] of [['causalInspection.inspect',inspection],['executionPlan.describe',execution]]){
    let method;
    provide('KIT.world.'+key,(...args)=>{
      method??=build(I,adapters);
      return method(...args);
    },{partial:true});
  }
  let future;
  for(const name of ['run','runAsync'])provide('KIT.world.forecast.'+name,(...args)=>{
    future??=forecast(I,adapters);
    return future[name](...args);
  },{partial:true});
  let promotions;
  for(const name of ['inspect','plan'])provide('KIT.world.entityPromotion.'+name,(...args)=>{
    promotions??=promotion(I,adapters);
    return promotions[name](...args);
  },{partial:true});
  for(const [name,build] of [['carry',carry],['boarding',boarding],['branches',branchSession]]){
    let create;
    provide('KIT.world.'+name+'.create',(...args)=>{
      create??=build(I,name==='carry'?{...adapters,vector:point}:adapters);
      return create(...args);
    },{partial:true});
  }
}
