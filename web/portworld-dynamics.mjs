import {worldData} from './portworld-data.mjs';
import {exciters} from './portworld-exciters.mjs';
import {sound} from './portworld-reflections.mjs';
import {effects} from './portworld-effects.mjs';
import {camera} from './portworld-camera.mjs';
import {xyz,vector} from './geometry-values.mjs';
import {numberValue} from './numeric-values.mjs';

export function installDynamics({ink,provide,load,original}){
  const I=ink('portworld_dynamics');
  const check=(ok,message)=>{if(!ok)throw Error(message)};
  const own=(o,key)=>o!=null&&Object.hasOwn(o,key);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  const fields=(v,keys)=>record(v)&&I.allowed(Object.keys(v),keys);
  const id=s=>typeof s==='string'&&I.identifier(s);
  const safeKey=s=>typeof s==='string'&&I.safe_key(s);
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,lo,hi);
  const data=worldData(I,{check,safeKey,finite:Number.isFinite});
  const unpack=p=>xyz(p).map(numberValue);
  const adapters={load,original,check,own,record,fields,vector,id,integer,unpack,...data};
  provide('KIT.world.cameras.follow',camera(I,adapters),{partial:true});
  const audio=sound(I,adapters);
  provide('KIT.world.directionalAudio.compile',audio.polar);
  provide('KIT.world.earlyReflections.compile',audio.compile,{partial:true});
  const {capture,...visual}=effects(I,adapters);
  provide('KIT.world.contactEffects.capture',capture);
  for(const [name,fn] of Object.entries(visual))provide('KIT.world.eventVisualEffects.'+name,fn,{partial:true});
  const contacts=exciters(I,adapters);
  provide('KIT.world.contactExciterPlans.compile',contacts.compile,{partial:true});
  provide('KIT.world.contactExciters.prepare',contacts.prepare,{partial:true});
}
