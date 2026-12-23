import {worldData} from './portworld-data.mjs';
import {blockReview} from './portworld-blocks.mjs';
import {alignedReview} from './portworld-aligned.mjs';
import {actors} from './portworld-actors.mjs';
import {domains} from './portworld-domains.mjs';
import {population} from './portworld-cohorts.mjs';
import {clockMapping} from './portworld-clock.mjs';

export function installReview({ink,provide,load}){
  const I=ink('portworld_review');
  const check=(ok,message)=>{if(!ok)throw Error(message)};
  const own=(o,key)=>o!=null&&Object.hasOwn(o,key);
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v);
  const fields=(v,keys)=>record(v)&&I.allowed(Object.keys(v),keys);
  const id=s=>typeof s==='string'&&I.identifier(s);
  const safeKey=s=>typeof s==='string'&&I.safe_key(s);
  const integer=(n,lo,hi)=>typeof n==='number'&&I.integer(n,lo,hi);
  const data=worldData(I,{check,safeKey,finite:Number.isFinite});
  const freeze=v=>load('KIT.procedural.data.freeze')(v);
  const adapters={load,check,own,record,fields,id,integer,freeze,...data};
  // Resolve other Studio services once the bridge has bound all subsystems.
  function family(group,names,create){
    let methods;
    for(const name of names)provide('KIT.world.'+group+'.'+name,(...args)=>{
      methods??=create(I,adapters);
      return methods[name](...args);
    },{partial:true});
  }
  family('blockReview',['playback','prepareCapture','capture','compare','review'],blockReview);
  family('alignedReview',['compare'],(I,a)=>({compare:alignedReview(I,a)}));
  family('aggregatePopulation',['cohorts'],(I,a)=>({cohorts:population(I,a)}));
  family('domains',['compile','trace'],domains);
  family('actorPerformance',['open','project','replay','scene'],actors);
  family('clockMapping',['map','read','timeline'],clockMapping);
}
